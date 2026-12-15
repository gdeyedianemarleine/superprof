"""Offline checks. No Apple account, credentials, device or Xcode required."""

import hashlib
import os
import plistlib
import subprocess
import tempfile
import unittest
from datetime import datetime, timedelta
from pathlib import Path
from unittest.mock import patch
from uuid import uuid4

from infra import ios_signing as signer


ROOT = Path(__file__).resolve().parents[1]
TEAM = "TEST000001"
BUNDLE = "ci.minprof.test"


class SigningTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        # Locally generated certificate with no trust and no retained private key.
        cls.der = subprocess.run([
            "openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "2",
            "-keyout", os.devnull, "-subj", f"/OU={TEAM}/CN=Apple Distribution: Test",
            "-outform", "DER",
        ], capture_output=True, check=True).stdout
        cls.key = hashlib.sha1(cls.der).hexdigest().upper()
        cls.identity = f' 1) {cls.key} "Apple Distribution: Test"'

    def setUp(self):
        root = tempfile.TemporaryDirectory()
        self.addCleanup(root.cleanup)
        self.work = Path(root.name)
        self.uid = str(uuid4()).upper()
        self.stamp = datetime(2026, 1, 1)
        self.grants = {
            "com.apple.developer.team-identifier": TEAM,
            "application-identifier": TEAM + "." + BUNDLE,
            "get-task-allow": False,
            "beta-reports-active": True,
        }
        self.profile = {
            "UUID": self.uid,
            "CreationDate": self.stamp - timedelta(days=1),
            "ExpirationDate": self.stamp + timedelta(days=1),
            "ApplicationIdentifierPrefix": [TEAM],
            "TeamIdentifier": [TEAM],
            "Platform": ["iOS"],
            "DeveloperCertificates": [self.der],
            "Entitlements": self.grants,
        }

    def test_expired_development_and_unrelated_profiles(self):
        validate = signer.profile_info
        self.assertEqual(
            validate(self.profile, TEAM, BUNDLE, self.identity, self.stamp),
            (self.uid, self.key, self.der),
        )
        for invalid in [
            {"ExpirationDate": self.stamp},
            {"CreationDate": self.stamp + timedelta(days=1)},
            {"TeamIdentifier": ["OTHER00001"]},
            {"Platform": ["OSX"]},
            {"ProvisionedDevices": []},
            {"ProvisionsAllDevices": True},
            {"DeveloperCertificates": [b"wrong"]},
            {"UUID": "../wrong"},
            *[{"Entitlements": {**self.grants, key: value}} for key, value in [
                ("application-identifier", TEAM + ".*"),
                ("com.apple.developer.team-identifier", "OTHER00001"),
                ("beta-reports-active", False),
                ("get-task-allow", True),
                ("aps-environment", "development"),
            ]],
        ]:
            with self.subTest(field=next(iter(invalid))), self.assertRaises(ValueError):
                validate({**self.profile, **invalid}, TEAM, BUNDLE, self.identity, self.stamp)
        for bundle in ("ci.other.app", "ci.minprof.*", "ci.minprof.test;"):
            with self.assertRaises(ValueError):
                validate(self.profile, TEAM, bundle, self.identity, self.stamp)

    def test_code_identity_and_team_match(self):
        signer.certificate(self.der, TEAM)
        with self.assertRaises(ValueError):
            signer.certificate(self.der, "OTHER00001")
        for identity in ("", self.identity.replace("Distribution", "Development")):
            with self.assertRaises(ValueError):
                signer.profile_info(self.profile, TEAM, BUNDLE, identity, self.stamp)

    def test_only_release_runner_changes_in_memory(self):
        project = ROOT / "apps/flutter/ios/Runner.xcodeproj/project.pbxproj"
        original = project.read_text()
        transformed = signer.project_settings(original, TEAM, BUNDLE, self.uid, self.key)
        self.assertEqual(transformed.count(BUNDLE), 1)
        self.assertEqual(transformed.count(self.uid), 1)
        self.assertEqual(transformed.count("ci.minprof.minprof.RunnerTests"), 3)
        self.assertEqual(project.read_text(), original)
        with self.assertRaises(ValueError):
            signer.project_settings(original + original, TEAM, BUNDLE, self.uid, self.key)

    def test_never_overwrite_an_existing_profile(self):
        folder = self.work / "Provisioning Profiles"
        source = self.work / "profile.mobileprovision"
        source.write_bytes(b"temporary")
        signer.install_profile(self.work, self.uid, folder)
        target = folder / (self.uid + ".mobileprovision")
        self.assertEqual(target.read_bytes(), source.read_bytes())
        signer.remove_profile(self.work)
        self.assertFalse(target.exists())
        target.write_bytes(b"existing")
        with self.assertRaises(FileExistsError):
            signer.install_profile(self.work, self.uid, folder)
        signer.remove_profile(self.work)
        self.assertEqual(target.read_bytes(), b"existing")

    def test_restore_preserves_search_order_and_spaces(self):
        (self.work / "search-list").write_text(' "/first path"\n "/second path"\n')
        with patch.object(signer.subprocess, "run") as run:
            signer.restore(self.work)
        run.assert_called_once_with(
            ["security", "list-keychains", "-d", "user", "-s", "/first path", "/second path"],
            check=True,
        )

    def test_verify_export_rejects_substitution(self):
        payload = self.work / "unpacked/Payload/Runner.app"
        payload.mkdir(parents=True)
        options = {"teamID": TEAM, "signingCertificate": self.key,
                   "provisioningProfiles": {BUNDLE: self.uid}}
        for path, data in [
            (self.work / "profile.plist", self.profile),
            (self.work / "entitlements.plist", self.grants),
            (self.work / "ExportOptions.plist", options),
            (payload / "Info.plist", {"CFBundleIdentifier": BUNDLE}),
        ]:
            path.write_bytes(plistlib.dumps(data))
        (self.work / "codesign0").write_bytes(self.der)
        (self.work / "profile.mobileprovision").write_bytes(b"original")
        (payload / "embedded.mobileprovision").write_bytes(b"original")
        signer.verify(self.work)
        (payload / "embedded.mobileprovision").write_bytes(b"other")
        with self.assertRaises(ValueError):
            signer.verify(self.work)

    def test_missing_input_fails_without_printing_values(self):
        script = ROOT / "infra/sign-ios.sh"
        subprocess.run(["bash", "-n", script], check=True)
        result = subprocess.run(["bash", script], capture_output=True,
                                env={"PATH": os.environ["PATH"], "IOS_CERT_PASSWORD": "never-print"})
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn(b"never-print", result.stdout + result.stderr)
