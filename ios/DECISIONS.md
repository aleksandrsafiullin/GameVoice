# GameVoice iOS — Технические решения и ограничения

## Решения

### D1: XcodeGen вместо закоммиченного .xcodeproj

**Выбрано:** XcodeGen (`project.yml`)

**Причина:** `.xcodeproj` содержит бинарные и шумные diff-файлы, сложен в слиянии. XcodeGen позволяет держать в git только декларативный YAML. CI запускает `xcodegen generate` перед сборкой.

**Недостаток:** Требует установки XcodeGen на машине разработчика (`brew install xcodegen`).

---

### D2: Чистый Swift Package для логики (GameVoiceCore)

**Причина:** Стабилизатор, очередь, кэш и провайдеры TTS не зависят от Vision/AVFoundation. Это позволяет:
- Запускать юнит-тесты без iOS Simulator через `swift test`
- Тестировать логику провайдеров с фейковым HTTP-клиентом
- Лучшая тестируемость и переиспользуемость

**AppleTTSProvider** обёрнут в `#if canImport(AVFoundation)` и остаётся в пакете, но не компилируется на Linux.

---

### D3: AVAudioRoutePickerView / AVRoutePickerView для Bluetooth

**Причина:** Это стандартный iOS-способ выбора аудиовыхода (AirPlay/Bluetooth). Альтернатива — ручное перечисление портов через AVAudioSession, но это сложнее и менее надёжно.

**Ограничение:** Элемент управления показывает системный UI, кастомизация ограничена.

---

### D4: Политика очереди речи — natural vs fast

По умолчанию — `natural`: новая строка ждёт пока идёт воспроизведение, устаревшие удаляются. `fast` прерывает текущее воспроизведение и говорит новое сразу.

**Причина:** В игровых субтитрах обычно важна актуальность, но прерывание создаёт неприятный звуковой эффект. Пользователь выбирает в настройках.

---

### D5: Keychain для API-ключей

**Причина:** `UserDefaults` не зашифрован. Ключи — секреты, их нельзя хранить в незащищённом хранилище.

**Реализация:** `kSecAttrAccessibleWhenUnlocked` — ключи доступны только пока устройство разблокировано.

---

### D6: FNV-1a хэш для ключей кэша (не SHA256/MD5)

**Причина:** `CryptoKit` недоступен на Linux, а `CommonCrypto` требует импорта из objc-библиотеки. FNV-1a достаточно для локальных ключей кэша без криптографических требований к стойкости.

**Ограничение:** Теоретически коллизии возможны, но практически маловероятны для текстовых ключей.

---

### D7: Throttle OCR через Timer (не каждый кадр)

**Причина:** Vision OCR на CPU занимает ~50–200 мс. 60 FPS превью + OCR каждого кадра = перегрев, разряд батареи, пропуски. По умолчанию 4 FPS (настраивается 1–15).

---

### D8: AVSpeechSynthesizer.write() для захвата аудиоданных

**Причина:** `AVSpeechSynthesizer.speak()` играет сразу, без доступа к сырым байтам — нельзя закэшировать. `write()` отдаёт PCM-буферы через делегат, которые мы кодируем в WAV и кэшируем.

**Ограничение:** `write()` появилось в iOS 13+. Не все голоса поддерживают `write()` на старых версиях. На iOS 17+ работает корректно.

---

### D9: Демо-режим через DemoFrameSource

**Причина:** Simulator не имеет камеры. `DemoFrameSource` подаёт PNG из бандла в тот же OCR-пайплайн, позволяя тестировать в симуляторе и CI.

---

---

### D9: Speaker parsing before stabilizer (not inside it)

**Выбрано:** parse → strip label → feed only text to stabilizer.

**Причина:** Стабилизатор сравнивает тексты для дедупликации. Если передавать полную строку `"ЛУСИЯ: Привет"` и `"Лусия: Привет"` — это разные строки, но одинаковые по смыслу. Парсинг до стабилизатора позволяет передавать только `"Привет"` и дедупликация работает корректно даже при OCR-дрожании имени.

---

### D10: Per-voice provider instances (не конфигурация перед синтезом)

**Выбрано:** для каждой пары `(providerID, voiceID)` создаётся отдельный экземпляр провайдера в `voiceProviders`.

**Причина:** Провайдеры (особенно `AppleTTSProvider` с `AVSpeechSynthesizer`) не thread-safe при смене голоса. Создание отдельных экземпляров позволяет безопасно использовать их конкурентно без блокировок.

