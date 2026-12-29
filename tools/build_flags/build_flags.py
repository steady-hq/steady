#!/usr/bin/env python3
"""Build-time feature flags: which features a build includes.

Reads app/feature_flags.json. A build has a profile, "test" (TestFlight)
or "store" (App Review). For a flag that a profile leaves out, its Dart
code is cut by a --dart-define and its iOS setup (Info.plist keys,
UIBackgroundModes entries, entitlement keys) is removed before building,
so the build never declares a feature it does not have. A flag may also name
a package that wraps its plugins: the plugins are dropped from that package's
pubspec.yaml and its entry file is swapped for one without them, so no
plugin code is in the binary. Strip before `flutter pub get`.

  build_flags.py defines --profile P        the --dart-define arguments, one per line
  build_flags.py strip   --profile P        remove left-out iOS setup and plugins (prints JSON)
  build_flags.py removals --profile P       the iOS setup this profile must not have (prints JSON)
  build_flags.py verify  --profile P APP    fail if a built Runner.app still declares any of it

Run from the repo root, or pass --root.
"""

import argparse
import glob
import json
import os
import plistlib
import re
import shutil
import sys

PROFILES = ("test", "store")


def load(root):
    with open(os.path.join(root, "app", "feature_flags.json")) as f:
        manifest = json.load(f)
    flags = manifest["flags"]
    for key, flag in flags.items():
        for p in PROFILES:
            if not isinstance(flag["built"].get(p), bool):
                raise ValueError("flag %s: built.%s must be true or false" % (key, p))
        pkg = flag.get("package")
        if pkg and not {"path", "plugins", "entry", "absent"} <= set(pkg):
            raise ValueError("flag %s: package needs path, plugins, entry and absent" % key)
        if not flag["define"].startswith("STEADY_FLAG_"):
            raise ValueError("flag %s: define must start with STEADY_FLAG_" % key)
    return flags


def left_out(flags, profile):
    return {k: f for k, f in flags.items() if not f["built"][profile]}


def defines(flags, profile):
    out = ["--dart-define=STEADY_PROFILE=%s" % profile]
    for key in sorted(flags):
        f = flags[key]
        out.append("--dart-define=%s=%s" % (f["define"], "true" if f["built"][profile] else "false"))
    return out


def removals(flags, profile):
    """What a build of [profile] must not declare."""
    info, modes, ents = set(), set(), set()
    for f in left_out(flags, profile).values():
        ios = f.get("ios", {})
        info.update(ios.get("infoPlist", []))
        modes.update(ios.get("backgroundModes", []))
        ents.update(ios.get("entitlements", []))
    return {"infoPlist": sorted(info), "backgroundModes": sorted(modes), "entitlements": sorted(ents)}


def _strip_plist(path, keys, modes=()):
    with open(path, "rb") as f:
        data = plistlib.load(f)
    removed = [k for k in keys if k in data]
    for k in removed:
        del data[k]
    bg = data.get("UIBackgroundModes")
    if isinstance(bg, list):
        gone = [m for m in bg if m in modes]
        if gone:
            removed += ["UIBackgroundModes:" + m for m in gone]
            kept = [m for m in bg if m not in modes]
            if kept:
                data["UIBackgroundModes"] = kept
            else:
                del data["UIBackgroundModes"]
    if removed:
        with open(path, "wb") as f:
            plistlib.dump(data, f)
    return removed


def _drop_plugins(root, pkg):
    """Takes [pkg]'s plugins out of its pubspec and swaps its entry file."""
    base = os.path.join(root, pkg["path"])
    pubspec = os.path.join(base, "pubspec.yaml")
    with open(pubspec) as f:
        text = f.read()
    changed = []
    for plugin in pkg["plugins"]:
        # A one-line dependency only, so nothing else can be cut by mistake.
        text, n = re.subn(r"(?m)^  %s: \S.*\n" % re.escape(plugin), "", text)
        if n > 1:
            raise ValueError("%s names %s more than once" % (pubspec, plugin))
        if n:
            changed.append(plugin)
        elif re.search(r"\b%s:" % re.escape(plugin), text):
            raise ValueError("%s: cannot drop %s; give it on one line" % (pubspec, plugin))
    with open(pubspec, "w") as f:
        f.write(text)
    shutil.copyfile(os.path.join(base, pkg["absent"]), os.path.join(base, pkg["entry"]))
    return changed


def strip(root, flags, profile):
    want = removals(flags, profile)
    ios = os.path.join(root, "app", "ios")
    done = {}
    plists = [os.path.join(ios, "Runner", "Info.plist")]
    for p in plists:
        if os.path.exists(p):
            r = _strip_plist(p, want["infoPlist"], want["backgroundModes"])
            if r:
                done[os.path.relpath(p, root)] = r
    for p in sorted(glob.glob(os.path.join(ios, "*", "*.entitlements"))):
        r = _strip_plist(p, want["entitlements"])
        if r:
            done[os.path.relpath(p, root)] = r
    for f in left_out(flags, profile).values():
        if f.get("package"):
            r = _drop_plugins(root, f["package"])
            if r:
                done[f["package"]["path"]] = r
    return {"profile": profile, "leftOut": sorted(left_out(flags, profile)), "stripped": want, "changed": done}


def verify(flags, profile, app):
    """Problems with a built Runner.app (empty when it is clean)."""
    want = removals(flags, profile)
    with open(os.path.join(app, "Info.plist"), "rb") as f:
        info = plistlib.load(f)
    problems = ["Info.plist still has %s" % k for k in want["infoPlist"] if k in info]
    modes = info.get("UIBackgroundModes") or []
    problems += ["UIBackgroundModes still has %s" % m for m in want["backgroundModes"] if m in modes]
    # The binaries load the system frameworks the left-out plugins use.
    frameworks = sorted({n for f in left_out(flags, profile).values() for n in f.get("ios", {}).get("frameworks", [])})
    binaries = [os.path.join(app, info.get("CFBundleExecutable", "Runner"))]
    binaries += sorted(
        os.path.join(d, os.path.basename(d)[: -len(".framework")])
        for d in glob.glob(os.path.join(app, "Frameworks", "*.framework")))
    for path in binaries if frameworks else []:
        if not os.path.exists(path):
            continue
        with open(path, "rb") as f:
            data = f.read()
        problems += ["%s still uses %s" % (os.path.relpath(path, app), n) for n in frameworks
                     if ("/%s.framework/%s" % (n, n)).encode() in data]
    return problems


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("command", choices=["defines", "strip", "removals", "verify"])
    ap.add_argument("--profile", required=True, choices=PROFILES)
    ap.add_argument("--root", default=".")
    ap.add_argument("app", nargs="?")
    args = ap.parse_args(argv)
    flags = load(args.root)
    if args.command == "defines":
        print("\n".join(defines(flags, args.profile)))
    elif args.command == "strip":
        print(json.dumps(strip(args.root, flags, args.profile), indent=2, sort_keys=True))
    elif args.command == "removals":
        print(json.dumps(removals(flags, args.profile), sort_keys=True))
    else:
        if not args.app:
            ap.error("verify needs the path of the built Runner.app")
        problems = verify(flags, args.profile, args.app)
        for p in problems:
            print("::error::%s build: %s" % (args.profile, p))
        if problems:
            return 1
        print("%s build declares nothing it leaves out." % args.profile)
    return 0


if __name__ == "__main__":
    sys.exit(main())
