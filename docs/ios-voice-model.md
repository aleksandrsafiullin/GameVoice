# iOS Voice Model

One coherent model for **provider → voice → character**.

## Domain

`VoiceAssignment` = `(providerID, voiceID, displayName, gender, qualityRank, languageCode)`.

`CatalogVoice` is a selectable row from a provider catalog. `VoiceCatalog` is the protocol:

| Provider | Source of truth |
|----------|-----------------|
| Apple | `AVSpeechSynthesisVoice` via `AppleVoiceCatalog` |
| Google | `GET …/v1/voices?languageCode=&key=` (`GoogleVoiceCatalog`), cached ~1h; offline fallback = `LanguageVoiceTable` |
| Azure | `GET …/cognitiveservices/v1/voices/list` (`AzureVoiceCatalog`) when key+region set; offline fallback = `LanguageVoiceTable` |

Tier ranks (higher = better): Chirp3-HD / Apple Premium = 4; Neural2 / Studio / Enhanced / Azure Neural = 3; WaveNet = 2; Standard / Default = 1.

Hardcoded enum names in Google/Azure providers are **legacy bridges only** — catalogs and live list endpoints are the source of truth for pickers.

## Global vs character

- **Settings → Provider** selects the active TTS engine. Character assignments are stored **per provider** (`VoiceMapping.providers[providerID]`); switching providers restores that provider’s narrator/table and never shows another provider’s voice IDs in the HUD or Character Voices.
- On switch, characters present on other providers but missing on the new active slice are auto-assigned (best-tier voice for subtitle language + gender hint from the other slice / GTA defaults).
- **Character Voices** opens a full-screen `VoicePickerView` locked to the **global Settings provider** (no Apple/Google/Azure switch in the picker). All/Male/Female segmented filter, quality-sorted rows (name + quality badge + gender icon), single **Preview** per row, checkmark on selection. Apple fallback on cloud failure is runtime-only, not a picker option.
- Settings has **no Voice picker** — voices are per-character. Unknown/default cloud voice is auto-derived (best tier for subtitle language).

## Language change

Changing Subtitle Language:

1. Re-fetches catalogs for the new language.
2. `VoiceLanguageReassigner` replaces assignments whose voice locale no longer matches.
3. Replacement = best same-gender voice from the **same provider** (deterministic via `VoiceCatalogSort.best`).
4. A visible note shows how many voices were updated.

## Unknown characters

Discovered speakers (e.g. Mandy / Hank / Bert) are stored in `VoiceMapping.Snapshot.unknownSpeakers` and persist across launches until assigned or deleted. OCR fragments that fail `isPlausibleSpeakerName` (min length, letters-only, fragment denylist) are never recorded.

## GTA VI preset / auto-assign

Uses the **active** provider’s catalog for the current subtitle language: best female → Lucia, best male → Jason, next distinct → Narrator.

## Runtime fallback

If a cloud provider fails (missing key, network, 4xx), synthesis falls back to **Apple** for that utterance. The error is recorded in Recent Events / status and the debug overlay voice id; audio never goes silently mute.

## Routing

`SpeechItem.voiceAssignment` selects a per-`(providerID, voiceID)` TTS provider from the pool built by `rebuildVoiceProviders()`. Per-character provider is honored; global Settings provider is only the default when no assignment exists.
