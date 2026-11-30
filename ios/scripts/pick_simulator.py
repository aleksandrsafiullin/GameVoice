#!/usr/bin/env python3
"""
Print an xcodebuild -destination string for the best available iPhone simulator.
Reads `xcrun simctl list devices available -j` from stdin.
Priority: iPhone 16 Pro > iPhone 15 Pro > iPhone 15 > iPhone 14 > any iPhone.
"""
import sys
import json

data = json.load(sys.stdin)

iphones = []
for runtime, devices in data.get("devices", {}).items():
    if "iOS" not in runtime:
        continue
    for d in devices:
        if d.get("isAvailable") and "iPhone" in d.get("name", ""):
            iphones.append((d["name"], d["udid"]))


def rank(item):
    name = item[0]
    if "16 Pro" in name:
        return (0, name)
    if "16" in name:
        return (1, name)
    if "15 Pro" in name:
        return (2, name)
    if "15" in name:
        return (3, name)
    if "14 Pro" in name:
        return (4, name)
    if "14" in name:
        return (5, name)
    return (9, name)


iphones.sort(key=rank)

if iphones:
    name, udid = iphones[0]
    print(f"platform=iOS Simulator,name={name}")
else:
    print("platform=iOS Simulator,name=iPhone 15 Pro,OS=latest")
