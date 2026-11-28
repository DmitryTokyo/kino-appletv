#!/bin/sh
# Пересобрать иконку KinotV.
#
# По умолчанию — нейтральная иконка проекта (кинокадр с play), одинаковая у всех.
# Своя картинка: положить файл в tools/icon/personal.jpg (или personal.png) —
# он в .gitignore, в репозиторий не попадает. Можно и передать путь аргументом:
#
#   tools/icon/make.sh                    # дефолтная иконка
#   tools/icon/make.sh ~/Pictures/us.jpg  # своя, только локально
#
# Скрипт вырезает белый фон (если он есть), рендерит два слоя во всех нужных
# размерах tvOS и раскладывает их в KinotV/Assets.xcassets. Сами PNG в git не
# лежат: они генерируются. Поэтому после клонирования запускается setup.sh,
# который вызывает этот скрипт.
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
ASSETS="$ROOT/KinotV/Assets.xcassets/App Icon & Top Shelf Image.brandassets"
WORK="$ROOT/.tmp/icon-build"
mkdir -p "$WORK"
cd "$WORK"

PERSONAL=""
if [ $# -ge 1 ]; then
    PERSONAL=$1
elif [ -f "$HERE/personal.jpg" ]; then
    PERSONAL="$HERE/personal.jpg"
elif [ -f "$HERE/personal.png" ]; then
    PERSONAL="$HERE/personal.png"
fi

if [ -n "$PERSONAL" ]; then
    [ -f "$PERSONAL" ] || { echo "Нет файла: $PERSONAL" >&2; exit 1; }
    echo "→ личная иконка: $PERSONAL"
    swift "$HERE/cutout.swift" "$PERSONAL" couple.png
else
    echo "→ дефолтная иконка проекта"
fi

front() {  # front W H OUT
    if [ -n "$PERSONAL" ]; then
        swift "$HERE/render_icon.swift" front "$1" "$2" "$3" couple.png
    else
        swift "$HERE/render_icon.swift" mark "$1" "$2" "$3"
    fi
}

echo "→ рендерю слои"
swift "$HERE/render_icon.swift" back 400 240 back_1x.png
front 400 240 front_1x.png
swift "$HERE/render_icon.swift" back 800 480 back_2x.png
front 800 480 front_2x.png
swift "$HERE/render_icon.swift" back 1280 768 back_store.png
front 1280 768 front_store.png

echo "→ Top Shelf"
swift "$HERE/render_icon.swift" back 1920 720 b1920.png
front 1920 720 f1920.png
swift "$HERE/compose.swift" b1920.png f1920.png top_shelf_1x.png
swift "$HERE/render_icon.swift" back 3840 1440 b3840.png
front 3840 1440 f3840.png
swift "$HERE/compose.swift" b3840.png f3840.png top_shelf_2x.png
swift "$HERE/render_icon.swift" back 2320 720 b2320.png
front 2320 720 f2320.png
swift "$HERE/compose.swift" b2320.png f2320.png top_shelf_wide_1x.png
swift "$HERE/render_icon.swift" back 4640 1440 b4640.png
front 4640 1440 f4640.png
swift "$HERE/compose.swift" b4640.png f4640.png top_shelf_wide_2x.png

echo "→ раскладываю в ассеты"
cp back_1x.png "$ASSETS/App Icon.imagestack/Back.imagestacklayer/Content.imageset/Back_1x.png"
cp back_2x.png "$ASSETS/App Icon.imagestack/Back.imagestacklayer/Content.imageset/Back_2x.png"
cp front_1x.png "$ASSETS/App Icon.imagestack/Front.imagestacklayer/Content.imageset/Front_1x.png"
cp front_2x.png "$ASSETS/App Icon.imagestack/Front.imagestacklayer/Content.imageset/Front_2x.png"
cp back_store.png "$ASSETS/App Icon - App Store.imagestack/Back.imagestacklayer/Content.imageset/Back_1x.png"
cp front_store.png "$ASSETS/App Icon - App Store.imagestack/Front.imagestacklayer/Content.imageset/Front_1x.png"
cp top_shelf_1x.png "$ASSETS/Top Shelf Image.imageset/TopShelf_1x.png"
cp top_shelf_2x.png "$ASSETS/Top Shelf Image.imageset/TopShelf_2x.png"
cp top_shelf_wide_1x.png "$ASSETS/Top Shelf Image Wide.imageset/TopShelfWide_1x.png"
cp top_shelf_wide_2x.png "$ASSETS/Top Shelf Image Wide.imageset/TopShelfWide_2x.png"

echo "→ готово. Деплой на приставку: $ROOT/tools/deploy.sh"
