#!/usr/bin/env bash
# Signature locale d’un Android App Bundle avec le JDK 17 ou supérieur.
# ANDROID_CERT_SHA256 est l’empreinte du certificat DER de transfert (keytool).
set +x
set -euo pipefail
umask 077
ulimit -c 0

fail() { printf '%s\n' "$1" >&2; exit 1; }
[[ $# == 2 ]] || fail "Usage — bash infra/sign-android.sh entrée.aab sortie.aab"
input=$1
output=$2
[[ $input == *.aab && -f $input && -s $input && ! -L $input ]] ||
  fail "Un fichier AAB non signé est requis."
[[ $output == *.aab && ! -e $output && ! -L $output ]] ||
  fail "La sortie AAB doit être un nouveau fichier."
unset JAVA_TOOL_OPTIONS _JAVA_OPTIONS JDK_JAVA_OPTIONS CLASSPATH
for name in ANDROID_KEYSTORE_BASE64 ANDROID_STORE_PASSWORD ANDROID_KEY_ALIAS ANDROID_KEY_PASSWORD ANDROID_CERT_SHA256; do
  [[ -n ${!name:-} ]] || fail "Secret manquant — $name"
  export -n "$name"
done
[[ $ANDROID_KEY_ALIAS != -* && ! $ANDROID_KEY_ALIAS =~ [[:cntrl:]] ]] ||
  fail "Alias de transfert invalide."
[[ $ANDROID_CERT_SHA256 =~ ^[A-Fa-f0-9]{64}$ || $ANDROID_CERT_SHA256 =~ ^([A-Fa-f0-9]{2}:){31}[A-Fa-f0-9]{2}$ ]] ||
  fail "Empreinte SHA-256 de certificat invalide."
for tool in java jarsigner base64; do
  command -v "$tool" >/dev/null || fail "Outil absent — $tool"
done
work=$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/minprof-sign.XXXXXXXXXX")
stage=''
cleanup() {
  if [[ -n $stage ]]; then rm -f -- "$stage"; fi
  rm -rf -- "${work:?}"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
cp -- "$input" "$work/input.aab"
printf '%s' "$ANDROID_KEYSTORE_BASE64" | base64 --decode >"$work/upload.store" 2>/dev/null ||
  fail "Le magasin de clés Base64 est illisible."
unset ANDROID_KEYSTORE_BASE64
export ANDROID_CERT_SHA256=${ANDROID_CERT_SHA256//:/}

# Vérifier les signataires effectifs de chaque entrée sans analyser les messages
# localisés de jarsigner. Le JDK contrôle les condensats pendant la lecture.
cat >"$work/BundleCheck.java" <<'JAVA'
import java.io.*;
import java.security.*;
import java.security.cert.X509Certificate;
import java.util.*;
import java.util.jar.*;

class BundleCheck {
    static void check(boolean ok) {
        if (!ok) throw new SecurityException();
    }

    static void checkCertificate(X509Certificate certificate) throws Exception {
        certificate.checkValidity();
        byte[] fingerprint = MessageDigest.getInstance("SHA-256").digest(certificate.getEncoded());
        check(MessageDigest.isEqual(fingerprint, HexFormat.of().parseHex(System.getenv("ANDROID_CERT_SHA256"))));
    }

    public static void main(String[] args) throws Exception {
        boolean signed = args.length == 1;
        if (!signed) {
            var store = KeyStore.getInstance(new File(args[1]), System.getenv("ANDROID_STORE_PASSWORD").toCharArray());
            String alias = System.getenv("ANDROID_KEY_ALIAS");
            check(store.isKeyEntry(alias));
            checkCertificate((X509Certificate)store.getCertificate(alias));
        }
        try (var bundle = new JarFile(new File(args[0]), signed)) {
            var entries = bundle.entries();
            var names = new HashSet<String>();
            var payload = Set.of("BundleConfig.pb", "base/manifest/AndroidManifest.xml");
            int signatures = 0;
            while (entries.hasMoreElements()) {
                JarEntry entry = entries.nextElement();
                String name = entry.getName();
                check(names.add(name) && !name.equals("AndroidManifest.xml"));
                if (payload.contains(name)) check(!entry.isDirectory() && entry.getSize() > 0);
                if (entry.isDirectory()) continue;
                String upper = name.toUpperCase(Locale.ROOT);
                if (upper.matches("META-INF/([^/]*\\.(SF|RSA|DSA|EC)|SIG-[^/]*)")) {
                    check(signed && upper.matches("META-INF/MINPROF\\.(SF|RSA|DSA|EC)"));
                    signatures++;
                    continue;
                }
                if (!signed || upper.equals("META-INF/MANIFEST.MF")) continue;
                try (var in = bundle.getInputStream(entry)) {
                    in.transferTo(OutputStream.nullOutputStream());
                }
                var signers = entry.getCodeSigners();
                check(signers != null && signers.length == 1);
                checkCertificate((X509Certificate)signers[0].getSignerCertPath().getCertificates().get(0));
            }
            check(names.containsAll(payload) && signatures == (signed ? 2 : 0));
        }
    }
}
JAVA

ANDROID_KEY_ALIAS="$ANDROID_KEY_ALIAS" ANDROID_STORE_PASSWORD="$ANDROID_STORE_PASSWORD" \
  java "$work/BundleCheck.java" "$work/input.aab" "$work/upload.store" >/dev/null 2>&1 ||
  fail "AAB invalide, déjà signé ou certificat de transfert inattendu."
ANDROID_STORE_PASSWORD="$ANDROID_STORE_PASSWORD" ANDROID_KEY_PASSWORD="$ANDROID_KEY_PASSWORD" \
  jarsigner -keystore "$work/upload.store" -storepass:env ANDROID_STORE_PASSWORD \
  -keypass:env ANDROID_KEY_PASSWORD -sigfile MINPROF -digestalg SHA-256 \
  -signedjar "$work/signed.aab" "$work/input.aab" "$ANDROID_KEY_ALIAS" </dev/null >/dev/null 2>&1 ||
  fail "Signature de transfert impossible. Vérifiez le magasin et les mots de passe."
unset ANDROID_KEY_PASSWORD ANDROID_KEY_ALIAS
ANDROID_STORE_PASSWORD="$ANDROID_STORE_PASSWORD" jarsigner -verify -strict \
  -keystore "$work/upload.store" -storepass:env ANDROID_STORE_PASSWORD \
  "$work/signed.aab" </dev/null >/dev/null 2>&1 || fail "Vérification stricte de la signature en échec."
unset ANDROID_STORE_PASSWORD
java "$work/BundleCheck.java" "$work/signed.aab" >/dev/null 2>&1 ||
  fail "Le signataire unique ou l’intégrité du contenu ne peut pas être confirmé."

# Créer le résultat sans écrasement, même si la destination apparaît en cours de signature.
stage=$(mktemp "$(dirname -- "$output")/.minprof-aab.XXXXXXXXXX")
cp -- "$work/signed.aab" "$stage"
ln -T -- "$stage" "$output"
printf '%s\n' "AAB signé et certificat de transfert vérifié."
