#!/usr/bin/env python3
"""Print `name\\tudid` for the best available iPhone Pro Max simulator (stdin: simctl JSON)."""
from __future__ import annotations

import json
import sys


def main() -> int:
    data = json.load(sys.stdin)
    ranked: list[tuple[int, str, str]] = []
    for runtime, devices in data.get("devices", {}).items():
        if "iOS" not in runtime and "SimRuntime.iOS" not in runtime:
            continue
        for d in devices:
            if not d.get("isAvailable"):
                continue
            name = d.get("name", "")
            if "iPhone" not in name or "Pro Max" not in name:
                continue
            score = 0
            for n, s in (("16", 300), ("15", 200), ("14", 100), ("13", 50)):
                if n in name:
                    score = s
                    break
            ranked.append((score, name, d["udid"]))
    ranked.sort(reverse=True)
    if ranked:
        print(f"{ranked[0][1]}\t{ranked[0][2]}")
        return 0
    for runtime, devices in data.get("devices", {}).items():
        for d in devices:
            if d.get("isAvailable") and "iPhone" in d.get("name", ""):
                print(f"{d['name']}\t{d['udid']}")
                return 0
    print("No iPhone simulator available", file=sys.stderr)
    return 1


if __name__ == "__main__":
    sys.exit(main())
