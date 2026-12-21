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
CORE_SOURCES = REPO_ROOT / "ios/GameVoiceCore/Sources"
XCSTRINGS = REPO_ROOT / "ios/GameVoiceApp/Resources/Localizable.xcstrings"
INFO_PLIST = REPO_ROOT / "ios/GameVoiceApp/Sources/Resources/Info.plist"
INFO_XCSTRINGS = REPO_ROOT / "ios/GameVoiceApp/Resources/InfoPlist.xcstrings"
REQUIRED_LANGS = {"en", "ar", "es", "fr", "zh-Hans", "ru"}

CYRILLIC = re.compile(r"[\u0400-\u04FF]")

# Check 1a: SwiftUI/UIKit call sites in the App sources (must use English keys)
SWIFTUI_CALL_RE = re.compile(
    r"""\b(?:Text|Label|Button|Section|Picker|Toggle|Stepper|LabeledContent|"""
    r"""navigationTitle|TextField|SecureField)\s*\(\s*"([^"\\]*(?:\\.[^"\\]*)*)"|"""
    r"""String\s*\(\s*localized\s*:\s*"([^"\\]*(?:\\.[^"\\]*)*)"|"""
    r"""NSLocalizedString\s*\(\s*"([^"\\]*(?:\\.[^"\\]*)*)"|"""
    r"""L10n\s*\.\s*t\s*\(\s*"([^"\\]*(?:\\.[^"\\]*)*)"
    """,
    re.VERBOSE,
)

# Check 1b: ANY quoted string literal in Core — catches skip reasons, error messages, etc.
# These strings can reach the UI via DebugInfo or PipelineEvent.
ANY_STRING_RE = re.compile(r'"([^"\\]*(?:\\.[^"\\]*)*)"')

errors: list[str] = []

# ── Check 1a: Cyrillic in SwiftUI/NSLocalizedString calls in App sources ─────
for swift_file in sorted(SOURCES.rglob("*.swift")):
    lines = swift_file.read_text(encoding="utf-8").splitlines()
    for lineno, line in enumerate(lines, 1):
        stripped = line.lstrip()
        if stripped.startswith("//") or stripped.startswith("/*") or stripped.startswith("*"):
            continue
        for m in SWIFTUI_CALL_RE.finditer(line):
            literal = m.group(1) or m.group(2) or m.group(3) or m.group(4) or ""
            if CYRILLIC.search(literal):
                rel = swift_file.relative_to(REPO_ROOT)
                errors.append(
                    f"{rel}:{lineno}: Cyrillic in SwiftUI/localized literal: "
                    f'"{literal[:70]}"'
                )

# ── Check 1b: ANY Cyrillic string literal in GameVoiceCore (all skip reasons, ──
#             error strings, display names that reach the UI via DebugInfo) ───
CORE_ALLOWLIST = {
    # Test files may contain Russian subtitle content as test data
    "StabilizerTests.swift", "SpeakerParserTests.swift", "VoiceMappingTests.swift",
    "PipelineIntegrationTests.swift",
    # SubtitleLanguage.displayName shows each language in its own name ("Русский" for Russian)
    # — standard i18n practice, not a bug.
    "SubtitleLanguage.swift",
    # Character alias names ("Лусия", "Джейсон") are game data matched against OCR output
    # from Russian-language game subtitles; they are not UI labels.
    "VoiceMapping.swift",
    # SpeakerParser normalises ё→е as a character-level transform; "ё" and "е" are
    # single-character processing constants, not user-visible strings.
    "SpeakerParser.swift",
}
for swift_file in sorted(CORE_SOURCES.rglob("*.swift")):
    if swift_file.name in CORE_ALLOWLIST:
        continue
    lines = swift_file.read_text(encoding="utf-8").splitlines()
    for lineno, line in enumerate(lines, 1):
        stripped = line.lstrip()
        if stripped.startswith("//") or stripped.startswith("/*") or stripped.startswith("*"):
            continue
        for m in ANY_STRING_RE.finditer(line):
            literal = m.group(1)
            if CYRILLIC.search(literal):
                rel = swift_file.relative_to(REPO_ROOT)
                errors.append(
                    f"{rel}:{lineno}: Cyrillic string in GameVoiceCore (will appear in UI): "
                    f'"{literal[:70]}"'
                )

