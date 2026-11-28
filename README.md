# KinotV

Личное tvOS-приложение: смотрю кино с Kinogo и Rezka на Apple TV. Сайдлоад через
Xcode, мимо App Store, без сервера — вся экстракция потока живёт внутри апки.

Проект личный и делается для себя, поэтому без тестов на 100% покрытия и прочих
ритуалов: главное — чтобы на приставке играло.

## Что уже работает

- **Kinogo** — поиск → страница фильма → плеер cinemar.cc → играбельный HLS.
  Проверено на живом сайте: `ffprobe` дважды подряд и воспроизведение в симуляторе
  Apple TV. Как устроено и что менять при поломке — `docs/kinogo.md`.
- **Плеер** — системный `AVPlayerViewController`: перемотка, инфопанель, выбор дорожек.
- **Прямая ссылка** — можно вставить `.m3u8`/`.mp4` руками и проверить плеер отдельно.

## Что дальше

- **Rezka** — порт декодера из https://github.com/voidboost/hdrezka-swiftui ;
  пока заглушка, поэтому Rezka в интерфейсе ничего не находит.
- Выбор озвучки, качества и серии (сейчас берётся первая из плейлиста).
- Постеры, история просмотра.

## Сборка

Нужны Xcode и [xcodegen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).
Проект генерируется из `project.yml`, `.xcodeproj` в репозиторий не кладётся.

```bash
xcodegen generate
open KinotV.xcodeproj
```

В Xcode: Signing & Capabilities → свой Apple ID. Приставку сопрячь один раз:
на Apple TV — Настройки → Пульты и устройства → добавить устройство разработки
(пароль вводится на Mac), Developer Mode включится там же. Дальше `Cmd+R`.

Подробный разбор сопряжения и типовых ошибок — `docs/apple-tv.md`.

Бесплатный Apple ID: подпись живёт 7 дней, потом просто пересобрать (`Cmd+R`).

## Проверка экстрактора без приставки

```bash
python3 tools/kinogo/verify.py 'матрица'   # два resolve + ffprobe
```

Скрипт собирает `swift`-пробу из настоящих файлов апки и подтверждает поток
через `ffprobe`: `format_name=hls`, длительность, видео и аудио. Подробности —
`docs/kinogo.md`. Python-окружение поднимает direnv + uv (`.envrc`, `pyproject.toml`).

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
tools/kinogo/            проверка рецепта на Mac
docs/kinogo.md           цепочка запросов, формат обфускации, точки поломки
```

Решения и риски — в `AGENTS.md`.
