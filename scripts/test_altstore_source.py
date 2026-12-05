import plistlib
from pathlib import Path
import tempfile
import unittest
import zipfile
from altstore_source import make_source


class SourceTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.ipa = Path(self.temp.name) / "Scrobr.ipa"
        self.info = {"CFBundleIdentifier": "net.aerya.scrobr", "CFBundleShortVersionString": "1.12.23",
                     "CFBundleVersion": "4", "MinimumOSVersion": "15.0",
                     "NSCameraUsageDescription": "Scan QR codes"}
        self.write_ipa()

    def write_ipa(self):
        with zipfile.ZipFile(self.ipa, "w") as archive:
            archive.writestr("Payload/Runner.app/Info.plist", plistlib.dumps(self.info))

    def test_metadata_matches_actual_ipa(self):
        source = make_source(self.ipa, "Aerya/scrobr", "ios-v1.12.23")
        app = source["apps"][0]
        version = app["versions"][0]
        self.assertEqual(version["version"], self.info["CFBundleShortVersionString"])
        self.assertEqual(version["buildVersion"], "4")
        self.assertEqual(version["size"], self.ipa.stat().st_size)
        self.assertEqual(app["appPermissions"]["privacy"], {"NSCameraUsageDescription": "Scan QR codes"})

    def test_republish_replaces_entry_and_keeps_newest_first(self):
        source = make_source(self.ipa, "Aerya/scrobr", "ios-v1.12.23")
        source = make_source(self.ipa, "Aerya/scrobr", "ios-v1.12.23", source)
        self.assertEqual(len(source["apps"][0]["versions"]), 1)
        self.info["CFBundleShortVersionString"] = "1.12.22"
        self.write_ipa()
        source = make_source(self.ipa, "Aerya/scrobr", "ios-v1.12.22", source)
        self.assertEqual(source["apps"][0]["versions"][0]["version"], "1.12.23")

    def test_rejects_wrong_app(self):
        self.info["CFBundleIdentifier"] = "invalid.application"
        self.write_ipa()
        with self.assertRaises(ValueError):
            make_source(self.ipa, "Aerya/scrobr", "ios-v1.12.23")


if __name__ == "__main__":
    unittest.main()
