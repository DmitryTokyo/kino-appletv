#!/usr/bin/env bash
# Готовит машину и проект. Идемпотентно: можно запускать сколько угодно раз.
# Всё, что делает скрипт, может делать агент; руками человек ставит только Xcode
# и входит в Apple ID (см. README).
set -euo pipefail
cd "$(dirname "$0")/.."

step() { printf '\n==> %s\n' "$*"; }
die() { printf '\nОШИБКА: %s\n' "$*" >&2; exit 1; }

step "Xcode"
if ! xcode-select -p >/dev/null 2>&1; then
    die "Xcode не установлен. Это единственное, что нельзя сделать скриптом:
  App Store → Xcode (или https://developer.apple.com/xcode/)."
fi
xcodebuild -version | head -1

if ! xcodebuild -checkFirstLaunchStatus >/dev/null 2>&1; then
    step "Первичный запуск Xcode (компоненты, лицензия)"
    sudo xcodebuild -license accept 2>/dev/null || true
    xcodebuild -runFirstLaunch
fi

step "Homebrew и xcodegen"
command -v brew >/dev/null || die "Нет Homebrew: https://brew.sh"
command -v xcodegen >/dev/null || brew install xcodegen
xcodegen --version

step "Платформа tvOS"
xcodebuild -showsdks | grep -q 'tvOS' || die "В Xcode нет tvOS SDK — обнови Xcode."
# Уже установленная платформа: команда отрабатывает быстро и ничего не качает.
xcodebuild -downloadPlatform tvOS

step "Иконка"
# Дефолтная, если нет tools/icon/personal.jpg — своя картинка не в git.
tools/icon/make.sh

step "Хуки git"
# Разработка только в рабочих деревьях: хук не даст коммитить из главного чекаута.
git config core.hooksPath .githooks

step "Конфиг источников"
# Домены не в git: локальный config/sources.json собирается из примера.
# Дальше адреса правятся в нём или на приставке — «Настройки».
if [ -f config/sources.json ]; then
    echo "config/sources.json уже есть — не трогаю."
else
    cp config/sources.example.json config/sources.json
    echo "Создан config/sources.json из примера: добавь зеркала в baseURLs"
    echo "или введи адрес на приставке в «Настройках»."
fi

step "Проект"
xcodegen generate

step "Готово"
echo "Дальше: tools/deploy.sh — сборка, подпись и установка на приставку."
echo "Проверка экстрактора без приставки: python3 tools/kinogo/verify.py 'матрица'"
