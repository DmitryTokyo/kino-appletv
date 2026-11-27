# KinotV

Личная апка для Apple TV: кино с Rezka и Kinogo, без App Store и без сервера.

## Что нужно поставить

1. **Xcode** из App Store (сейчас НЕ установлен на этой машине) — займёт полчаса на загрузку.
2. **xcodegen**: `brew install xcodegen`

## Сборка

```bash
xcodegen generate          # создаёт KinotV.xcodeproj из project.yml
open KinotV.xcodeproj
```

В Xcode: Signing & Capabilities → выбрать свой Apple ID (team). Приставку сопрячь один раз:
на Apple TV — Настройки → Пульты и устройства → добавить устройство разработки (пароль вводится на Mac),
Developer Mode включится там же. Дальше `Cmd+R` — апка на ТВ.

## Ритуал пересборки

Бесплатный Apple ID: подписка живёт **7 дней**. Апка не откроется — просто пересобери в Xcode (`Cmd+R`),
подпись обновится. Платный разработчик ($99/год) — раз в год.

## Проверочные скрипты

`tools/kinogo/` — проверка экстракции на Mac (см. `docs/kinogo.md`). Python-окружение
поднимается само: direnv читает `.envrc`, uv создаёт `.venv` из Python 3.14 (pyenv) и
ставит ruff. Первый заход в каталог — `direnv allow .`.

```bash
python3 tools/kinogo/verify.py 'матрица'   # два resolve + ffprobe
ruff check tools/                          # линт (конфиг в pyproject.toml)
```

## План

1. Kinogo: поиск → iframe → m3u8 → воспроизведение. Экстракция доведена и проверена
   на Mac (`docs/kinogo.md`), осталась сборка на приставке.
2. Rezka: порт декодера из https://github.com/voidboost/hdrezka-swiftui .
3. Потом: постеры, история, озвучки/качества Rezka.

Решения и риски — в `AGENTS.md`.
