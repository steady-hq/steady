import json
import os
import plistlib
import shutil
import tempfile
import unittest

import build_flags as bf

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(HERE))

MANIFEST = {
    "flags": {
        "radio": {
            "define": "STEADY_FLAG_RADIO",
            "built": {"test": True, "store": False},
            "ios": {
                "infoPlist": ["NSRadioUsageDescription"],
                "backgroundModes": ["radio-central"],
                "entitlements": ["com.example.radio"],
                "frameworks": ["CoreRadio"],
            },
            "package": {
                "path": "packages/radio",
                "plugins": ["radio_plugin"],
                "entry": "lib/radio.dart",
                "absent": "lib/src/absent.dart",
            },
        },
        "plain": {"define": "STEADY_FLAG_PLAIN", "built": {"test": True, "store": True}},
    }
}


PUBSPEC = """name: radio
dependencies:
  core:
    path: ../core
  radio_plugin: 1.2.3
  meta: ^1.0.0
"""


class Fixture(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = self.tmp.name
        os.makedirs(os.path.join(self.root, "app", "ios", "Runner"))
        os.makedirs(os.path.join(self.root, "app", "ios", "Widgets"))
        with open(os.path.join(self.root, "app", "feature_flags.json"), "w") as f:
            json.dump(MANIFEST, f)
        self.info = os.path.join(self.root, "app", "ios", "Runner", "Info.plist")
        self.write(self.info, {
            "CFBundleName": "Steady",
            "NSRadioUsageDescription": "Finds radios.",
            "UIBackgroundModes": ["fetch", "radio-central"],
        })
        self.ents = os.path.join(self.root, "app", "ios", "Runner", "Runner.entitlements")
        self.write(self.ents, {"com.apple.developer.healthkit": True, "com.example.radio": True})
        self.widget = os.path.join(self.root, "app", "ios", "Widgets", "Widgets.entitlements")
        self.write(self.widget, {"keychain-access-groups": ["x"]})

        self.package = os.path.join(self.root, "packages", "radio")
        os.makedirs(os.path.join(self.package, "lib", "src"))
        self.text("pubspec.yaml", PUBSPEC)
        self.text("lib/radio.dart", "real")
        self.text("lib/src/absent.dart", "absent")

    def text(self, name, content=None):
        path = os.path.join(self.package, name)
        if content is None:
            with open(path) as f:
                return f.read()
        with open(path, "w") as f:
            f.write(content)

    def tearDown(self):
        self.tmp.cleanup()

    def write(self, path, data):
        with open(path, "wb") as f:
            plistlib.dump(data, f)

    def read(self, path):
        with open(path, "rb") as f:
            return plistlib.load(f)

    def flags(self):
        return bf.load(self.root)


class DefinesTest(Fixture):
    def test_profile_and_built_flags(self):
        self.assertEqual(bf.defines(self.flags(), "store"), [
            "--dart-define=STEADY_PROFILE=store",
            "--dart-define=STEADY_FLAG_PLAIN=true",
            "--dart-define=STEADY_FLAG_RADIO=false",
        ])
        self.assertIn("--dart-define=STEADY_FLAG_RADIO=true", bf.defines(self.flags(), "test"))


class StripTest(Fixture):
    def test_store_build_loses_the_left_out_setup(self):
        report = bf.strip(self.root, self.flags(), "store")
        self.assertEqual(report["leftOut"], ["radio"])
        info = self.read(self.info)
        self.assertNotIn("NSRadioUsageDescription", info)
        self.assertEqual(info["UIBackgroundModes"], ["fetch"])
        self.assertEqual(info["CFBundleName"], "Steady")
        self.assertEqual(self.read(self.ents), {"com.apple.developer.healthkit": True})
        self.assertEqual(self.read(self.widget), {"keychain-access-groups": ["x"]})
        self.assertEqual(sorted(report["changed"]), [
            "app/ios/Runner/Info.plist", "app/ios/Runner/Runner.entitlements", "packages/radio"])

    def test_store_build_loses_the_plugins(self):
        bf.strip(self.root, self.flags(), "store")
        self.assertEqual(self.text("pubspec.yaml"), PUBSPEC.replace("  radio_plugin: 1.2.3\n", ""))
        self.assertEqual(self.text("lib/radio.dart"), "absent")
        # Stripping twice changes nothing more.
        self.assertNotIn("packages/radio", bf.strip(self.root, self.flags(), "store")["changed"])

    def test_a_plugin_it_cannot_drop_is_an_error(self):
        self.text("pubspec.yaml", "dependencies:\n  radio_plugin:\n    git: x\n")
        with self.assertRaises(ValueError):
            bf.strip(self.root, self.flags(), "store")

    def test_last_background_mode_removes_the_key(self):
        self.write(self.info, {"UIBackgroundModes": ["radio-central"]})
        bf.strip(self.root, self.flags(), "store")
        self.assertNotIn("UIBackgroundModes", self.read(self.info))

    def test_test_build_keeps_everything(self):
        before = open(self.info, "rb").read()
        report = bf.strip(self.root, self.flags(), "test")
        self.assertEqual(report["changed"], {})
        self.assertEqual(open(self.info, "rb").read(), before)
        self.assertEqual(self.text("pubspec.yaml"), PUBSPEC)
        self.assertEqual(self.text("lib/radio.dart"), "real")


class VerifyTest(Fixture):
    def app(self, info):
        app = os.path.join(self.root, "Runner.app")
        os.makedirs(app, exist_ok=True)
        self.write(os.path.join(app, "Info.plist"), info)
        return app

    def test_flags_what_is_left(self):
        app = self.app({"NSRadioUsageDescription": "x", "UIBackgroundModes": ["radio-central"]})
        self.assertEqual(len(bf.verify(self.flags(), "store", app)), 2)
        self.assertEqual(bf.verify(self.flags(), "test", app), [])

    def test_finds_a_left_out_framework_in_the_binaries(self):
        app = self.app({"CFBundleExecutable": "Runner"})
        with open(os.path.join(app, "Runner"), "wb") as f:
            f.write(b"\0/System/Library/Frameworks/CoreRadio.framework/CoreRadio\0")
        self.assertEqual(bf.verify(self.flags(), "store", app), ["Runner still uses CoreRadio"])
        self.assertEqual(bf.verify(self.flags(), "test", app), [])

    def test_clean_build_passes(self):
        app = self.app({"UIBackgroundModes": ["fetch"]})
        self.assertEqual(bf.verify(self.flags(), "store", app), [])


class ManifestTest(unittest.TestCase):
    def test_the_real_manifest_loads(self):
        flags = bf.load(REPO)
        self.assertIn("librelinkup", flags)

    def test_the_real_packages_can_be_stripped(self):
        for flag in bf.load(REPO).values():
            pkg = flag.get("package")
            if not pkg:
                continue
            with tempfile.TemporaryDirectory() as root:
                shutil.copytree(os.path.join(REPO, pkg["path"]), os.path.join(root, pkg["path"]),
                                ignore=shutil.ignore_patterns(".dart_tool", "build"))
                self.assertEqual(bf._drop_plugins(root, pkg), pkg["plugins"])

    def test_bad_manifest_is_refused(self):
        with tempfile.TemporaryDirectory() as root:
            os.makedirs(os.path.join(root, "app"))
            with open(os.path.join(root, "app", "feature_flags.json"), "w") as f:
                json.dump({"flags": {"x": {"define": "X", "built": {"test": True, "store": True}}}}, f)
            with self.assertRaises(ValueError):
                bf.load(root)


if __name__ == "__main__":
    unittest.main()
