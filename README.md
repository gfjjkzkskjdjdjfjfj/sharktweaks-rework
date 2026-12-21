# SharkTweaksRework

SharkTweaks переписан с нуля: выбор sandbox-escape уязвимости через picker, кнопка **Try** и alert с результатом.

## Уязвимости

- **hotd0g** — [lostfnm/hotd0g](https://github.com/lostfnm/hotd0g), iOS 15.0–27.3 RC. Взяты `Hotd0gShim.h/.m` из апстрима.
- **worse_query** — [livecontainer-worsequery](https://github.com/gfjjkzkskjdjdjfjfj/livecontainer-worsequery) (форк-адаптация оригинального `worse_query` от Taj C / forcequit), iOS 26.0–26.7.2 и 27.0–27.3 beta 1. Используется именно адаптация под LiveContainer/SideStore: app group берётся из entitlements и очищается от полного пути.

## Возможности

- **Sandbox Escape**: picker `worse_query` / `hotd0g`, кнопка **Try** и alert с результатом.
- **hotd0g Carrier**: автопоиск FileProvider-папки и ручной выбор папки в «На iPhone» (нужно на iOS 18/27).
- **Анимированные обои** (PosterBoard `.tendies`, движок из Samae, GPLv3): импорт `.tendies` из Файлов или каталога Nugget-Wallpapers, применение через hotd0g, список установленных и удаление только установленных через SharkTweaks.
- **Passcode Changer** (портирован из Samae, GPLv3): предпросмотр клавиатуры 3×4 в стиле Swiss Knife, импорт `.zip`/`.passthm`, выбор PNG/картинки из Фото для каждой цифры 0–9, генератор цифр 0–9 из `.ttf/.otf` в прозрачные PNG 150×150, экспорт в `.passthm`, масштаб, применение к `TelephonyUI-*` через hotd0g, бэкап оригиналов и восстановление.
- **Liquid Glass** (портирован из Samae, GPLv3): предпросмотр, нативные переключатели Liquid Glass в `.GlobalPreferences` (отключение стекла, Solarium Fallback, блики, тени, док, экран блокировки и т.д.), бэкап оригинальных ключей и восстановление, а также включение Liquid Glass-редизайна в X (Twitter) через его локальные `TFSFeatureSwitches`.
- **OTA обновления** (портирован из Samae, GPLv3): блокировка/разблокировка OTA через `SUQueryCustomerBuilds` в `com.apple.softwareupdateservicesd` и `com.apple.MobileSoftwareUpdate` плюс (на iOS 26–27.3 b1) внутренние флаги MobileGestalt, статус обоих слоёв.
- **Системные настройки** (портированы из Samae, GPLv3): каталог скрытых переключателей SpringBoard/GlobalPreferences и других системных доменов с группами, текстовыми полями, слайдерами, трёхсостоятельными ключами, бэкапом и восстановлением оригиналов.
- **Статус-бар** (портирован из Samae, GPLv3): имя оператора и второй SIM, тип сети, текст часов, процент батареи, полоски сотовой сети и Wi-Fi, скрытие иконок VPN/геолокации/поворота/будильника/беззвучного режима/фокусирования/Bluetooth, пресеты, применение через `StatusBarOverrides.archive` на iOS 27+ (classic struct на старых iOS), восстановление и полный сброс.
- **Твики** (GestaltX / Samae / Erosion, GPLv3): одна кнопка «Применить» на все твики; Custom Device Name, Spoof iOS версии (`ProductVersion` / `BuildVersion` / `humanVersion` в MobileGestalt, отображается в «Настройки → Основное → Об устройстве» после полной перезагрузки) и нижняя подпись экрана блокировки (`LockScreenFootnote` в `SharedDeviceConfiguration.plist`) в виде переключателей с текстовым полем; все 34 MobileGestalt-пресета из GestaltX (Dynamic Island, AOD, AOD Vibrancy/High-Luminance/Flipbook, Parallax, HDR Photo, PWM, DisplayPort, Liquid Glass Low-Power, Boot Chime, Charge Limit, Tap to Wake, Camera Control, Action Button, Collision SOS, Audio Mix, Spatial FaceTime Audio, Apple Pencil, Stage Manager, iPad Apps, Apple Intelligence, Siri AI Mode, On-Device Siri, Audio Intelligence, Personal Translator, Photos Clean Up, Handwriting Synthesis, Always-Listening Hey Siri, Internal Features/Build/Settings, SRD). Доступ к SystemGroup-контейнерам через MCM class-7 токен, общий бэкап и восстановление оригиналов.

## Использование

1. Собрать IPA через GitHub Actions (workflow «Build Signed iOS IPA», артефакт `SharkTweaksRework-IPA`) или локально через XcodeGen/Xcode.
2. Установить через LiveContainer или SideStore.
3. Открыть приложение, выбрать уязвимость в picker и нажать **Try**.
4. Alert покажет «Удалось» или «Не удалось» с деталями (handle/route/token/код ошибки).

## Структура

- `Sources/ContentView.swift` — UI (picker, Try, alert).
- `Sources/ExploitRunner.swift` — запуск выбранной уязвимости.
- `Sources/worse_query.h/.m` — worse_query из livecontainer-worsequery.
- `Sources/Hotd0gShim.h/.m` — hotd0g shim из lostfnm/hotd0g (GPLv3, см. `LICENSE`) + доработки подключения/ carrier.
- `Sources/NeoSpringView.swift` — respring через WebKit (NeoSpring, GPLv3, адаптировано из Samae).
- `Sources/KeypadThemeStore.swift`, `Sources/ThemeImages.swift`, `Sources/PasscodeAccess.swift` — логика Passcode Changer (из Samae, GPLv3).
- `Sources/LiquidGlassPrefs.swift`, `Sources/TwitterGlass.swift`, `Sources/LiquidGlassView.swift` — логика и UI Liquid Glass (из Samae, GPLv3).
- `Sources/MCMAccess.swift`, `Sources/DeviceTweaksStore.swift`, `Sources/DeviceTweaksView.swift` — MCM class-7 доступ к SystemGroup и твики Custom Device Name / Footnote (из Samae/Erosion, GPLv3).
- `Sources/StatusBar.h/.m`, `Sources/BinaryPlist.swift`, `Sources/StatusBarArchive.swift`, `Sources/StatusBarStore.swift`, `Sources/StatusBarView.swift` — статус-бар (из Samae, GPLv3).
- `Sources/SystemPrefs.swift`, `Sources/SpringBoard.swift`, `Sources/SpringBoardProfiles.swift`, `Sources/SoftwareUpdateCatalog.swift`, `Sources/SpringBoardView.swift` — системные настройки (из Samae, GPLv3).
- `Sources/OTAStore.swift`, `Sources/OTAView.swift` — блокировка OTA-обновлений (из Samae, GPLv3).
- `Sources/SharkTweaksRework.entitlements` — app group `group.io.kitik.worsequery`.

## Credits

- **lostfnm (Simon Münch)** — hotd0g.
- **Taj C (forcequit)** — оригинальный worse_query.
- **lunginspector & skadz** — erosion / getappgroup reference.
- Адаптация worse_query под LiveContainer/SideStore — из репозитория `livecontainer-worsequery`.

Лицензия: GPLv3 (`LICENSE`).
