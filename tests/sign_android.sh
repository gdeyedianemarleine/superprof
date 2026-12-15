#!/usr/bin/env bash
# Aucun secret existant, accès distant, SDK Android ou compte Play requis.
set +x
set -euo pipefail
umask 077
unset ANDROID_KEYSTORE_BASE64 ANDROID_STORE_PASSWORD ANDROID_KEY_ALIAS ANDROID_KEY_PASSWORD ANDROID_CERT_SHA256
unset JAVA_TOOL_OPTIONS _JAVA_OPTIONS JDK_JAVA_OPTIONS CLASSPATH
cd -- "$(dirname -- "$0")/.."
tmp=$(mktemp -d /tmp/minprof-test-sign.XXXXXXXXXX)
trap 'rm -rf -- "${tmp:?}"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
mkdir "$tmp/runner" "$tmp/bin"
export RUNNER_TEMP="$tmp/runner"

# Certains environnements contiennent l’outil OpenJDK sans son exécutable.
# Le lanceur de secours est local au test. La livraison exige le binaire du JDK.
if ! command -v jarsigner >/dev/null; then
  java --module jdk.jartool/sun.security.tools.jarsigner.Main -version >/dev/null
  cat >"$tmp/bin/jarsigner" <<'SH'
#!/usr/bin/env bash
exec java --module jdk.jartool/sun.security.tools.jarsigner.Main "$@"
SH
  chmod +x "$tmp/bin/jarsigner"
  export PATH="$tmp/bin:$PATH"
fi

python3 -I - "$tmp" <<'PY'
import sys
from pathlib import Path
from zipfile import ZipFile

for name in ("unsigned", "sidecar", "unrelated"):
    with ZipFile(Path(sys.argv[1], name + ".aab"), "w") as bundle:
        bundle.writestr("BundleConfig.pb", b"\x08\x01")
        if name != "unrelated":
            bundle.writestr("base/manifest/AndroidManifest.xml", b"\x08\x02")
        if name == "sidecar":
            bundle.writestr("meta-inf/other.sF", b"signature")
PY
cp "$tmp/unsigned.aab" "$tmp/reference"
export ANDROID_KEY_ALIAS="upload-$(openssl rand -hex 6)"
export ANDROID_STORE_PASSWORD="$(openssl rand -hex 16)"
export ANDROID_KEY_PASSWORD="$(openssl rand -hex 16)"
for alias in "$ANDROID_KEY_ALIAS" extra; do
  keytool -genkeypair -alias "$alias" -keystore "$tmp/test.jks" -storetype JKS \
    -storepass:env ANDROID_STORE_PASSWORD -keypass:env ANDROID_KEY_PASSWORD \
    -keyalg RSA -keysize 2048 -validity 3650 -dname "CN=$alias" >/dev/null 2>>"$tmp/key.log"
done
ANDROID_KEYSTORE_BASE64=$(base64 -w0 <"$tmp/test.jks")
ANDROID_CERT_SHA256=$(keytool -exportcert -keystore "$tmp/test.jks" -alias "$ANDROID_KEY_ALIAS" \
  -storepass:env ANDROID_STORE_PASSWORD 2>>"$tmp/key.log" |
  openssl x509 -inform DER -noout -fingerprint -sha256 | cut -d= -f2)
export ANDROID_CERT_SHA256 ANDROID_KEYSTORE_BASE64
sign() {
  bash infra/sign-android.sh "$@" >>"$tmp/sign.log" 2>&1
}
reject() {
  if sign "$1" "$tmp/rejected.aab"; then
    echo "Une entrée invalide a été acceptée." >&2
    exit 1
  fi
  [[ ! -e "$tmp/rejected.aab" ]]
}
sign "$tmp/unsigned.aab" "$tmp/signed.aab" || { echo "Échec de signature du test." >&2; exit 1; }
cmp "$tmp/unsigned.aab" "$tmp/reference"
jarsigner -verify -strict -keystore "$tmp/test.jks" -storepass:env ANDROID_STORE_PASSWORD \
  "$tmp/signed.aab" "$ANDROID_KEY_ALIAS" >/dev/null
reject "$tmp/signed.aab"
reject "$tmp/sidecar.aab"
reject "$tmp/unrelated.aab"
ANDROID_CERT_SHA256="$(printf %064d 0)" reject "$tmp/unsigned.aab"
ANDROID_KEY_PASSWORD=incorrect reject "$tmp/unsigned.aab"
ANDROID_KEYSTORE_BASE64=incorrect! reject "$tmp/unsigned.aab"
ANDROID_KEY_ALIAS='' reject "$tmp/unsigned.aab"
cp "$tmp/reference" "$tmp/reference.aab"
if sign "$tmp/unsigned.aab" "$tmp/reference.aab"; then
  echo "Une sortie existante a été remplacée." >&2
  exit 1
fi
cmp "$tmp/reference" "$tmp/reference.aab"

# Simuler une signature supplémentaire valide, issue du même magasin.
mkdir "$tmp/double"
export TEST_SIGNER TEST_KEYSTORE="$tmp/test.jks" TEST_MARK="$tmp/second-signature"
TEST_SIGNER=$(command -v jarsigner)
cat >"$tmp/double/jarsigner" <<'SH'
#!/usr/bin/env bash
set -eu
"$TEST_SIGNER" "$@"
while (( $# > 1 )); do
  if [[ $1 == -signedjar ]]; then
    "$TEST_SIGNER" -keystore "$TEST_KEYSTORE" -storepass:env ANDROID_STORE_PASSWORD \
      -keypass:env ANDROID_KEY_PASSWORD "$2" extra
    touch "$TEST_MARK"
    break
  fi
  shift
done
SH
chmod +x "$tmp/double/jarsigner"
PATH="$tmp/double:$PATH" reject "$tmp/unsigned.aab"
[[ -f $TEST_MARK ]]

# Le format par défaut de keytool est PKCS12 avec un mot de passe commun.
keytool -importkeystore -noprompt -srckeystore "$tmp/test.jks" -srcalias "$ANDROID_KEY_ALIAS" \
  -srcstorepass:env ANDROID_STORE_PASSWORD -srckeypass:env ANDROID_KEY_PASSWORD \
  -destkeystore "$tmp/test.p12" -deststoretype PKCS12 \
  -deststorepass:env ANDROID_STORE_PASSWORD -destkeypass:env ANDROID_STORE_PASSWORD \
  >/dev/null 2>>"$tmp/key.log"
ANDROID_KEYSTORE_BASE64=$(base64 -w0 <"$tmp/test.p12") \
  ANDROID_KEY_PASSWORD="$ANDROID_STORE_PASSWORD" ANDROID_CERT_SHA256="${ANDROID_CERT_SHA256//:/}" \
  sign "$tmp/unsigned.aab" "$tmp/signed-p12.aab"
for secret in "$ANDROID_KEYSTORE_BASE64" "$ANDROID_KEY_ALIAS" "$ANDROID_KEY_PASSWORD" "$ANDROID_STORE_PASSWORD" "$ANDROID_CERT_SHA256"; do
  if grep -Fq -- "$secret" "$tmp/sign.log"; then
    echo "Secret divulgué dans les journaux." >&2
    exit 1
  fi
done
[[ -z $(find "$RUNNER_TEMP" -mindepth 1 -print -quit) ]]
printf '%s\n' "Signature temporaire, contrôle du certificat, refus et nettoyage validés."
