#!/usr/bin/env bash
# Адреса источников в git не лежат: в репо только пример без доменов,
# реальный config/sources.json — локальный и в .gitignore.
# Скрипт падает, если в Swift или Python появился литерал с настоящим доменом,
# или если кто-то закоммитил настоящий конфиг.
set -euo pipefail
cd "$(dirname "$0")/.."

# Единственное исключение — API GitHub для синхронизации списка в Gist: это не
# домен источника, он не вращается и в экстракции не участвует.
if grep -rEn 'https?://[A-Za-z0-9.-]+\.[A-Za-z]{2,}' \
    --include='*.swift' --include='*.py' \
    KinotV tools | grep -v 'api\.github\.com'; then
    printf '\nАдрес сайта в коде. Перенеси его в config/sources.json.\n' >&2
    exit 1
fi

if git rev-parse --is-inside-work-tree >/dev/null 2>&1 \
    && git ls-files --error-unmatch config/sources.json >/dev/null 2>&1; then
    printf '\nconfig/sources.json попал в git. Он должен быть только локальным.\n' >&2
    exit 1
fi

python3 -m json.tool config/sources.example.json > /dev/null
if [ -f config/sources.json ]; then
    python3 -m json.tool config/sources.json > /dev/null
fi

echo "ok: в коде адресов нет, конфиг валиден и не в git"
