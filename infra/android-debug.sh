#!/usr/bin/env bash
# Usage: bash infra/android-debug.sh [--check] https://hote-de-test | --check
set -euo pipefail
cd "$(dirname "$0")/../apps/flutter"
if [[ $# != 1 && ! ( $# == 2 && ${1:-} == --check ) ]]; then
    echo "Indiquer --check ou l’origine HTTPS de l’API de développement." >&2
    exit 2
fi
python3 - "$@" <<'PY'
import plistlib
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

def check(condition, message):
    if not condition:
        raise SystemExit(message)

ns = "{http://schemas.android.com/apk/res/android}"
src = Path("android/app/src")
required = {"android.permission." + name for name in (
    "INTERNET", "ACCESS_FINE_LOCATION", "ACCESS_COARSE_LOCATION")}
manifest = ET.parse(src / "main/AndroidManifest.xml")
for variant in ("main", "debug", "profile"):
    tree = ET.parse(src / variant / "AndroidManifest.xml")
    permissions = {p.get(ns + "name") for p in tree.findall("uses-permission")}
    check(permissions == (required if variant == "main" else {"android.permission.INTERNET"}),
          f"Permissions Android à examiner dans {variant}")
    app = tree.find("application")
    check(app is None or app.get(ns + "usesCleartextTraffic") != "true",
          "Trafic HTTP global autorisé")
entry = manifest.find("application/activity")
check(entry is not None and entry.get(ns + "exported") == "true"
      and entry.get(ns + "name") == ".MainActivity", "Activité principale inattendue")
intent = entry.find("intent-filter")
check(intent is not None and any(a.get(ns + "name") == "android.intent.action.MAIN"
      for a in intent.findall("action")) and any(
      c.get(ns + "name") == "android.intent.category.LAUNCHER"
      for c in intent.findall("category")), "Lanceur Android introuvable")

info = plistlib.loads(Path("ios/Runner/Info.plist").read_bytes())
check(info.get("NSLocationWhenInUseUsageDescription", "").strip(), "Justification iOS manquante")
check(not any(k.startswith("NSLocationAlways") for k in info)
      and "location" not in info.get("UIBackgroundModes", []),
      "Localisation iOS en arrière-plan à examiner")
check(not info.get("NSAppTransportSecurity", {}).get("NSAllowsArbitraryLoads"),
      "Exception globale ATS détectée")
print("Manifestes Android et Info.plist conformes aux contrôles de source du pilote.")
args = sys.argv[2:] if sys.argv[1] == "--check" else sys.argv[1:]
if args:
    label = r"[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?"
    match = re.fullmatch(
        rf"https://({label}(?:\.{label})*)(?::([1-9][0-9]{{0,4}}))?", args[0])
    check(match and "." in match[1] and match[1].split(".")[-1] not in {"invalid","test","example","local","localhost"} and not match[1].split(".")[-1].isdigit() and len(match[1]) <= 253 and int(match[2] or 443) <= 65535,
          "Utiliser une origine HTTPS avec hôte DNS en minuscules, sans chemin ni identifiants.")
PY
if [[ "$1" == "--check" ]]; then exit 0; fi

: "${ANDROID_HOME:?Définissez ANDROID_HOME vers le SDK Android installé.}"
: "${JAVA_HOME:?Définissez JAVA_HOME vers le JDK 17.}"
export PATH="$JAVA_HOME/bin:$ANDROID_HOME/platform-tools:$PATH"
for tool in flutter java javac; do
    command -v "$tool" >/dev/null || { echo "Outil absent : $tool" >&2; exit 1; }
done
tools="$ANDROID_HOME/build-tools/35.0.0"
for file in "$ANDROID_HOME/platforms/android-36/android.jar" "$ANDROID_HOME/ndk/27.0.12077973/source.properties" "$tools/aapt" "$tools/apksigner"; do
    [[ -f "$file" ]] || { echo "Composant SDK absent : $file" >&2; exit 1; }
done
flutter --version
flutter pub get --enforce-lockfile
flutter build apk --debug --no-pub --dart-define="API=$1"
apk=build/app/outputs/flutter-apk/app-debug.apk
test -s "$apk"
"$tools/apksigner" verify "$apk"
permissions=$("$tools/aapt" dump permissions "$apk")
printf '%s\n' "$permissions"
if grep -Fq 'android.permission.ACCESS_BACKGROUND_LOCATION' <<< "$permissions"; then
    echo "Localisation en arrière-plan dans le manifeste fusionné." >&2
    exit 1
fi
for permission in INTERNET ACCESS_FINE_LOCATION ACCESS_COARSE_LOCATION; do
    grep -Fq "android.permission.$permission'" <<< "$permissions" || { echo "Permission absente : $permission" >&2; exit 1; }
done
python3 - "$apk" <<'PY'
import hashlib
import sys
from pathlib import Path

apk = Path(sys.argv[1]).resolve()
checksum = hashlib.sha256()
with apk.open("rb") as stream:
    for block in iter(lambda: stream.read(1048576), b""):
        checksum.update(block)
print(f"{apk}\nSHA-256  {checksum.hexdigest()}")
PY
