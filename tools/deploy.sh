#!/usr/bin/env bash
# Собирает подписанную сборку и ставит её на сопряжённую Apple TV.
# Приставку и Apple ID выставляет человек один раз (см. README); дальше — только
# этот скрипт. Сборка: .tmp/build, там же журнал.
set -euo pipefail
cd "$(dirname "$0")/.."

step() { printf '\n==> %s\n' "$*"; }
die() { printf '\nОШИБКА: %s\n' "$*" >&2; exit 1; }

[ -d KinotV.xcodeproj ] || die "Нет KinotV.xcodeproj. Сначала tools/setup.sh или xcodegen generate."

step "Ищу Apple TV"
mkdir -p .tmp
xcrun devicectl list devices --json-output .tmp/devices.json >/dev/null 2>&1 \
    || die "devicectl не может получить список устройств."

read -r UDID CDID NAME < <(python3 - <<'PY'
import json
devices = json.load(open(".tmp/devices.json"))["result"]["devices"]
for d in devices:
    hw = d["hardwareProperties"]
    if hw.get("deviceType") == "appleTV" and hw.get("reality") == "physical":
        print(hw["udid"], d["identifier"], d["deviceProperties"]["name"])
        break
PY
)

if [ -z "${UDID:-}" ]; then
    die "Apple TV не найдена. Один раз руками:
  1) приставка и Mac в одной сети;
  2) на Apple TV: Settings → Remotes and Devices → Remote App and Devices;
  3) Xcode → Window → Devices and Simulators → Pair, ввести код с телевизора."
fi
echo "$NAME ($UDID)"

step "Сборка с подписью"
# Штамп: дата и коммит. Видно в «Настройках» и в
# `xcrun devicectl device info apps` — так понятно, какая сборка на приставке.
BRANCH=$(git rev-parse --abbrev-ref HEAD)
STAMP="$(date +%Y%m%d%H%M)-$(git rev-parse --short HEAD)"
[ "$BRANCH" = "main" ] || STAMP="$STAMP-${BRANCH//\//-}"
echo "Сборка: $STAMP"
xcodebuild -project KinotV.xcodeproj -scheme KinotV -configuration Debug \
    -destination "id=$UDID" -derivedDataPath .tmp/build \
    CURRENT_PROJECT_VERSION="$STAMP" \
    -allowProvisioningUpdates build | tail -5

APP=.tmp/build/Build/Products/Debug-appletvos/KinotV.app
[ -d "$APP" ] || die "Сборка прошла, но $APP нет."

step "Установка"
xcrun devicectl device install app --device "$CDID" "$APP" | tail -4

step "Запуск"
xcrun devicectl device process launch --device "$CDID" com.dmitrytokyo.kinotv | tail -2

echo
echo "Готово: приложение запущено на $NAME. Сборка $STAMP."
echo "Подпись бесплатного Apple ID живёт 7 дней: просрочилась — этот скрипт."
