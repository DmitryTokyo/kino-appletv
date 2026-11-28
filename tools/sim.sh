#!/usr/bin/env bash
# Собирает апку без подписи, ставит в tvOS Simulator и запускает. Нужен, чтобы
# смотреть вьюхи глазами на Mac: приставка, Apple ID и подпись не нужны.
# Окно симулятора остаётся открытым — управление стрелками и Enter.
set -euo pipefail
cd "$(dirname "$0")/.."

step() { printf '\n==> %s\n' "$*"; }
die() { printf '\nОШИБКА: %s\n' "$*" >&2; exit 1; }

[ -d KinotV.xcodeproj ] || die "Нет KinotV.xcodeproj. Сначала tools/setup.sh или xcodegen generate."

if [ ! -f config/sources.json ]; then
    printf 'ВНИМАНИЕ: config/sources.json нет — апка стартует без адресов и просит их\n'
    printf 'в «Настройках». Выдачу и плеер так не проверить.\n'
fi

step "Сборка под симулятор"
xcodebuild -project KinotV.xcodeproj -scheme KinotV -configuration Debug \
    -destination 'generic/platform=tvOS Simulator' \
    -derivedDataPath .tmp/sim \
    CODE_SIGNING_ALLOWED=NO build | tail -5

APP=.tmp/sim/Build/Products/Debug-appletvsimulator/KinotV.app
[ -d "$APP" ] || die "Сборка прошла, но $APP нет."

step "Симулятор"
# Загруженный tvOS-симулятор, если он есть; иначе первый выключенный.
UDID=$(xcrun simctl list devices available -j | python3 -c '
import json, sys

devices = json.load(sys.stdin)["devices"]
tv = [d for runtime, ds in devices.items() if "tvOS" in runtime for d in ds]
for state in ("Booted", "Shutdown"):
    for d in tv:
        if d["state"] == state:
            print(d["udid"])
            sys.exit()
')
[ -n "$UDID" ] || die "Нет tvOS-симулятора. Xcode → Settings → Components → поставить платформу tvOS."

xcrun simctl boot "$UDID" 2>/dev/null || true
open -a Simulator --args -CurrentDeviceUDID "$UDID"
xcrun simctl bootstatus "$UDID" -b >/dev/null

step "Установка и запуск"
xcrun simctl install "$UDID" "$APP"
xcrun simctl launch "$UDID" com.dmitrytokyo.kinotv

echo
echo "Готово: KinotV запущена в симуляторе. Стрелки — фокус, Enter — выбор, Esc — назад."
