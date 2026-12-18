"""Run with the path to the SwiftPM-resolved opencv2.xcframework."""
import filecmp
import importlib.util
from pathlib import Path
import plistlib
import shutil
import sys
import tempfile
import unittest


script = Path(__file__).with_name("prepare-opencv.py")
spec = importlib.util.spec_from_file_location("prepare_opencv", script)
opencv = importlib.util.module_from_spec(spec)
spec.loader.exec_module(opencv)


class OpenCVTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.source = xcframework / "ios-arm64/opencv2.framework"
        self.output = self.root / "OpenCVEmbed/opencv2.framework"

    def test_pinned_device_and_simulator(self):
        for platform, folder in (("iphoneos", "ios-arm64"),
                                 ("iphonesimulator", "ios-arm64_x86_64-simulator")):
            with self.subTest(platform=platform):
                source = xcframework / folder / "opencv2.framework"
                info = (source / "Info.plist").read_bytes()
                opencv.prepare(source, self.output, platform, "17.0")
                expected = plistlib.loads(info)
                self.assertEqual(expected["MinimumOSVersion"], "100.0")
                expected["MinimumOSVersion"] = "17.0"
                self.assertEqual(plistlib.loads((self.output / "Info.plist").read_bytes()), expected)
                self.assertEqual((source / "Info.plist").read_bytes(), info)
                for name in ("opencv2", "PrivacyInfo.xcprivacy"):
                    self.assertFalse((source / name).samefile(self.output / name))
                    self.assertTrue(filecmp.cmp(source / name, self.output / name, shallow=False))

    def test_invalid_destinations_and_targets(self):
        for dst, platform, version in ((self.source, "iphoneos", "17.0"),
                                       (self.output, "iphoneos", "11.0"),
                                       (self.output, "iphonesimulator", "13.0"),
                                       (self.output, "iphoneos", "17.beta"),
                                       (self.output, "macosx", "17.0"),
                                       (self.output, "iphonesimulator", "17.0")):
            with self.subTest(platform=platform, version=version), self.assertRaises(ValueError):
                opencv.prepare(self.source, dst, platform, version)

    def test_unreviewed_resources(self):
        source = self.root / "input"
        shutil.copytree(self.source, source, ignore=shutil.ignore_patterns("Headers", "Modules"))
        for folder in ("Headers", "Modules"):
            (source / folder).mkdir()
        extra = source / "extra"
        extra.touch()
        with self.assertRaisesRegex(ValueError, "layout"):
            opencv.prepare(source, self.output, "iphoneos", "17.0")
        extra.unlink()
        for name in ("PrivacyInfo.xcprivacy", "Info.plist", "opencv2"):
            with self.subTest(name=name):
                (source / name).write_bytes(b"changed")
                with self.assertRaisesRegex(ValueError, "Unreviewed OpenCV input"):
                    opencv.prepare(source, self.output, "iphoneos", "17.0")
                shutil.copyfile(self.source / name, source / name)
        self.assertFalse((self.output / "Info.plist").exists())


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    xcframework = Path(sys.argv.pop())
    unittest.main()
