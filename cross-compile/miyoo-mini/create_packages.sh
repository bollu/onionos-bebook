#!/bin/sh
set -e
if [ "${UNION_PLATFORM}" != "miyoomini" ]; then
    echo "Must be run from cross-compile shell"
    exit 1
fi

cd $(dirname "$0")/../..

VERSION=$1
if [ -z "$VERSION" ]; then
    echo "Version arg is required, e.g. '1.0'"
    exit 1
fi
echo "Version v${VERSION}"

make clean
# Bounded, not bare `make -j`. Unlimited parallelism runs one cc1plus per translation
# unit at once, and the HarfBuzz amalgamation alone is a 1.4MB single unit; inside a
# container with a couple of gigabytes that reliably ends in "Killed signal terminated
# program cc1plus".
make -j"$(nproc 2>/dev/null || echo 4)"

stage_common() {
    local STAGE_ROOT=$1
    local STAGE_APP=$2

    mkdir -p $STAGE_ROOT/Roms/EBOOK/Imgs
    mkdir -p $STAGE_APP
    mkdir -p $STAGE_APP/lib
    mkdir -p $STAGE_APP/resources/fonts

    cp -v resources/fonts/*.ttf $STAGE_APP/resources/fonts
    cp -v resources/fonts/*.txt $STAGE_APP/resources/fonts

    cp -v README.md           $STAGE_APP
    cp -v README.md           $STAGE_ROOT/Roms/EBOOK/
    cp -v cross-compile/miyoo-mini/launch.sh $STAGE_APP/

    # SDL_image is gone: images decode through the vendored stb_image, so neither it
    # nor libjpeg is linked any more. FreeType is new -- the text engine links it
    # directly. The firmware ships one for its own SDL_ttf, but relying on that would
    # mean running against whatever version happens to be there, so bundle ours.
    local LIB_SRC=cross-compile/miyoo-mini/lib
    cp -v $LIB_SRC/liblzma.so.5 $STAGE_APP/lib
    cp -v $LIB_SRC/libxml2.so.2 $STAGE_APP/lib
    cp -v $LIB_SRC/libz.so.1    $STAGE_APP/lib
    cp -v $LIB_SRC/libzip.so.5  $STAGE_APP/lib
    cp -v $PREFIX/lib/libfreetype.so.6 $STAGE_APP/lib

    cp -v build/bebook $STAGE_APP/
}

create_onion_pkg() {
    local STAGE_ROOT=/tmp/staging_onion
    local STAGE_APP=$STAGE_ROOT/App/BeBook

    echo "------------------------------------------"
    echo "Onion: Staging to $STAGE_ROOT"
    rm -rf $STAGE_ROOT

    stage_common $STAGE_ROOT $STAGE_APP

    cp -v resources/icon/icon.png $STAGE_APP/icon.png
    cp -v cross-compile/miyoo-mini/onion_bebook.cfg $STAGE_APP/bebook.cfg
    cat cross-compile/miyoo-mini/config.json | sed "s/VERSION/${VERSION}/" | tee $STAGE_APP/config.json

    # Register books as an OnionOS "system". This is the whole Recents integration:
    # MainUI maintains Roms/recentlist.json for anything it launches from a registered
    # system, so individual books gain recents, favourites and box art without bebook
    # writing to any of it. Onion's own "Ports Collection" is the precedent for a
    # system that is not an emulator.
    mkdir -p $STAGE_ROOT/Emu/EBOOK
    cp -v cross-compile/miyoo-mini/emu/config.json $STAGE_ROOT/Emu/EBOOK/
    cp -v cross-compile/miyoo-mini/emu/launch.sh   $STAGE_ROOT/Emu/EBOOK/
    chmod a+x $STAGE_ROOT/Emu/EBOOK/launch.sh

    local FILENAME="bebook_onion_v${VERSION}.zip"
    (cd $STAGE_ROOT && zip -r $FILENAME .)
    cp -v $STAGE_ROOT/$FILENAME build/
}

create_miniui_pkg() {
    local STAGE_ROOT=/tmp/staging_miniui
    local STAGE_APP=$STAGE_ROOT/Tools/BeBook.pak

    echo "------------------------------------------"
    echo "MiniUI: Staging to $STAGE_ROOT"
    rm -rf $STAGE_ROOT

    stage_common $STAGE_ROOT $STAGE_APP

    echo $VERSION > $STAGE_APP/version
    cp -v cross-compile/miyoo-mini/miniui_bebook.cfg $STAGE_APP/bebook.cfg

    local FILENAME="bebook_miniui_v${VERSION}.zip"
    (cd $STAGE_ROOT && zip -r $FILENAME .)
    cp -v $STAGE_ROOT/$FILENAME build/
}

create_onion_pkg
create_miniui_pkg
