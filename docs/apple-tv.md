# Как поставить на Apple TV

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

1. `xcodegen generate && open KinotV.xcodeproj`
2. В навигаторе — проект **KinotV** → таргет **KinotV** → вкладка
   **Signing & Capabilities**.
3. **Automatically manage signing** — включено.
4. **Team** — свой Apple ID (Personal Team).
5. Если Xcode предлагает **Register Device** — нажать, приставка добавится в
   команду.

Bundle ID — `com.dmitrytokyo.kinotv`. Он должен быть свободен в аккаунте; если
Xcode скажет, что идентификатор занят, поменять в `project.yml`
(`PRODUCT_BUNDLE_IDENTIFIER`) на любой другой и перегенерировать проект.

## 4. Запуск

В тулбаре Xcode выбрать приставку как destination (вместо симулятора) и нажать
**⌘R**. Xcode соберёт, подпишет, поставит по сети и запустит. Иконка KinotV
останется на домашнем экране Apple TV.

## Что помнить

- Бесплатный Apple ID: подпись **7 дней**, потом приложение перестанет
  открываться — просто `⌘R` заново. Платный ($99/год) — раз в год.
- Приложения, поставленные так, видны в Settings → Apps и удаляются там же.
- Если апка падает при запуске на приставке, смотреть лог: Xcode → Window →
  Devices and Simulators → выбрать Apple TV → Open Console.
