import io
import struct
import unittest
import zipfile

import check_bundle as cb


POLICY = (f'<activity android:name="{cb.PACKAGE}.PrivacyPolicyActivity"><intent-filter>'
          '<action android:name="androidx.health.ACTION_SHOW_PERMISSIONS_RATIONALE"/></intent-filter></activity>'
          f'<activity-alias android:name="{cb.PACKAGE}.Usage" android:targetActivity="{cb.PACKAGE}.PrivacyPolicyActivity">'
          '<intent-filter><action android:name="android.intent.action.VIEW_PERMISSION_USAGE"/></intent-filter></activity-alias>')


def manifest(permissions=cb.PERMISSIONS, target=36, code="261228110", extra="", inside=POLICY):
    lines = "".join(f'<uses-permission android:name="{p}"/>' for p in sorted(permissions))
    return (f'<manifest xmlns:android="http://schemas.android.com/apk/res/android" '
            f'package="{cb.PACKAGE}" android:versionCode="{code}" android:versionName="26.12.5">'
            f'<uses-sdk android:minSdkVersion="26" android:targetSdkVersion="{target}"/>'
            f'{lines}<application {extra}>{inside}</application></manifest>')


def elf(align):
    header = bytearray(64)
    header[:5] = b"\x7fELF\x02"
    struct.pack_into("<Q", header, 0x20, 64)
    struct.pack_into("<HH", header, 0x36, 56, 1)
    segment = bytearray(56)
    struct.pack_into("<I", segment, 0, cb.PT_LOAD)
    struct.pack_into("<Q", segment, 0x30, align)
    return bytes(header + segment)


def bundle(files):
    data = io.BytesIO()
    with zipfile.ZipFile(data, "w") as z:
        for name, content in files.items():
            z.writestr(name, content)
    return data


class ManifestTest(unittest.TestCase):
    def check(self, text, code="261228110"):
        return cb.manifest_problems(text, "26.12.5", code)

    def test_expected(self):
        self.assertEqual(self.check(manifest()), [])

    def test_new_permission(self):
        ad_id = "com.google.android.gms.permission.AD_ID"
        problems = self.check(manifest(cb.PERMISSIONS | {ad_id}))
        self.assertEqual(len(problems), 1)
        self.assertIn(ad_id, problems[0])

    def test_lost_permission(self):
        gone = "android.permission.health.READ_STEPS"
        self.assertIn(gone, self.check(manifest(cb.PERMISSIONS - {gone}))[0])

    def test_old_target_and_debuggable(self):
        problems = self.check(manifest(target=35, extra='android:debuggable="true"'))
        self.assertEqual(len(problems), 2)

    def test_privacy_policy_link(self):
        self.assertEqual(len(self.check(manifest(inside=""))), 2)
        main = POLICY.replace("PrivacyPolicyActivity", "MainActivity")
        self.assertEqual(len(self.check(manifest(inside=main))), 2)

    def test_version_code(self):
        self.assertEqual(len(self.check(manifest(), code="261228120")), 1)
        big = "2700000001"
        self.assertEqual(len(self.check(manifest(code=big), code=big)), 1)


class BundleTest(unittest.TestCase):
    LIB = "base/lib/arm64-v8a/libapp.so"

    def test_expected(self):
        self.assertEqual(cb.bundle_problems(bundle({self.LIB: elf(16384)})), [])

    def test_signed(self):
        files = {self.LIB: elf(65536), "META-INF/ANDROIDD.RSA": b"", "META-INF/ANDROIDD.SF": b""}
        self.assertEqual(len(cb.bundle_problems(bundle(files))), 1)

    def test_small_pages(self):
        self.assertIn("4096", cb.bundle_problems(bundle({self.LIB: elf(4096)}))[0])

    def test_no_arm64(self):
        self.assertEqual(len(cb.bundle_problems(bundle({}))), 1)


if __name__ == "__main__":
    unittest.main()
