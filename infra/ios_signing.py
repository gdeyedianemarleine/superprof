"""Offline checks and ephemeral files for sign-ios.sh. Python standard library only."""

import base64
import hashlib
import os
import plistlib
import re
import shlex
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path
from uuid import UUID


class SigningError(ValueError):
    """Only constant, non-sensitive diagnostic messages."""


def check(ok, message):
    if not ok:
        raise SigningError(message)


def decode(work):
    for name, variable in (
        ("distribution.p12", "IOS_CERT_BASE64"),
        ("profile.mobileprovision", "IOS_PROFILE_BASE64"),
    ):
        encoded = "".join(os.environ[variable].split())
        data = base64.b64decode(encoded, validate=True)
        check(data, "Données de signature vides.")
        (work / name).write_bytes(data)


def certificate(der, team):
    # find-identity already restricts the list to valid codesigning identities
    # with a private key. Check the OU of that exact leaf, not its display name.
    output = subprocess.run(
        ["openssl", "x509", "-inform", "DER", "-noout", "-subject",
         "-nameopt", "sep_multiline,sname", "-checkend", "0"],
        input=der, capture_output=True, check=True,
    ).stdout.decode()
    check(re.findall(r"^\s*OU\s*=\s*(\S+)\s*$", output, re.M) == [team],
          "Le certificat ne relève pas de l’équipe attendue.")
    check(re.search(r"^\s*CN\s*=\s*(Apple Distribution|iPhone Distribution):", output, re.M),
          "Certificat de distribution Apple requis.")


def profile_info(profile, team, bundle, identities, instant):
    check(re.fullmatch(r"[A-Z0-9]{10}", team), "Équipe Apple invalide.")
    check(len(bundle) <= 255 and re.fullmatch(r"[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+", bundle),
          "Identifiant d’application invalide.")
    uid = profile["UUID"]
    check(str(UUID(uid)) == uid.lower(), "UUID du profil invalide.")
    check(profile["CreationDate"] <= instant < profile["ExpirationDate"],
          "Profil de signature expiré ou pas encore valide.")
    check(profile["TeamIdentifier"] == [team] and "iOS" in profile["Platform"],
          "Équipe ou plateforme du profil incompatible.")
    grants = profile["Entitlements"]
    check("ProvisionedDevices" not in profile and not profile.get("ProvisionsAllDevices")
          and grants.get("get-task-allow") is False
          and grants.get("beta-reports-active") is True
          and grants.get("aps-environment", "production") == "production",
          "Profil de distribution App Store iOS requis.")
    prefixes = profile["ApplicationIdentifierPrefix"]
    check(len(prefixes) == 1 and re.fullmatch(r"[A-Z0-9]{10}", prefixes[0])
          and grants["com.apple.developer.team-identifier"] == team
          and grants["application-identifier"] == prefixes[0] + "." + bundle,
          "Le profil doit cibler exactement l’application et son équipe.")
    # Xcode and security find-identity use SHA-1 as a certificate identifier.
    available = {
        key.upper() for key in re.findall(
            r'^\s*\d+\)\s+([a-fA-F0-9]{40})\s+"(?:Apple Distribution|iPhone Distribution):',
            identities, re.M)
    }
    matches = {
        hashlib.sha1(der).hexdigest().upper(): der
        for der in profile["DeveloperCertificates"]
    }
    selected = available.intersection(matches)
    check(len(selected) == 1,
          "Une seule identité de distribution valide du profil doit être présente.")
    key = selected.pop()
    return uid, key, matches[key]