**Недостаток:** больше объектов в памяти. Для MVP это незначительно — голосов мало (2–5).

---

### D11: Apple TTS gender hint через имя голоса

**Выбрано:** `voiceID = "female_ru"` / `"male_ru"` → `applyGenderHint()` ищет лучший установленный голос нужного пола по ключевым словам в имени.

**Причина:** Apple не экспортирует пол голоса через публичное API (`AVSpeechSynthesisVoice` не имеет поля gender). Эвристика по имени (Milena, Katya, Yuri, Dmitry) работает для стандартных русских голосов iOS.

**Ограничение:** при установке нестандартных голосов эвристика может ошибиться.

---

### D12: Fuzzy match threshold = 0.80

При OCR-ошибке в 1–2 символа из 6–8 символьного имени — сходство ~0.75–0.87. Порог 0.80 отсекает однобуквенные совпадения (сходство < 0.5) и допускает замену одного символа.

---

---

### D13: AdMob behind AdProvider protocol (never blocks OCR/TTS)

Ad load failure calls `bannerView(_:didFailToReceiveAdWithError:)` which only logs.
No throw, no crash. `NoOpAdProvider` is used in tests and when the SDK isn't linked.
`#if canImport(GoogleMobileAds)` isolates the real implementation.

xcconfig (`Config/Ads.xcconfig`) carries Google's official test IDs (safe to commit).
Real IDs must be added in App Store Connect and swapped in `Ads.xcconfig` before release.

**App Open (D13b):** Gating is a pure `AppOpenAdPolicy` (launch ≥ 3, not ad-free, not
`isRunning`, not ScreenshotMode, ≥ 4 min since last show). `AppOpenAdController` awaits
ATT, preloads, and skips silently if the ad is not ready within ~3s — never a blocking
splash. DEBUG always uses Google's App Open test unit
`ca-app-pub-3940256099942544/5575463023`; Release reads `GAD_APP_OPEN_AD_UNIT_ID`.

---

### D14: StoreKit 2 — consumables, badge in UserDefaults

IAPs are consumable (one-time tip, not subscription). Badges are non-financial rewards
stored in `UserDefaults` (not Keychain — no secret value). Highest tier seen wins.
`AppStore.sync()` on the restore path re-delivers unfinished transactions.

---

### D15: String Catalog (.xcstrings) + exported .lproj

`.xcstrings` remains the editable source of truth (diff-friendly, linted in CI).
`ios/scripts/export_localizations.py` generates `Resources/<lang>.lproj/Localizable.strings`
for all 6 languages; the app target ships those `.lproj` folders.

**Why:** XcodeGen directory resource membership did not reliably compile String Catalogs
into the device product. Keys whose English value equals the key (`Done`, `Settings`)
looked fine; dotted keys (`setting.info.fps.title`, `tip.products.unavailable`) showed
as raw keys on device. Classic `.strings` always resolve via `Bundle.localizedString`.

`InfoPlist.xcstrings` still localizes permission strings.

---

### D16: Google voice names — corrections and verification

All Google TTS voice names verified from official documentation:
- Voice list: https://cloud.google.com/text-to-speech/docs/list-voices-and-types
- Chirp 3 HD: https://cloud.google.com/text-to-speech/docs/chirp3-hd

**Key correction from earlier draft:** The codebase initially used `ru-RU-Neural2-A/C/D` and
labelled them "CI-verified". Both claims were wrong:
1. `ru-RU` has **NO Neural2 voices** in Google's catalogue (only Standard, Wavenet, Chirp 3 HD).
2. CI never calls Google's API; "CI-verified" was not a real verification.
All `ru-RU-Neural2-*` voice IDs have been removed and replaced.

**Chirp 3 HD availability (confirmed from docs):** All 6 target languages are listed on the
Chirp 3 HD page. Chirp 3 HD is now the primary choice for all.

| Language | Google primary (Chirp 3 HD) | Fallback | Note |
|----------|------------------------------|----------|------|
| ru-RU | Chirp3-HD-Aoede (F), Chirp3-HD-Charon (M) | Wavenet-A/B | No Neural2 exists for ru-RU |
| en-US | Chirp3-HD-Aoede (F), Chirp3-HD-Charon (M) | — | |
| es-ES | Chirp3-HD-Zephyr (F), Chirp3-HD-Zubenelgenubi (M) | Neural2-A(F)/F(M) | Male = F not B |
| fr-FR | Chirp3-HD-Aoede (F), Chirp3-HD-Charon (M) | Neural2-F(F)/G(M) | Letters F/G not A/B |
| cmn-CN | Chirp3-HD-Aoede (F), Chirp3-HD-Charon (M) | Wavenet-A/B | No Neural2 for cmn-CN |
| ar-XA | Chirp3-HD-Aoede (F), Chirp3-HD-Charon (M) | Wavenet-A/B | No Neural2 for ar-XA |

