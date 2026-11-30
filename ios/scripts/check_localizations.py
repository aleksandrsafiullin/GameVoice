#!/usr/bin/env python3
"""
Localization gate — run in CI before xcodebuild.

Check 1: No Cyrillic in SwiftUI/UIKit string literals inside
         ios/GameVoiceApp/Sources/**/*.swift
         Flagged calls: Text(  Label(  Button(  Section(  Picker(  Toggle(
                        Stepper(  LabeledContent(  navigationTitle(
                        String(localized:  NSLocalizedString(  TextField(  SecureField(

Check 2: Every key in Localizable.xcstrings has a translation for
         each of the 6 required language codes.

Check 3: Info.plist base values contain no Cyrillic.

Check 4: Every NS*UsageDescription key present in Info.plist also
         exists in InfoPlist.xcstrings with all 6 language translations.

Exit 0 = all clear.  Exit 1 = failures found (printed to stdout).
"""
import re
import sys
import json
import plistlib
from pathlib import Path

HERE = Path(__file__).parent
REPO_ROOT = HERE.parent.parent          # GameVoice/
SOURCES = REPO_ROOT / "ios/GameVoiceApp/Sources"
XCSTRINGS = REPO_ROOT / "ios/GameVoiceApp/Resources/Localizable.xcstrings"
INFO_PLIST = REPO_ROOT / "ios/GameVoiceApp/Sources/Resources/Info.plist"
INFO_XCSTRINGS = REPO_ROOT / "ios/GameVoiceApp/Resources/InfoPlist.xcstrings"
REQUIRED_LANGS = {"en", "ar", "es", "fr", "zh-Hans", "ru"}

CYRILLIC = re.compile(r"[\u0400-\u04FF]")

CALL_RE = re.compile(
    r"""\b(?:Text|Label|Button|Section|Picker|Toggle|Stepper|LabeledContent|"""
    r"""navigationTitle|TextField|SecureField)\s*\(\s*"([^"\\]*(?:\\.[^"\\]*)*)"|"""
    r"""String\s*\(\s*localized\s*:\s*"([^"\\]*(?:\\.[^"\\]*)*)"|"""
    r"""NSLocalizedString\s*\(\s*"([^"\\]*(?:\\.[^"\\]*)*)"
    """,
    re.VERBOSE,
)

errors: list[str] = []

# ── Check 1: Cyrillic in source literals ────────────────────────────────────
for swift_file in sorted(SOURCES.rglob("*.swift")):
    lines = swift_file.read_text(encoding="utf-8").splitlines()
    for lineno, line in enumerate(lines, 1):
        stripped = line.lstrip()
        if stripped.startswith("//") or stripped.startswith("/*") or stripped.startswith("*"):
            continue
        for m in CALL_RE.finditer(line):
            literal = m.group(1) or m.group(2) or m.group(3) or ""
            if CYRILLIC.search(literal):
                rel = swift_file.relative_to(REPO_ROOT)
                errors.append(
                    f"{rel}:{lineno}: Cyrillic in string literal: "
                    f'"{literal[:70]}"'
                )

# ── Check 2: Localizable.xcstrings completeness ──────────────────────────────
if not XCSTRINGS.exists():
    errors.append(f"MISSING: {XCSTRINGS.relative_to(REPO_ROOT)}")
else:
    with open(XCSTRINGS, encoding="utf-8") as f:
        catalog = json.load(f)
    strings = catalog.get("strings", {})
    for key, entry in strings.items():
        locs = entry.get("localizations", {})
        for lang in REQUIRED_LANGS:
            if lang not in locs:
                errors.append(f"Localizable.xcstrings: '{key}' missing '{lang}'")
            elif not locs[lang].get("stringUnit", {}).get("value", "").strip():
                errors.append(f"Localizable.xcstrings: '{key}' has empty '{lang}' value")
    if strings:
        print(f"OK: {len(strings)} catalog keys × {len(REQUIRED_LANGS)} languages checked")

# ── Check 3: Info.plist base values contain no Cyrillic ──────────────────────
if not INFO_PLIST.exists():
    errors.append(f"MISSING: {INFO_PLIST.relative_to(REPO_ROOT)}")
else:
    plist_text = INFO_PLIST.read_text(encoding="utf-8")
    for lineno, line in enumerate(plist_text.splitlines(), 1):
        # Skip XML comments
        stripped = line.strip()
        if stripped.startswith("<!--") or stripped.startswith("*"):
            continue
        # Only check <string> values, not keys
        if "<string>" in line and CYRILLIC.search(line):
            errors.append(
                f"Info.plist:{lineno}: Cyrillic in base string value: "
                f"{stripped[:100]}"
            )

# ── Check 4: NS*UsageDescription keys covered in InfoPlist.xcstrings ─────────
if INFO_PLIST.exists() and INFO_XCSTRINGS.exists():
    with open(INFO_PLIST, "rb") as f:
        plist = plistlib.load(f)
    with open(INFO_XCSTRINGS, encoding="utf-8") as f:
        info_catalog = json.load(f)
    info_strings = info_catalog.get("strings", {})

    usage_keys = [k for k in plist.keys() if k.startswith("NS") and k.endswith("UsageDescription")]
    for key in usage_keys:
        if key not in info_strings:
            errors.append(f"InfoPlist.xcstrings: '{key}' (from Info.plist) is missing entirely")
            continue
        locs = info_strings[key].get("localizations", {})
        for lang in REQUIRED_LANGS:
            if lang not in locs:
                errors.append(f"InfoPlist.xcstrings: '{key}' missing '{lang}'")
            elif not locs[lang].get("stringUnit", {}).get("value", "").strip():
                errors.append(f"InfoPlist.xcstrings: '{key}' has empty '{lang}' value")
    if usage_keys:
        print(f"OK: {len(usage_keys)} NS*UsageDescription key(s) in Info.plist covered "
              f"in InfoPlist.xcstrings × {len(REQUIRED_LANGS)} languages")
elif not INFO_XCSTRINGS.exists():
    errors.append(f"MISSING: {INFO_XCSTRINGS.relative_to(REPO_ROOT)}")

# ── Report ────────────────────────────────────────────────────────────────────
if errors:
    print(f"\nLOCALIZATION ERRORS ({len(errors)} found):")
    for e in errors:
        print(f"  {e}")
    sys.exit(1)
else:
    print("Localization check passed.")
    sys.exit(0)