def project_settings(text, team, bundle, uid, key):
    # Only Runner Release uses Release.xcconfig and the Runner plist together.
    blocks = re.compile(
        r"/\* Release \*/ = \{\s+isa = XCBuildConfiguration;[^{}]*"
        r"/\* Release\.xcconfig \*/;\s+buildSettings = \{[^{}]*\}", re.M)
    targets = [m for m in blocks.finditer(text) if "Runner/Info.plist" in m[0]]
    check(len(targets) == 1, "Configuration Release de Runner introuvable ou ambiguë.")
    target = targets[0]
    settings = [
        f"PRODUCT_BUNDLE_IDENTIFIER = {bundle};",
        f"DEVELOPMENT_TEAM = {team};",
        "CODE_SIGN_STYLE = Manual;",
        f'CODE_SIGN_IDENTITY = "{key}";',
        f'"CODE_SIGN_IDENTITY[sdk=iphoneos*]" = "{key}";',
        f'PROVISIONING_PROFILE_SPECIFIER = "{uid}";',
    ]
    changed, count = re.subn(
        r"PRODUCT_BUNDLE_IDENTIFIER = [A-Za-z0-9.-]+;",
        "\n\t\t\t\t".join(settings), target[0])
    check(count == 1, "Identifiant de Runner inattendu.")
    return text[:target.start()] + changed + text[target.end():]


def install_profile(work, uid, directory):
    directory.mkdir(parents=True, exist_ok=True)
    dest = directory / (uid + ".mobileprovision")
    (work / "profile.path").write_text(str(dest))
    # Atomic, never overwrite a profile already installed on the runner.
    os.link(work / "profile.mobileprovision", dest)


def remove_profile(work):
    dest = Path((work / "profile.path").read_text())
    if dest.exists() and dest.samefile(work / "profile.mobileprovision"):
        dest.unlink()


def prepare(work):
    team = os.environ.pop("IOS_TEAM_ID")
    bundle = os.environ.pop("IOS_BUNDLE_ID")
    profile = plistlib.loads((work / "profile.plist").read_bytes())
    uid, key, der = profile_info(
        profile, team, bundle, (work / "identities").read_text(),
        datetime.now(timezone.utc).replace(tzinfo=None))
    certificate(der, team)
    project = work / "ios/Runner.xcodeproj/project.pbxproj"
    project.write_text(project_settings(project.read_text(), team, bundle, uid, key))
    options = {
        "method": "app-store-connect", "destination": "export",
        "signingStyle": "manual", "teamID": team, "signingCertificate": key,
        "provisioningProfiles": {bundle: uid}, "manageAppVersionAndBuildNumber": False,
    }
    (work / "ExportOptions.plist").write_bytes(plistlib.dumps(options))
    install_profile(work, uid, Path.home() / "Library/Developer/Xcode/UserData/Provisioning Profiles")


def verify(work):
    app = work / "unpacked/Payload/Runner.app"
    options = plistlib.loads((work / "ExportOptions.plist").read_bytes())
    info = plistlib.loads((app / "Info.plist").read_bytes())
    grants = plistlib.loads((work / "entitlements.plist").read_bytes())
    profile = plistlib.loads((work / "profile.plist").read_bytes())
    cert = (work / "codesign0").read_bytes()
    check(info["CFBundleIdentifier"] in options["provisioningProfiles"]
          and grants["com.apple.developer.team-identifier"] == options["teamID"]
          and grants["application-identifier"] == profile["Entitlements"]["application-identifier"]
          and grants.get("get-task-allow", False) is False
          and cert in profile["DeveloperCertificates"]
          and hashlib.sha1(cert).hexdigest().upper() == options["signingCertificate"]
          and (app / "embedded.mobileprovision").read_bytes() == (work / "profile.mobileprovision").read_bytes(),
          "Identité ou profil de l’IPA inattendu.")


def restore(work):
    previous = shlex.split((work / "search-list").read_text())
    subprocess.run(["security", "list-keychains", "-d", "user", "-s", *previous], check=True)


if __name__ == "__main__":
    try:
        action, path = sys.argv[1:]
        {"decode": decode, "prepare": prepare, "verify": verify,
         "restore": restore, "remove-profile": remove_profile}[action](Path(path))
    except SigningError as error:
        raise SystemExit(str(error)) from None
    except Exception:
        # Do not print exception objects: many include paths or certificate contents.
        raise SystemExit("Vérifiez les éléments de signature et le profil App Store.") from None
