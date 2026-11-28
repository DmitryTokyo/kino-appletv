# KinotV

> **Это эксперимент, а не продукт.** Не для продажи, не для повседневного
> использования и ни для чего, кроме «а как это вообще работает на Apple TV».
> Неофициальный сайдлоад-проект, не связанный с Apple, Kinogo, Rezka и
> правообладателями. Всё делается на свой страх и риск: ответственности за
> содержимое, поломки и блокировки никто не несёт. Код под MIT, «как есть», без
> гарантий — `LICENSE`.

Личный tvOS-эксперимент: смотрю кино с Kinogo и Rezka на Apple TV. Сайдлоад через
Xcode, мимо App Store, без сервера — вся экстракция потока живёт внутри апки.

## Для агента: развернуть и обновить

Две команды. Всё, что можно сделать машиной, они делают сами и идемпотентны.

```bash
tools/setup.sh    # Xcode-компоненты, Homebrew+xcodegen, платформа tvOS, генерация проекта
tools/deploy.sh   # подпись, сборка, установка и запуск на сопряжённой Apple TV
```

- `setup.sh` вызывать после клонирования и после каждой правки `project.yml`.
- `deploy.sh` — основной способ поставить сборку: сам находит приставку, собирает
  с `-allowProvisioningUpdates`, ставит и запускает. Сборка идёт в `.tmp/build`.
- Проверить экстрактор без приставки: `python3 tools/kinogo/verify.py 'матрица'`
  (см. `docs/kinogo.md`).
- Если `deploy.sh` не находит приставку — это ручной шаг человека, см. ниже.

## Что делает только человек (один раз)

1. **Установить Xcode** из App Store (или с developer.apple.com). Единственное,
   что нельзя поставить скриптом.
2. **Войти в Apple ID**: Xcode → Settings (⌘,) → Accounts → «+». Бесплатного
   аккаунта хватает: подпись живёт 7 дней, одновременно можно держать 3 своих
   приложения.
3. **Сопрячь Apple TV**: на приставке Settings → Remotes and Devices → Remote App
   and Devices (оставить экран открытым), на Mac — Xcode → Window → Devices and
   Simulators → Pair → ввести код с телевизора.

Team ID уже прописан в `project.yml` (`DEVELOPMENT_TEAM`), bundle id —
`com.dmitrytokyo.kinotv`. Пошаговый разбор с затыками — `docs/apple-tv.md`.

## Требования

- macOS с Xcode (проверено на Xcode 26.3, tvOS SDK 26.2).
- [Homebrew](https://brew.sh).
- Apple TV с tvOS 17+ в той же сети, что и Mac.
- Больше ничего: `xcodegen` и платформу tvOS ставит `setup.sh`.

## Разработка

- Проект генерируется из `project.yml`, `.xcodeproj` в git не лежит. Новый файл в
  `KinotV/` подхватывается автоматически, править `project.yml` не нужно.
- Симулятор: `xcodegen generate`, открыть `KinotV.xcodeproj`, ⌘R. Или из
  терминала: `xcodebuild -scheme KinotV -destination 'platform=tvOS Simulator,name=Apple TV 4K (3rd generation)' build`.
- Перезапуск на приставке после правок: `tools/deploy.sh`.
- Подпись истекла (прошло 7 дней, апка не открывается): снова `tools/deploy.sh`.
- Тесты разбора и обфускации (офлайн, секунды):
  `xcodebuild test -project KinotV.xcodeproj -scheme KinotVTests -destination 'platform=macOS'`.
  Покрыто то, что ломается молча: выдача, карточка фильма, плейлист, декод блоба.
- Своя иконка: положить картинку в `tools/icon/personal.jpg` и запустить
  `tools/icon/make.sh`. Файл в `.gitignore`, PNG ассетов тоже генерируются:
  у того, кто клонирует проект, останется дефолтная иконка.

## Что уже работает

- **Kinogo** — поиск → страница фильма → плеер cinemar.cc → играбельный HLS.
  Проверено на живом сайте (`ffprobe` дважды подряд) и на Apple TV.
- **Иконка** — нейтральный кинокадр на ночном градиенте, два слоя с параллаксом
  и Top Shelf. Своя картинка: `tools/icon/personal.jpg` + `tools/icon/make.sh`.
- **Постеры в выдаче** — из того же блока поиска, что и заголовок: 200×300,
  без лишних запросов к странице фильма.
- **Плеер** — системный `AVPlayerViewController`: перемотка, инфопанель, дорожки.
- **Прямая ссылка** — `.m3u8`/`.mp4` руками, чтобы отдельно проверить плеер.

## Что дальше

- **Rezka** — порт декодера из https://github.com/voidboost/hdrezka-swiftui ;
  пока заглушка, Rezka ничего не находит.
- Выбор озвучки, качества и серии (сейчас берётся первая из плейлиста).
- История просмотра.

## Устройство

```
KinotV/Sources/
  VideoSource.swift      протокол источника, Movie, ResolvedStream
  HTTP.swift             URLSession с браузерными заголовками
  KinogoSource.swift     источник Kinogo поверх экстрактора
  KinogoExtractor.swift  вся работа с сайтом и обфускацией плеера
  RezkaSource.swift      заглушка под Rezka
  DirectSource.swift     прямая ссылка
KinotV/Views/            HomeView (поиск) и PlayerView (AVPlayerViewController)
KinotV/Assets.xcassets/  иконка 400x240 и 1280x768 (два слоя) и Top Shelf
tools/setup.sh           подготовка машины и проекта
tools/deploy.sh          сборка, подпись, установка на Apple TV
tools/icon/              make.sh: иконка; personal.* — своя картинка (не в git)
tools/kinogo/            проверка рецепта без приставки
docs/kinogo.md           цепочка запросов, обфускация, точки поломки
docs/apple-tv.md         ручные шаги: Apple ID, сопряжение, подпись
```

Решения и риски — в `AGENTS.md`.

## Лицензия

MIT, текст — `LICENSE`. Программа предоставляется «как есть», без гарантий любого
рода; авторы не отвечают ни за что. Проект экспериментальный и неофициальный: не
связан с Apple, Kinogo, Rezka, cinemar и правообладателями, не предназначен для
продажи или распространения. Потоки отдают сами сайты — апка их не хранит и не
раздаёт.
