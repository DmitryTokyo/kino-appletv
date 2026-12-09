#!/usr/bin/env bash
# Собирает апку без подписи, ставит в tvOS Simulator и запускает. Нужен, чтобы
# смотреть вьюхи глазами на Mac: приставка, Apple ID и подпись не нужны.
# Окно симулятора не открывается: апка стартует в фоне, экран виден на снимке
# .tmp/sim/screen.png. Окно со стрелками и Enter — tools/sim.sh --show.
set -euo pipefail
cd "$(dirname "$0")/.."

step() { printf '\n==> %s\n' "$*"; }
die() { printf '\nОШИБКА: %s\n' "$*" >&2; exit 1; }

SHOW=0
SHOT_ONLY=0
for arg in "$@"; do
    case "$arg" in
        --show) SHOW=1 ;;
        --shot) SHOT_ONLY=1 ;;
        -h|--help)
            sed -n '2,5p' "$0" | sed 's/^# \{0,1\}//'
            exit 0
            ;;
        *) die "Неизвестный аргумент: $arg. Есть --show, --shot и --help." ;;
    esac
done

[ -d KinotV.xcodeproj ] || die "Нет KinotV.xcodeproj. Сначала tools/setup.sh или xcodegen generate."

if [ ! -f config/sources.json ]; then
    printf 'ВНИМАНИЕ: config/sources.json нет — апка стартует без адресов и просит их\n'
    printf 'в «Настройках». Выдачу и плеер так не проверить.\n'
fi

# Номер устройства симулятора: загруженный tvOS, если он есть; иначе первый выключенный.
pick_device() {
    xcrun simctl list devices available -j | python3 -c '
import json, sys

devices = json.load(sys.stdin)["devices"]
tv = [d for runtime, ds in devices.items() if "tvOS" in runtime for d in ds]
for state in ("Booted", "Shutdown"):
    for d in tv:
        if d["state"] == state:
            print(d["udid"])
            sys.exit()
'
}

shot() {
    local udid=$1 path=${2:-.tmp/sim/screen.png}
    mkdir -p "$(dirname "$path")"
    xcrun simctl io "$udid" screenshot "$path" >/dev/null 2>&1
    printf 'Снимок экрана: %s\n' "$path"
}

# Только снимок уже запущенной апки: без сборки, чтобы проверить, что видно сейчас.
if [ "$SHOT_ONLY" -eq 1 ]; then
    UDID=$(pick_device)
    [ -n "$UDID" ] || die "Нет tvOS-симулятора. Xcode → Settings → Components → поставить платформу tvOS."
    shot "$UDID"
    exit 0
fi

step "Сборка под симулятор"
xcodebuild -project KinotV.xcodeproj -scheme KinotV -configuration Debug \
    -destination 'generic/platform=tvOS Simulator' \
    -derivedDataPath .tmp/sim \
    CODE_SIGNING_ALLOWED=NO build | tail -5

APP=.tmp/sim/Build/Products/Debug-appletvsimulator/KinotV.app
[ -d "$APP" ] || die "Сборка прошла, но $APP нет."

step "Симулятор"
UDID=$(pick_device)
[ -n "$UDID" ] || die "Нет tvOS-симулятора. Xcode → Settings → Components → поставить платформу tvOS."

xcrun simctl boot "$UDID" 2>/dev/null || true
if [ "$SHOW" -eq 1 ]; then
    open -a Simulator --args -CurrentDeviceUDID "$UDID"
fi
xcrun simctl bootstatus "$UDID" -b >/dev/null

step "Установка и запуск"
xcrun simctl install "$UDID" "$APP"
xcrun simctl launch "$UDID" com.dmitrytokyo.kinotv

echo
if [ "$SHOW" -eq 1 ]; then
    echo "Готово: KinotV запущена в окне симулятора. Стрелки — фокус, Enter — выбор, Esc — назад."
else
    sleep 4
    step "Проверка кадра"
    shot "$UDID" .tmp/sim/screen.png
    echo
    echo "Готово: KinotV запущена в симуляторе, окна нет. Свежий снимок — tools/sim.sh --shot."
    echo "Нужно окно со стрелками — tools/sim.sh --show."
fi
