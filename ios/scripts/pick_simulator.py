#!/usr/bin/env python3
"""
Print an xcodebuild -destination string using the UDID of the best available
iPhone simulator.  Reads `xcrun simctl list devices available -j` from stdin.
Priority: iPhone 16 Pro > iPhone 16 > iPhone 16e > iPhone 15 Pro > iPhone 15
        > iPhone 14 Pro > iPhone 14 > any iPhone.
Using the UDID avoids xcodebuild "unable to find device matching name" errors
when the requested OS version is not explicitly listed.
"""
import sys
import json


def rank(name: str) -> tuple:
    if "16 Pro" in name:
        return (0, name)
    if "16e" in name:
        return (1, name)
    if "16" in name:
        return (2, name)
    if "15 Pro" in name:
        return (3, name)
    if "15" in name:
        return (4, name)
    if "14 Pro" in name:
        return (5, name)
    if "14" in name:
        return (6, name)
    return (9, name)


data = json.load(sys.stdin)

iphones = []
for runtime, devices in data.get("devices", {}).items():
    if "iOS" not in runtime and "com.apple.CoreSimulator.SimRuntime.iOS" not in runtime:
        continue
    for d in devices:
        if d.get("isAvailable") and "iPhone" in d.get("name", ""):
            iphones.append((d["name"], d["udid"]))

if not iphones:
    # Fall back — let xcodebuild pick whatever is available
    print("platform=iOS Simulator,name=iPhone 16e,OS=latest")
    sys.exit(0)

iphones.sort(key=lambda x: rank(x[0]))
name, udid = iphones[0]
print(f"platform=iOS Simulator,id={udid}", flush=True)
sys.stderr.write(f"Selected simulator: {name} ({udid})\n")
