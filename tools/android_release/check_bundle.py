"""Checks a release Android app bundle before it goes anywhere near a store.

Google Play finds these after the upload, or not at all, so the build
checks them first:

- the bundle is not signed (it is signed elsewhere, with the store's key);
- package, version, version code and target API are the expected ones;
- it asks for exactly the permissions in PERMISSIONS, so a plugin can't
  quietly add one (an advertising ID, location) to an app that promises to
  collect nothing;
- Health Connect's privacy policy link opens the policy, as Google's
  health policy requires;
- 64-bit native libraries are aligned for 16 KB memory pages.

Usage:
    python3 tools/android_release/check_bundle.py APP.aab MERGED_MANIFEST.xml \\
        --version 26.12.5 --code 261228110
"""

import argparse
import re
import struct
import sys
import xml.etree.ElementTree as ET
import zipfile

ANDROID = "{http://schemas.android.com/apk/res/android}"
PACKAGE = "io.github.aliaksandrkazarez.steady"
MIN_TARGET_SDK = 36
MAX_VERSION_CODE = 2100000000
PAGE = 16 * 1024
PT_LOAD = 1

PERMISSIONS = {
    "android.permission.health.READ_BLOOD_GLUCOSE",
    "android.permission.health.WRITE_BLOOD_GLUCOSE",
    "android.permission.health.READ_STEPS",
    "android.permission.health.READ_EXERCISE",
    "android.permission.health.READ_SLEEP",
    "android.permission.health.READ_HEALTH_DATA_HISTORY",
    "android.permission.health.READ_HEALTH_DATA_IN_BACKGROUND",
    "android.permission.POST_NOTIFICATIONS",
    "android.permission.POST_PROMOTED_NOTIFICATIONS",
    "android.permission.RECEIVE_BOOT_COMPLETED",
    "android.permission.INTERNET",
    # androidx.core adds this one: private to the app, never shown.
    f"{PACKAGE}.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION",
}


def manifest_problems(text, version, code):
    root = ET.fromstring(text)
    out = []
    for name, got, want in [
        ("package", root.get("package"), PACKAGE),
        ("versionName", root.get(ANDROID + "versionName"), version),
        ("versionCode", root.get(ANDROID + "versionCode"), code),
    ]:
        if got != want:
            out.append(f"{name} is {got}, expected {want}")
    if not re.fullmatch(r"[1-9]\d*", code) or int(code) > MAX_VERSION_CODE:
        out.append(f"version code {code} is not a number up to {MAX_VERSION_CODE}")
    sdk = root.find("uses-sdk")
    target = int(sdk.get(ANDROID + "targetSdkVersion", "0")) if sdk is not None else 0
    if target < MIN_TARGET_SDK:
        out.append(f"targets API {target}; Google Play needs {MIN_TARGET_SDK} or later")
    app = root.find("application")
    if app is not None and app.get(ANDROID + "debuggable") == "true":
        out.append("is debuggable")
    # Where Health Connect sends the person for the privacy policy: Android 13
    # and lower, then 14 and later.
    policy = f"{PACKAGE}.PrivacyPolicyActivity"
    for action, attribute in [
        ("androidx.health.ACTION_SHOW_PERMISSIONS_RATIONALE", "name"),
        ("android.intent.action.VIEW_PERMISSION_USAGE", "targetActivity"),
    ]:
        opens = [e.get(ANDROID + attribute) for e in (app if app is not None else [])
                 if any(a.get(ANDROID + "name") == action for a in e.iterfind("intent-filter/action"))]
        if opens != [policy]:
            out.append(f"{action} opens {opens or 'nothing'}, expected {policy}")
    asked = {e.get(ANDROID + "name") for e in root
             if e.tag in ("uses-permission", "uses-permission-sdk-23")}
    for p in sorted(asked - PERMISSIONS):
        out.append(f"asks for {p}, which is not on the list in check_bundle.py")
    for p in sorted(PERMISSIONS - asked):
        out.append(f"no longer asks for {p}; remove it from the list in check_bundle.py")
    return out


def load_alignment(elf):
    """The smallest alignment of the loadable segments of a 64-bit ELF file."""
    if elf[:5] != b"\x7fELF\x02":
        raise ValueError("not a 64-bit ELF file")
    offset, = struct.unpack_from("<Q", elf, 0x20)
    size, count = struct.unpack_from("<HH", elf, 0x36)
    aligns = []
    for i in range(count):
        kind, = struct.unpack_from("<I", elf, offset + i * size)
        if kind == PT_LOAD:
            align, = struct.unpack_from("<Q", elf, offset + i * size + 0x30)
            aligns.append(align)
    if not aligns:
        raise ValueError("no loadable segments")
    return min(aligns)


def bundle_problems(bundle):
    out = []
    with zipfile.ZipFile(bundle) as z:
        names = z.namelist()
        if any(re.fullmatch(r"META-INF/[^/]+\.(RSA|DSA|EC|SF)", n) for n in names):
            out.append("is signed; build it with the Gradle property steadyUnsigned=true")
        libs = [n for n in names if re.fullmatch(r"base/lib/(arm64-v8a|x86_64)/.+\.so", n)]
        if not any("/arm64-v8a/" in n for n in libs):
            out.append("has no arm64-v8a libraries")
        for n in libs:
            align = load_alignment(z.read(n))
            if align < PAGE:
                out.append(f"{n} is aligned to {align} bytes, not {PAGE}")
    return out


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("bundle")
    p.add_argument("manifest", help="the merged release AndroidManifest.xml of the same build")
    p.add_argument("--version", required=True)
    p.add_argument("--code", required=True)
    args = p.parse_args(argv)
    with open(args.manifest, encoding="utf-8") as f:
        problems = manifest_problems(f.read(), args.version, args.code)
    problems += bundle_problems(args.bundle)
    for problem in problems:
        print(f"::error::{args.bundle}: {problem}")
    if not problems:
        print(f"{args.bundle}: Steady {args.version} ({args.code}), unsigned, "
              f"{len(PERMISSIONS)} expected permissions, 16 KB pages")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