Azure sources: https://learn.microsoft.com/en-us/azure/ai-services/speech-service/language-support#text-to-speech

---

### D17: Splitting ios/ into a standalone repo

When ready to open-source or publish independently:
1. `git subtree split --prefix=ios -b ios-standalone` creates a branch with only `ios/` history
2. `git push new-repo-remote ios-standalone:main` publishes it
3. The parent repo can then use a git submodule or SPM `.package(url:)` to reference it
4. `Ads.xcconfig` real IDs must never be committed — the template with test IDs is safe
5. Remove any reference to the Windows app from the new repo's CI

No action taken now; the structure is already isolated in `ios/`.

---

## Известные ограничения

### L1: OCR точность зависит от качества изображения
Vision OCR с `recognitionLevel = .accurate` и `ru-RU` показывает хороший результат на чистых белых субтитрах на тёмном фоне. Мелкий шрифт, компрессионные артефакты, цветные субтитры могут снизить точность. Не верифицировано на реальном GTA VI — требует ручного тестирования Алексом.

### L2: AppleTTSProvider — качество голоса ru-RU
На устройстве по умолчанию устанавливается только compact-голос. Enhanced/Premium качество доступно отдельной загрузкой в настройках iOS: Настройки → Accessibility → Spoken Content → Voices → Russian.

### L3: Задержка Bluetooth A2DP
Bluetooth A2DP добавляет 100–300 мс задержки по сравнению с проводным выходом. Это зависит от кодека (AAC на AirPods меньше, SBC на других колонках больше). Не верифицировано на реальном устройстве.

### L4: ru-RU Vision OCR на macOS CI-раннерах
`VNRecognizeTextRequest.supportedRecognitionLanguages` может не включать `ru-RU` на некоторых macOS-раннерах GitHub Actions, если языковая модель не предустановлена. Тесты OCR при этом пропускаются (`XCTSkip`) с явным сообщением.

### L5: AVSpeechSynthesizer.write() concurrency
Текущая реализация `AppleTTSProvider` использует `CheckedContinuation` через делегат. Если речь прерывается внешним вызовом, `continuation` может остаться нереализованным — утечка. В MVP это не критично, но требует рефакторинга для продакшна.

### L6: Демо-режим не переключает камеру
При включении демо-режима в настройках приложение нужно перезапустить, так как `CameraService` инициализируется при старте `AppViewModel`. Это архитектурное ограничение MVP.

### L7: AVAudioPlayer polling
`AudioSessionManager` использует polling-цикл для ожидания окончания воспроизведения (`while player.isPlaying`). В продакшне лучше использовать `AVAudioPlayerDelegate.audioPlayerDidFinishPlaying`. В MVP оставлено для простоты.

### L9: Apple TTS gender hint — эвристика по имени голоса

`AVSpeechSynthesisVoice` не экспортирует пол. Эвристика работает для стандартных русских голосов (Milena, Katya = женский, Yuri, Dmitry = мужской). Нестандартные установленные голоса могут получить неправильный пол.

### L10: Парсер персонажей не понимает контекст

Строка `"Список: хлеб, молоко"` будет разобрана как `speaker="Список"`, `text="хлеб, молоко"`, если слово перед двоеточием — одно короткое слово. Это неизбежный компромисс без семантического анализа. На практике в игровых субтитрах такие строки маловероятны.

### L11: voiceProviders не пересоздаются при изменении API-ключа без saveSettings

При ручном вводе ключа через `saveAPIKey()` вызывается `applyAPIKeys()`, но не `rebuildVoiceProviders()`. Ключ применится к базовому провайдеру, но клоны в `voiceProviders` могут не обновиться до следующего `saveSettings()`. Workaround: закрыть и открыть настройки ещё раз.

### L8: Нет обработки фонового режима
Приложение остановит захват при уходе в фон (iOS ограничивает доступ к камере). Добавить Background Audio категорию не достаточно — нужен ReplayKit или другой подход для фоновой работы. Это вне scope MVP.