# ── Check 2: Localizable.xcstrings completeness ──────────────────────────────
strings: dict = {}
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

# ── Check 2b: Every L10n.t / String(localized:) / NSLocalizedString key used ─
# in Sources must exist in Localizable.xcstrings (catches raw keys like
# "Debug overlay description" shown on device when the catalog entry is missing).
LOCALIZED_KEY_RE = re.compile(
    r'(?:L10n\s*\.\s*t\s*\(\s*|String\s*\(\s*localized\s*:\s*|NSLocalizedString\s*\(\s*)'
    r'"([^"\\]*(?:\\.[^"\\]*)*)"'
)
# Also LocalizedStringKey literals passed to SettingInfo / info sheets.
INFO_KEY_RE = re.compile(
    r'(?:infoTitleKey|infoBodyKey|titleKey|bodyKey|labelKey)\s*:\s*"([^"\\]*(?:\\.[^"\\]*)*)"'
)
def decode_swift_string(s: str) -> str:
    """Decode Swift \\u{XXXX} escapes so catalog lookup matches runtime keys."""
    return re.sub(
        r"\\u\{([0-9a-fA-F]+)\}",
        lambda m: chr(int(m.group(1), 16)),
        s,
    )

if strings:
    referenced: set[str] = set()
    for swift_file in sorted(SOURCES.rglob("*.swift")):
        text = swift_file.read_text(encoding="utf-8")
        for m in LOCALIZED_KEY_RE.finditer(text):
            referenced.add(decode_swift_string(m.group(1)))
        for m in INFO_KEY_RE.finditer(text):
            referenced.add(decode_swift_string(m.group(1)))
    # Format-string keys with %@ / %d are still catalog keys — keep them.
    missing_refs = sorted(k for k in referenced if k not in strings)
    for k in missing_refs:
        errors.append(
            f"Unresolved localization key (not in Localizable.xcstrings): '{k}'"
        )
    print(f"OK: {len(referenced)} localized key reference(s) checked; "
          f"{len(missing_refs)} missing")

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

# ── Check 5: Exported .lproj/Localizable.strings stay in sync with xcstrings ──
# Device builds resolve via classic .strings (see export_localizations.py).
LPROJ_ROOT = REPO_ROOT / "ios/GameVoiceApp/Resources"
if strings:
    for lang in sorted(REQUIRED_LANGS):
        path = LPROJ_ROOT / f"{lang}.lproj" / "Localizable.strings"
        if not path.exists():
            errors.append(
                f"MISSING exported {path.relative_to(REPO_ROOT)} — "
                f"run ios/scripts/export_localizations.py"
            )
            continue
        text = path.read_text(encoding="utf-8")
        missing_in_lproj = []
        for key in strings:
            # Keys appear as "key" = "value";
            needle = f'"{key}" ='
            if needle not in text:
                missing_in_lproj.append(key)
        if missing_in_lproj:
            errors.append(
                f"{path.relative_to(REPO_ROOT)}: missing {len(missing_in_lproj)} key(s) "
                f"(e.g. {missing_in_lproj[:3]}) — re-run export_localizations.py"
            )
        else:
            print(f"OK: {path.relative_to(REPO_ROOT)} has all {len(strings)} catalog keys")

# ── Report ────────────────────────────────────────────────────────────────────
if errors:
    print(f"\nLOCALIZATION ERRORS ({len(errors)} found):")
    for e in errors:
        print(f"  {e}")
    sys.exit(1)
else:
    print("Localization check passed.")
    sys.exit(0)
