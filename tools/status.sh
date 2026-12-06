#!/usr/bin/env bash
# Что стоит на Apple TV и насколько эта сборка отстала от main.
# Штамп ставит tools/deploy.sh: дата, время и коммит.
set -euo pipefail
cd "$(dirname "$0")/.."

fail() { printf 'ОШИБКА: %s\n' "$*" >&2; exit 1; }

mkdir -p .tmp
xcrun devicectl list devices --json-output .tmp/devices.json >/dev/null 2>&1 \
    || fail "devicectl не может получить список устройств."

CDID=$(python3 - <<'PY'
import json
devices = json.load(open(".tmp/devices.json"))["result"]["devices"]
for d in devices:
    hw = d["hardwareProperties"]
    if hw.get("deviceType") == "appleTV" and hw.get("reality") == "physical":
        print(d["identifier"])
        break
PY
)
[ -n "$CDID" ] || fail "Apple TV не найдена. Сопряжение — docs/apple-tv.md."

xcrun devicectl device info apps --device "$CDID" --json-output .tmp/apps.json >/dev/null 2>&1 \
    || fail "Не удалось получить список приложений на приставке."

BUILD=$(python3 - <<'PY'
import json
apps = json.load(open(".tmp/apps.json"))["result"]["apps"]
for a in apps:
    if a.get("bundleIdentifier") == "com.dmitrytokyo.kinotv":
        print(a.get("bundleVersion", ""))
        break
PY
)
[ -n "$BUILD" ] || fail "KinotV на приставке не установлена. Поставить — tools/deploy.sh."

echo "Приставка: $BUILD"
echo "main:      $(git rev-parse --short main) $(git log -1 --format='%s' main)"

case "$BUILD" in
    *-*) ;;
    *) echo "Штампа нет: сборку ставили не через tools/deploy.sh. Пересобрать — tools/deploy.sh."; exit 0 ;;
esac

DATE=$(echo "$BUILD" | cut -d- -f1)
SHA=$(echo "$BUILD" | cut -d- -f2)
BRANCH=$(echo "$BUILD" | cut -d- -f3-)
if [ -n "$BRANCH" ]; then
    echo "Собрано:   $DATE из ветки $BRANCH"
else
    echo "Собрано:   $DATE"
fi

if ! git cat-file -e "$SHA^{commit}" 2>/dev/null; then
    echo "Коммит $SHA локально неизвестен: сделай git fetch."
    exit 0
fi

BEHIND=$(git rev-list --count "$SHA..main")
if [ "$BEHIND" -eq 0 ]; then
    echo "Сборка актуальна: этот коммит уже в main."
else
    echo "Отстала на $BEHIND: в main есть коммиты, которых на приставке нет."
    echo "Пересобрать — tools/deploy.sh."
fi
