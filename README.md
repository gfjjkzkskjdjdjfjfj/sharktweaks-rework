# SharkTweaksRework

SharkTweaks переписан с нуля: выбор sandbox-escape уязвимости через picker, кнопка **Try** и alert с результатом.

## Уязвимости

- **hotd0g** — [lostfnm/hotd0g](https://github.com/lostfnm/hotd0g), iOS 15.0–27.3 RC. Взяты `Hotd0gShim.h/.m` из апстрима.
- **worse_query** — [livecontainer-worsequery](https://github.com/gfjjkzkskjdjdjfjfj/livecontainer-worsequery) (форк-адаптация оригинального `worse_query` от Taj C / forcequit), iOS 26.0–26.7.2 и 27.0–27.3 beta 1. Используется именно адаптация под LiveContainer/SideStore: app group берётся из entitlements и очищается от полного пути.

## Возможности

- **Sandbox Escape**: picker `worse_query` / `hotd0g`, кнопка **Try** и alert с результатом.
- **hotd0g Carrier**: автопоиск FileProvider-папки и ручной выбор папки в «На iPhone» (нужно на iOS 18/27).
- **Passcode Changer** (портирован из Samae, GPLv3): импорт темы `.zip`/`.passthm` с картинками цифр 0–9 или выбор картинок из Фото, масштаб, применение к `TelephonyUI-*` через hotd0g, бэкап оригиналов и восстановление.
- **Animation Speed**: множитель `UIAnimationDragCoefficient` (0.25x–3.0x; >1 медленнее) в `com.apple.UIKit.plist` с бэкапом, сбросом и кнопкой **Respring** (NeoSpring). На iOS 27.2 прямая запись в `Library/Preferences` закрыта Apple, поэтому приложение автоматически готовит профиль `SharkTweaksAnimation.mobileconfig` (managed preferences payload) для установки через Файлы → Настройки.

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
- `Sources/AnimationTool.h/.m` — запись `UIAnimationDragCoefficient` в `com.apple.UIKit.plist` (Managed Preferences и user Preferences) через hotd0g / worse_query.
- `Sources/NeoSpringView.swift` — respring через WebKit (NeoSpring, GPLv3, адаптировано из Samae).
- `Sources/SharkTweaksRework.entitlements` — app group `group.io.kitik.worsequery`.

## Credits

- **lostfnm (Simon Münch)** — hotd0g.
- **Taj C (forcequit)** — оригинальный worse_query.
- **lunginspector & skadz** — erosion / getappgroup reference.
- Адаптация worse_query под LiveContainer/SideStore — из репозитория `livecontainer-worsequery`.

Лицензия: GPLv3 (`LICENSE`).
