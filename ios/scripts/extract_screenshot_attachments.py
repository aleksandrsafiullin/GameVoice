#!/usr/bin/env python3
"""Extract named UI-test screenshot attachments from an .xcresult into PNGs.

Prefers `xcrun xcresulttool`, falls back to walking the bundle for PNG payloads.
Resizes every exported image to the requested App Store size (default 1320×2868).
"""
from __future__ import annotations

import argparse
import json
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

from PIL import Image


def run(cmd: list[str]) -> subprocess.CompletedProcess[str]:
    return subprocess.run(cmd, check=False, capture_output=True, text=True)


def export_via_xcresulttool(xcresult: Path, staging: Path) -> None:
    staging.mkdir(parents=True, exist_ok=True)
    # Xcode 16+: export attachments
    for args in (
        ["xcrun", "xcresulttool", "export", "attachments", "--path", str(xcresult), "--output-path", str(staging)],
        ["xcrun", "xcresulttool", "export", "--type", "attachments", "--path", str(xcresult), "--output-path", str(staging)],
    ):
        proc = run(args)
        if proc.returncode == 0 and any(staging.rglob("*")):
            return
    # Legacy: dump JSON and hope attachments are referenced as files inside the bundle
    proc = run(["xcrun", "xcresulttool", "get", "--path", str(xcresult), "--format", "json"])
    if proc.returncode == 0:
        (staging / "_xcresult.json").write_text(proc.stdout, encoding="utf-8")


def collect_pngs(root: Path) -> list[Path]:
    pngs = list(root.rglob("*.png"))
    # Also look inside the xcresult bundle itself
    return pngs


def guess_name(path: Path, fallback_index: int) -> str:
    stem = path.stem
    # Attachment names from XCTAttachment often appear in the filename or nearby JSON
    for key in (
        "1-main-live",
        "2-subtitle-region",
        "3-character-voices",
        "4-provider-settings",
        "5-language-settings",
    ):
        if key in stem or key in path.name:
            return key
    # Search sibling/parent metadata text
    for meta in list(path.parent.glob("*.json")) + list(path.parent.glob("*.txt")):
        try:
            text = meta.read_text(encoding="utf-8", errors="ignore")
        except OSError:
            continue
        for key in (
            "1-main-live",
            "2-subtitle-region",
            "3-character-voices",
            "4-provider-settings",
            "5-language-settings",
        ):
            if key in text and path.name in text:
                return key
            if key in text and stem in text:
                return key
    return f"shot-{fallback_index}"


def resize_to(path: Path, width: int, height: int, dest: Path) -> None:
    im = Image.open(path).convert("RGB")
    if im.size != (width, height):
        im = im.resize((width, height), Image.Resampling.LANCZOS)
    dest.parent.mkdir(parents=True, exist_ok=True)
    im.save(dest, format="PNG", optimize=True)


def map_from_json(json_path: Path) -> dict[str, str]:
    """Best-effort map attachment name → relative path hint from xcresulttool JSON."""
    mapping: dict[str, str] = {}
    try:
        data = json.loads(json_path.read_text(encoding="utf-8"))
    except Exception:
        return mapping

    def walk(node: object) -> None:
        if isinstance(node, dict):
            name = None
            for k in ("name", "exportedFileName", "filename", "suggestedName"):
                v = node.get(k)
                if isinstance(v, dict) and "_value" in v:
                    v = v["_value"]
                if isinstance(v, str) and v:
                    name = v
                    break
            payload = node.get("payloadRef") or node.get("exportedFileURL") or node.get("uri")
            if isinstance(payload, dict) and "_value" in payload:
                payload = payload["_value"]
            if isinstance(name, str) and isinstance(payload, str):
                mapping[name] = payload
            for v in node.values():
                walk(v)
        elif isinstance(node, list):
            for v in node:
                walk(v)

    walk(data)
    return mapping


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--xcresult", required=True, type=Path)
    ap.add_argument("--out", required=True, type=Path)
    ap.add_argument("--width", type=int, default=1320)
    ap.add_argument("--height", type=int, default=2868)
    args = ap.parse_args()

    if not args.xcresult.exists():
        print(f"MISSING xcresult: {args.xcresult}", file=sys.stderr)
        return 1

    with tempfile.TemporaryDirectory(prefix="gv-shot-") as tmp:
        staging = Path(tmp) / "attachments"
        export_via_xcresulttool(args.xcresult, staging)

        # Always also scan the xcresult tree for embedded PNGs
        pngs = collect_pngs(staging) + collect_pngs(args.xcresult)
        # Dedup by inode/size/name
        uniq: dict[str, Path] = {}
        for p in pngs:
            uniq[f"{p.name}:{p.stat().st_size}"] = p
        pngs = list(uniq.values())
        if not pngs:
            print(f"ERROR: no PNG attachments found in {args.xcresult}", file=sys.stderr)
            return 1

        name_map = {}
        json_meta = staging / "_xcresult.json"
        if json_meta.exists():
            name_map = map_from_json(json_meta)

        args.out.mkdir(parents=True, exist_ok=True)
        used: set[str] = set()
        for i, png in enumerate(sorted(pngs, key=lambda p: p.stat().st_mtime)):
            name = None
            for att_name, hint in name_map.items():
                if png.name in hint or hint.endswith(png.name) or att_name in png.name:
                    # normalize to our expected stems
                    m = re.search(
                        r"(1-main-live|2-subtitle-region|3-character-voices|4-provider-settings|5-language-settings)",
                        att_name,
                    )
                    if m:
                        name = m.group(1)
                        break
            if name is None:
                name = guess_name(png, i + 1)
            if name in used:
                name = f"{name}-extra-{i}"
            used.add(name)
            dest = args.out / f"{name}.png"
            resize_to(png, args.width, args.height, dest)
            print(f"Wrote {dest} ({args.width}x{args.height}) from {png.name}")

    # Ensure canonical five names exist — if extras were created, try to promote
    expected = [
        "1-main-live",
        "2-subtitle-region",
        "3-character-voices",
        "4-provider-settings",
        "5-language-settings",
    ]
    available = sorted(args.out.glob("*.png"))
    for exp in expected:
        target = args.out / f"{exp}.png"
        if target.exists():
            continue
        # Promote first unused shot-*
        for cand in available:
            if cand.name.startswith("shot-") or "-extra-" in cand.name:
                shutil.copy2(cand, target)
                print(f"Promoted {cand.name} → {target.name}")
                break

    missing = [e for e in expected if not (args.out / f"{e}.png").exists()]
    if missing:
        print(f"ERROR: missing screenshots: {missing}", file=sys.stderr)
        print(f"Have: {[p.name for p in args.out.glob('*.png')]}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
