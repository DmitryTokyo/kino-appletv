# Как поставить на Apple TV

> Эксперимент, не для продажи: ставишь на свою приставку на свой страх и риск,
> подробности — в предупреждении в `README.md`.

Короткий путь: аккаунт Apple ID в Xcode → сопрячь приставку → выбрать Team →
`Cmd+R`. Ниже — по шагам и что делать, если не находится.

## 1. Apple ID в Xcode

Xcode → Settings (⌘,) → **Accounts** → «+» → Apple ID → войти. Бесплатного
аккаунта хватает: приложения ставятся, но подпись живёт 7 дней, а всего можно
держать 3 своих приложения.

## 2. Сопряжение с приставкой

1. Mac и Apple TV — в одной сети (не guest Wi-Fi; на роутере не должен быть
   включён client isolation, VPN лучше выключить). Apple требует работающий IPv6
   в локальной сети.
2. На Apple TV: **Settings → Remotes and Devices → Remote App and Devices** —
   оставить этот экран открытым, приставка начнёт искаться по Bonjour.
3. На Mac: Xcode → **Window → Devices and Simulators** (⇧⌘2), либо
   Xcode → Open Developer Tool → **Device Hub**.
4. Приставка появится в списке Discovered → **Pair** → ввести шестизначный код
   с телевизора.

Отдельного «Developer Mode» на tvOS нет — режим разработчика включается самим
фактом сопряжения. Если pairing не видит приставку: проверить, что Mac и Apple TV
пингуются, что открыт порт 62078, и попробовать распарить приставку от других
Mac'ов.

## 3. Подпись

Проект уже сгенерирован (`KinotV.xcodeproj` лежит рядом с папкой `KinotV`).
Если его нет — в терминале в папке проекта: `xcodegen generate`, потом открыть
`KinotV.xcodeproj` двойным кликом.

1. В левой панели Xcode (навигатор, открывается по ⌘1) на самом верху синяя
   иконка с подписью **KinotV** — клик по ней.
2. В большой области справа появятся вкладки: General, **Signing &
   Capabilities**, Resource Tags, Info, Build Settings. Открыть **Signing &
   Capabilities**.
3. Поставить галочку **Automatically manage signing**.
4. В поле **Team** открыть выпадающий список и выбрать свою строку вида
   **«Твоё имя (Personal Team)»**. Если список пустой — Apple ID не добавлен,
   вернуться к шагу 1.
5. Bundle Identifier уже заполнен: `com.dmitrytokyo.kinotv`. Менять не надо.
   Если Xcode скажет, что идентификатор занят, — поменять в `project.yml`
   (`PRODUCT_BUNDLE_IDENTIFIER`) и перегенерировать проект.

Team ID прописан в `project.yml` (`DEVELOPMENT_TEAM`), поэтому после
`xcodegen generate` подпись настраивается сама.

Если Xcode пишет **«Communication with Apple failed / Your team has no devices»**,
он не успел зарегистрировать приставку в команде. Нажать **Try Again**; если не
помогает — собрать из терминала, он регистрирует устройство и профиль сам:

```bash
xcodebuild -project KinotV.xcodeproj -scheme KinotV -configuration Debug \
  -destination 'id=<UDID приставки>' -allowProvisioningUpdates build
```

UDID показывает `xcodebuild -showdestinations -scheme KinotV`.

## 4. Запуск

В тулбаре Xcode выбрать приставку как destination (вместо симулятора) и нажать
**⌘R**. Xcode соберёт, подпишет, поставит по сети и запустит. Иконка KinotV
останется на домашнем экране Apple TV.

## 5. Пересборка

Один раз руками: сопряжение (шаги 2–3) и Team в `project.yml`. Дальше — только
`tools/deploy.sh`: сам находит приставку, подписывает, собирает в `.tmp/build`,
ставит и запускает. Это же и `⌘R` из Xcode, только без рук.

Когда пересобирать:

- подпись бесплатного Apple ID живёт **7 дней**, потом приложение перестаёт
  открываться — пересобрать;
- в `main` влита правка, и она нужна на приставке.

Пока на приставке смотрят кино, не пересобирать: установка прерывает просмотр.
Дождаться, пока человек закончит.

Чистая установка — когда испорчены данные приложения (список просмотров,
настройки), а переустановка поверх их не меняет:

```bash
xcrun devicectl list devices              # имя приставки
xcrun devicectl device uninstall app --device "<имя>" com.dmitrytokyo.kinotv
tools/deploy.sh
```

`config/sync.json` в git нет: без него сборка ставится, но синхронизация списка
выключена (шаблон — `config/sync.example.json`, подробности — `README.md`).

`KinotV.xcodeproj` тоже не в git: его создаёт `xcodegen` из `project.yml`. Если в
`main` появились или удалились файлы, перед `tools/deploy.sh` один раз:

```bash
xcodegen generate
```

Иначе проект остаётся со старым списком файлов, и сборка падает на новом коде
(«cannot find type X in scope»), хотя CI зелёный: там проектом занимается
`tools/setup.sh`.

## Что помнить

- Бесплатный Apple ID: подпись **7 дней**, потом приложение перестанет
  открываться — пересобрать (`tools/deploy.sh`). Платный ($99/год) — раз в год.
- Приложения, поставленные так, видны в Settings → Apps и удаляются там же.
- Если апка падает при запуске на приставке, смотреть лог: Xcode → Window →
  Devices and Simulators → выбрать Apple TV → Open Console.

## Какая сборка на приставке

`tools/deploy.sh` ставит штамп: дата, время и коммит (`202612061259-24ba969`),
плюс ветку, если собирали не с `main`. Штамп виден в «Настройках» внизу экрана
и в `xcrun devicectl device info apps`.

Проверить, не отстала ли сборка от `main`:

```bash
tools/status.sh
```

Скрипт скажет, на сколько коммитов приставка позади и что делать дальше.

## Журнал зависаний

Если плеер ждёт данные от 8 секунд или завершает воспроизведение с ошибкой,
KinotV сохраняет последние запросы прокси и состояние буфера на Apple TV.
В отчёте есть дата, название, серия, озвучка, позиция и коды ошибок.
Хранятся до восьми отчётов в системном кеше приложения.

Забрать отчёты с сопряжённой приставки:

```bash
xcrun devicectl device copy from --device "<имя или ID Apple TV>" \
  --domain-type appDataContainer --domain-identifier com.dmitrytokyo.kinotv \
  --source Library/Caches/PlaybackDiagnostics --destination /tmp/kinotv-playback
```
