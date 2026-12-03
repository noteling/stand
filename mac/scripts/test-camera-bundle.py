#!/usr/bin/env python3
"""Camera assembly policy checks using throwaway app bundles; no signing/account/activation calls."""
import os
from pathlib import Path
import plistlib
import subprocess
import tempfile
import unittest


SCRIPT = Path(__file__).resolve().with_name("camera-bundle.sh")


class CameraBundlePolicy(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix="stand-camera-bundle-")
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.app = self.root / "Stand.app"
        contents = self.app / "Contents"
        contents.mkdir(parents=True)
        (contents / "Info.plist").write_bytes(plistlib.dumps({
            "CFBundleIdentifier": "app.stand.mac",
            "CFBundleVersion": "20261202-2345",
            "CFBundleShortVersionString": "0.2.0",
        }))
        self.extension = contents / "Library/SystemExtensions/app.stand.mac.camera.systemextension"
        self.binary = self.root / "camera-fixture"
        self.binary.write_text("#!/bin/sh\nexit 0\n")
        self.binary.chmod(0o700)
        # These fixtures must never reach a real account/signing command, even on a signed-in host.
        self.commands = self.root / "commands"
        self.commands.mkdir()
        for name in ("security", "codesign"):
            command = self.commands / name
            command.write_text("#!/bin/sh\necho 'Unexpected Apple command' >&2\nexit 99\n")
            command.chmod(0o700)

    def run_helper(self, *, distribution=True, settings=None):
        environment = {key: value for key, value in os.environ.items() if not key.startswith("STAND_CAMERA_")}
        environment["PATH"] = str(self.commands) + os.pathsep + environment["PATH"]
        environment.update(settings or {})
        arguments = ["/bin/bash", str(SCRIPT), str(self.app), str(self.binary), "-"]
        if distribution:
            arguments.append("--distribution")
        return subprocess.run(arguments, env=environment, capture_output=True, text=True)

    def test_distribution_without_profiles_omits_camera_and_keeps_preview(self):
        # Also prove that reusing an assembly tree cannot leave a previously bundled extension.
        self.extension.mkdir(parents=True)
        (self.extension / "old-binary").write_text("stale")
        (self.app / "Contents/embedded.provisionprofile").write_text("old-profile")
        result = self.run_helper()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("Camera omitted from distribution", result.stdout)
        self.assertFalse(self.extension.exists())
        info = plistlib.loads((self.app / "Contents/Info.plist").read_bytes())
        self.assertIs(info["StandCameraActivationReady"], False)
        self.assertIs(info["StandCameraIncluded"], False)
        self.assertIn("NSSystemExtensionUsageDescription", info)
        host = plistlib.loads((self.app / "Contents/Resources/StandCameraHost.entitlements").read_bytes())
        self.assertNotIn("com.apple.developer.system-extension.install", host)
        self.assertFalse((self.app / "Contents/embedded.provisionprofile").exists())

    def test_half_configured_profiles_refuse_instead_of_silently_omitting(self):
        for variable in ("STAND_CAMERA_HOST_PROFILE", "STAND_CAMERA_EXTENSION_PROFILE"):
            with self.subTest(variable=variable):
                result = self.run_helper(settings={variable: "/not-read/profile"})
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("needs both", result.stderr)
                self.assertNotIn("Unexpected Apple command", result.stderr)

    def test_required_camera_without_profiles_refuses(self):
        result = self.run_helper(settings={"STAND_CAMERA_REQUIRED": "1"})
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("requires both Apple-issued", result.stderr)
        self.assertNotIn("Unexpected Apple command", result.stderr)

    def test_invalid_camera_build_version_refuses_before_codesigning(self):
        for version in ("date-1234", "0", "1.2.3.4", "10000", "1.100", "1\n"):
            with self.subTest(version=version):
                result = self.run_helper(distribution=False, settings={"STAND_CAMERA_BUILD": version})
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("STAND_CAMERA_BUILD must be a numeric bundle version", result.stderr)
                self.assertNotIn("Unexpected Apple command", result.stderr)

    # Offline stand-ins for the two Apple commands: `security cms -D -i PROFILE` prints the
    # fixture plist as-is, and `codesign` only records that it was asked. No keychain,
    # account or real profile is touched.
    def signed_run(self, host_groups, extension_groups):
        fakes = self.root / "fakes"
        fakes.mkdir(exist_ok=True)
        (fakes / "security").write_text('#!/bin/sh\n[ "$1 $2 $3" = "cms -D -i" ] || exit 98\nexec cat "$4"\n')
        (fakes / "codesign").write_text('#!/bin/sh\necho "$@" >> "%s"\nexit 0\n' % (self.root / "codesign.log"))
        for name in ("security", "codesign"):
            (fakes / name).chmod(0o700)
        team = "ABCDE12345"
        profiles = {}
        for kind, identifier, groups in (("host", "app.stand.mac", host_groups),
                                         ("extension", "app.stand.mac.camera", extension_groups)):
            entitlements = {"com.apple.application-identifier": team + "." + identifier}
            if kind == "host":
                entitlements["com.apple.developer.system-extension.install"] = True
            if groups is not None:
                entitlements["com.apple.security.application-groups"] = groups
            path = self.root / (kind + ".provisionprofile")
            path.write_bytes(plistlib.dumps({"TeamIdentifier": [team], "Entitlements": entitlements}))
            profiles[kind] = str(path)
        environment = {key: value for key, value in os.environ.items() if not key.startswith("STAND_CAMERA_")}
        environment["PATH"] = str(fakes) + os.pathsep + environment["PATH"]
        environment.update({"STAND_CAMERA_HOST_PROFILE": profiles["host"],
                            "STAND_CAMERA_EXTENSION_PROFILE": profiles["extension"]})
        arguments = ["/bin/bash", str(SCRIPT), str(self.app), str(self.binary),
                     "Developer ID Application: Fixture (" + team + ")", "--distribution"]
        return subprocess.run(arguments, env=environment, capture_output=True, text=True)

    def test_profiles_without_any_app_group_are_accepted_with_the_team_group(self):
        # The Apple portal registers only group.-prefixed App Groups, so a profile for the
        # team-prefixed group lists none at all. Absent and empty lists both mean "none listed".
        for groups in (None, []):
            with self.subTest(groups=groups):
                result = self.signed_run(groups, groups)
                self.assertEqual(result.returncode, 0, result.stderr)
                info = plistlib.loads((self.app / "Contents/Info.plist").read_bytes())
                self.assertIs(info["StandCameraActivationReady"], True)
                self.assertIs(info["StandCameraIncluded"], True)
                camera = plistlib.loads((self.app / "Contents/Resources/StandCameraExtension.entitlements").read_bytes())
                self.assertEqual(camera["com.apple.security.application-groups"], ["ABCDE12345.app.stand.camera"])
                host = plistlib.loads((self.app / "Contents/Resources/StandCameraHost.entitlements").read_bytes())
                self.assertEqual(host["com.apple.security.application-groups"], ["ABCDE12345.app.stand.camera"])

    def test_profile_listing_other_app_groups_only_is_refused(self):
        for host_groups, extension_groups in ((["group.app.stand.camera"], None),
                                              (None, ["group.app.stand.camera"]),
                                              (["ABCDE12345.other"], ["ABCDE12345.other"])):
            with self.subTest(host=host_groups, extension=extension_groups):
                result = self.signed_run(host_groups, extension_groups)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("App Group is not granted", result.stderr)

    def test_profile_listing_the_team_group_is_still_accepted(self):
        for groups in (["ABCDE12345.app.stand.camera"], ["ABCDE12345.*"]):
            with self.subTest(groups=groups):
                result = self.signed_run(groups, groups)
                self.assertEqual(result.returncode, 0, result.stderr)


if __name__ == "__main__":
    unittest.main(verbosity=2)
