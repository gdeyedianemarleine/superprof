#!/usr/bin/env bash
# After flutter build ios --release --no-codesign, on a dedicated macOS runner.
# Output only: apps/flutter/build/ios/ipa/Runner.ipa. Never publish from here.
set +x
set -euo pipefail
umask 077

fail() { printf '%s\n' "$1" >&2; exit 1; }
[[ $# == 0 ]] || fail "Configurez les cinq variables IOS_* sans argument de commande."
[[ -n ${IOS_CERT_BASE64:-} && -n ${IOS_CERT_PASSWORD:-} &&
   -n ${IOS_PROFILE_BASE64:-} && -n ${IOS_TEAM_ID:-} && -n ${IOS_BUNDLE_ID:-} ]] ||
    fail "Signature incomplète. Renseignez IOS_CERT_BASE64, IOS_CERT_PASSWORD, IOS_PROFILE_BASE64, IOS_TEAM_ID et IOS_BUNDLE_ID."
# Only the preparation helper receives the encoded assets. In particular,
# never pass secrets through to CocoaPods, Flutter or Xcode build phases.
export -n IOS_CERT_BASE64 IOS_CERT_PASSWORD IOS_PROFILE_BASE64 IOS_TEAM_ID IOS_BUNDLE_ID
[[ $(uname -s) == Darwin ]] || fail "Signature réservée à macOS et Xcode 16 ou supérieur."
tools=$(cd "$(dirname "$0")" && pwd -P)
cd "$tools/../apps/flutter"
app=$(pwd -P)
[[ -s build/ios/iphoneos/Runner.app/Runner && -s ios/Flutter/Generated.xcconfig &&
   -d ios/Runner.xcworkspace ]] || fail "Préparez d’abord la version Flutter iOS release sans signature."
version=$(xcodebuild -version)
[[ $version =~ ^Xcode[[:space:]]+([0-9]+) && ${BASH_REMATCH[1]} -ge 16 ]] ||
    fail "Xcode 16 ou supérieur requis."
work=$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/minprof-sign.XXXXXXXX")
keychain="$work/temporary.keychain-db"
helper="$tools/ios_signing.py"
step="Préparation"
cleanup() {
    local rc=$? failed=0
    trap - EXIT HUP INT TERM
    set +e
    cd "$app"
    if [[ -f "$work/profile.path" ]]; then
        python3 "$helper" remove-profile "$work" >/dev/null 2>&1 || failed=1
    fi
    if [[ -f "$work/search-list" ]]; then
        python3 "$helper" restore "$work" >/dev/null 2>&1 || failed=1
    fi
    if [[ -f "$keychain" ]]; then
        security delete-keychain "$keychain" >/dev/null 2>&1 || failed=1
    fi
    rm -rf -- "$work" || failed=1
    if [[ $failed -ne 0 ]]; then
        printf '%s\n' "Nettoyage de la signature incomplet. Isolez ce runner." >&2
        exit 1
    fi
    if [[ $rc -ne 0 ]]; then printf 'Signature interrompue · %s\n' "$step" >&2; fi
    exit "$rc"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM HUP

step="Lecture des données de signature"
IOS_CERT_BASE64="$IOS_CERT_BASE64" IOS_PROFILE_BASE64="$IOS_PROFILE_BASE64" \
    python3 "$helper" decode "$work"
unset IOS_CERT_BASE64 IOS_PROFILE_BASE64
security cms -D -i "$work/profile.mobileprovision" -o "$work/profile.plist" >/dev/null 2>&1
step="Import du certificat de distribution dans un trousseau temporaire"
password=$(openssl rand -hex 32)
security list-keychains -d user > "$work/search-before"
mv "$work/search-before" "$work/search-list"
{
    security create-keychain -p "$password" "$keychain"
    security set-keychain-settings -lut 3600 "$keychain"
    security unlock-keychain -p "$password" "$keychain"
    security import "$work/distribution.p12" -f pkcs12 -k "$keychain" -P "$IOS_CERT_PASSWORD" \
        -T /usr/bin/codesign -T /usr/bin/security
    security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$password" "$keychain"
    security list-keychains -d user -s "$keychain"
    security find-identity -v -p codesigning "$keychain" > "$work/identities"
} >/dev/null 2>&1
unset password IOS_CERT_PASSWORD
rm -f "$work/distribution.p12"
step="Contrôle de l’équipe, du profil et du certificat"
ditto "$app/ios" "$work/ios"
IOS_TEAM_ID="$IOS_TEAM_ID" IOS_BUNDLE_ID="$IOS_BUNDLE_ID" \
    python3 "$helper" prepare "$work"
unset IOS_TEAM_ID IOS_BUNDLE_ID

# Only the temporary Runner project carries signing settings. Global CLI
# overrides would also force the provisioning profile onto Pods targets.
cd "$work/ios"
mkdir "$work/tmp"
export TMPDIR="$work/tmp/"
step="Archivage Release de Runner"
xcodebuild -workspace Runner.xcworkspace -scheme Runner -configuration Release \
    -destination 'generic/platform=iOS' -derivedDataPath "$work/DerivedData" \
    -archivePath "$work/Runner.xcarchive" -disableAutomaticPackageResolution \
    -skipPackageUpdates archive >/dev/null 2>&1
step="Export App Store local"
xcodebuild -exportArchive -archivePath "$work/Runner.xcarchive" \
    -exportOptionsPlist "$work/ExportOptions.plist" -exportPath "$work/export" >/dev/null 2>&1
step="Contrôle de la signature et du profil intégrés"
ditto -x -k "$work/export/Runner.ipa" "$work/unpacked" >/dev/null 2>&1
payload="$work/unpacked/Payload/Runner.app"
codesign --verify --deep --strict "$payload" >/dev/null 2>&1
cd "$work"
codesign -d --extract-certificates "$payload" >/dev/null 2>&1
codesign -d --entitlements - "$payload" > "$work/entitlements.plist" 2>/dev/null
python3 "$helper" verify "$work"
mkdir -p "$app/build/ios/ipa"
install -m 600 "$work/export/Runner.ipa" "$app/build/ios/ipa/Runner.ipa"
printf '%s\n' "IPA App Store signé et vérifié dans apps/flutter/build/ios/ipa/Runner.ipa."
