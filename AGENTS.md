# KinotV

Личное tvOS-приложение: смотрю кино с Rezka и Kinogo на Apple TV. Сайдлоад через Xcode, мимо App Store, без сервера — экстракция прямо в апке.

## Статус

Эксперимент, а не продукт: не для продажи и не для повседневного использования.
Цель — посмотреть, как устроена Apple TV. Проект неофициальный, не связан с
Apple, Kinogo, Rezka и правообладателями. Всё делается на свой страх и риск,
ответственности никто не несёт (MIT, «как есть», см. `LICENSE`). Это
предупреждение не убирать и не выдавать проект за официальный клиент.

## Настройки репозитория

- Ветка на задачу → push → PR → зелёная сборка → merge в `main`. Прямо в `main` не коммитим.
- Разработка — только в рабочих деревьях. Главный чекаут (`kinotv-project/kinotv`) держим на
  `main` и не коммитим в нём: хук `.githooks/pre-commit` отклонит такой коммит, `core.hooksPath`
  включает `tools/setup.sh`.
- Соседи главного чекаута — папки задач: `kinotv-project/<задача>`. Их создаёт
  `OpenChamber → New worktree` (`worktree.directory` в `.opencode/opencode.json`), руками
  `git worktree add ../…` не делаем.
- Remote: https://github.com/DmitryTokyo/kino-appletv (публичный), итог уходит в `main` через PR.
- Общаемся и пишем задачи на русском.
- Общие правила: `~/dev/agent/workflow/README.md`. Правила репозитория важнее общих.

## Машина и сборка

Ручные шаги человека — только Xcode из App Store, вход в Apple ID и сопряжение
приставки (`docs/apple-tv.md`). Всё остальное агент делает сам:

- `tools/setup.sh` — компоненты Xcode, Homebrew+xcodegen, платформа tvOS,
  `xcodegen generate`. Запускать после клонирования и правки `project.yml`.
- `tools/deploy.sh` — подпись, сборка в `.tmp/build`, установка и запуск на
  сопряжённой Apple TV. Основной способ проверить на приставке.
- `python3 tools/kinogo/verify.py 'матрица'` — проверка экстрактора без приставки.
- PR собирает GitHub Actions (`.github/workflows/build.yml`): tvOS Simulator, без подписи.

Team ID — `DEVELOPMENT_TEAM` в `project.yml`, bundle id — `com.dmitrytokyo.kinotv`.

## Принятые решения (не переобсуждать)

1. Без сервера: экстракторы живут в апке, цена — пересборка при поломке (см. риски).
2. Архитектура: протокол `VideoSource` → `KinogoSource`, `RezkaSource`, `DirectSource`. Плеер общий — `AVPlayerViewController`, HLS/mp4.
3. Домены источников вращаются — базовые URL источника вынесены в изменяемые свойства, не константы.
4. Токены ссылок короткоживущие — resolve перед каждым запуском, кеш ссылок не делаем.

## Источники

- **Kinogo** (kinogo.biz, kinogo.ec и клоны): страница → iframe плеера cinemar.cc → обфусцированный плейлист → API → `.m3u8`. Рецепт снят с живого сайта 27.11.2026 и закреплён в `KinogoExtractor`, цепочка и точки поломки — `docs/kinogo.md`.
- **Rezka** (rezka.ag и клоны): страница → расшифровка обфусцированных данных плеера → mp4/HLS c voidboost, выбор качества и озвучки. Декодер не портирован.

## Риски

1. Cloudflare на Rezka смотрит TLS-отпечаток — URLSession может ловить челлендж. Сначала браузерные заголовки, потом cookie, в крайнем случае локальный прокси на Mac.
2. Обфускация Rezka иногда меняется → правка декодера + пересборка.
3. Бесплатный Apple ID: подпись живёт 7 дней. Просрочилась — `tools/deploy.sh`.
4. Плеер cinemar.cc меняет обфускацию плейлиста и токен embed без предупреждения → правка `KinogoExtractor` и пересборка; что именно смотреть — `docs/kinogo.md`.

## Ссылки

- Swift-клиент Rezka (переносится на tvOS почти напрямую): https://github.com/voidboost/hdrezka-swiftui
- Python API Rezka (образец алгоритма): https://github.com/SuperZombi/HdRezkaApi
- Экстрактор hdvb на TS (механика iframe→m3u8): https://github.com/uafilms/core
