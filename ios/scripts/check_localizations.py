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

Exit 0 = all clear.  Exit 1 = failures found (printed to stdout).
"""
import re
import sys
import json
from pathlib import Path

HERE = Path(__file__).parent
REPO_ROOT = HERE.parent.parent          # GameVoice/
SOURCES = REPO_ROOT / "ios/GameVoiceApp/Sources"
XCSTRINGS = REPO_ROOT / "ios/GameVoiceApp/Resources/Localizable.xcstrings"
REQUIRED_LANGS = {"en", "ar", "es", "fr", "zh-Hans", "ru"}

CYRILLIC = re.compile(r"[\u0400-\u04FF]")

# Pattern: capture the first string argument of these SwiftUI/string calls.
# We only flag a literal that DIRECTLY contains Cyrillic — not a computed value.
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
        # Skip pure comment lines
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

# ── Check 2: xcstrings completeness ─────────────────────────────────────────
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
                errors.append(f"xcstrings: '{key}' missing '{lang}'")
            elif not locs[lang].get("stringUnit", {}).get("value", "").strip():
                errors.append(f"xcstrings: '{key}' has empty '{lang}' value")
    if strings:
        print(f"OK: {len(strings)} catalog keys × {len(REQUIRED_LANGS)} languages checked")

# ── Report ───────────────────────────────────────────────────────────────────
if errors:
    print(f"\nLOCALIZATION ERRORS ({len(errors)} found):")
    for e in errors:
        print(f"  {e}")
    sys.exit(1)
else:
    print("Localization check passed.")
    sys.exit(0)
