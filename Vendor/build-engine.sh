#!/bin/sh
set -eu
export LC_ALL=C COPYFILE_DISABLE=1
cd "$SRCROOT"
if [ ! -f Vendor/7zip/CPP/7zip/Bundles/Alone2/makefile.gcc ]; then
    echo "error: Run git submodule update --init --recursive before building."
    exit 1
fi
# Cache by source content, including headers not tracked in upstream makefiles.
digest=$(find Vendor/7zip Engine Vendor/build-engine.sh -type f ! -name .git -print0 | xargs -0 shasum -a 256 | sort | shasum -a 256 | cut -d' ' -f1)
build="$DERIVED_FILE_DIR/7zip-$digest"
frameworks="$TARGET_BUILD_DIR/$FRAMEWORKS_FOLDER_PATH"
docs="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH/7-Zip"
mkdir -p "$frameworks" "$docs" "$build"
if [ ! -e "$build/ready" ]; then
    tar --exclude=.git -czf "$docs/source.tar.gz" Vendor/7zip Vendor/build-engine.sh Engine
    cp "$docs/source.tar.gz" "$build/source.tar.gz"
    tar xzf "$build/source.tar.gz" -C "$build"
    # Keep upstream pristine. Adapt only the private build copy for library use.
    ui="$build/Vendor/7zip/CPP/7zip/UI/Console"
    # Password requests return to AppKit. Never read stdin.
    sed -i '' '/RINOK(GetPassword_HRESULT(_so, Password))/{
        N
        s/.*PasswordIsDefined = true;/    return E_ABORT;/
    }' "$ui/OpenCallbackConsole.cpp" "$ui/UpdateCallbackConsole.cpp"
    sed -i '' 's/return (g_BreakCounter != 0);/return __atomic_load_n(\&g_BreakCounter, __ATOMIC_RELAXED) != 0;/' "$ui/ConsoleClose.h"
    sed -i '' 's/NConsoleClose::g_BreakCounter == 1/__atomic_load_n(\&NConsoleClose::g_BreakCounter, __ATOMIC_RELAXED) == 1/' "$ui/UpdateCallbackConsole.cpp"
    sed -i '' '/return __atomic_load_n/i\
#ifdef Z7_APPKIT\
  ::WaitIfPaused();\
#endif
' "$ui/ConsoleClose.h"
    sed -i '' '1i\
#ifdef Z7_APPKIT\
void WaitIfPaused();\
#endif
' "$ui/ConsoleClose.h"
    # Forward codec counters while running. FinishArchive includes headers and volumes.
    sed -i '' -e '1i\
#include "../../Bundles/Alone2/Progress.h"
' -e '/CUpdateCallbackConsole::SetNumItems(/{
n
a\
  ReportSizes(stat.NewData.GetTotalBytes() + stat.OldData.GetTotalBytes(), UINT64_MAX);
}' -e '/CUpdateCallbackConsole::FinishArchive(/{
n
a\
  ReportSizes(UINT64_MAX, st.OutArcFileSize);
}' -e '/CUpdateCallbackConsole::SetRatioInfo(/{
s@/\* outSize \*/@outSize@
n
a\
  if (outSize) ReportSizes(UINT64_MAX, *outSize);
}' "$ui/UpdateCallbackConsole.cpp"
    sed -i '' -e '1i\
#include "../../Bundles/Alone2/Progress.h"
' -e '/CArchiveExtractCallback::SetRatioInfo(/{
n
a\
#ifdef Z7_APPKIT\
  ReportSizes(inSize ? *inSize : UINT64_MAX, outSize ? *outSize : UINT64_MAX);\
#endif
}' "$ui/../Common/ArchiveExtractCallback.cpp"
    cp Engine/Progress.h Engine/Bridge.cpp Engine/Native.cpp "$build/Vendor/7zip/CPP/7zip/Bundles/Alone2/"
    touch "$build/ready"
else
    cp "$build/source.tar.gz" "$docs/"
fi
unset CC CXX CFLAGS CXXFLAGS LDFLAGS LD
bundles="$build/Vendor/7zip/CPP/7zip/Bundles"
for arch in $ARCHS; do
    case "$arch" in
        arm64) platform=arm64 ;;
        x86_64) platform=x64 ;;
        *) echo "error: Unsupported 7-Zip architecture $arch"; exit 1 ;;
    esac
    make -s -j 6 -C "$bundles/Alone2" -f "../../cmpl_mac_$platform.mak" -f "$build/Engine/Library.mk" O="obj_$arch" embedded
    make -s -j 6 -C "$bundles/SFXCon" -f "../../cmpl_mac_$platform.mak" O="obj_$arch"
done
install_component() {
    dir=$1
    name=$2
    target=$3
    set --
    for arch in $ARCHS; do
        set -- "$@" "$bundles/$dir/obj_$arch/$name"
    done
    lipo -create "$@" -output "$target"
    if [ "${CODE_SIGNING_ALLOWED:-YES}" = YES ]; then
        codesign --force --sign "${EXPANDED_CODE_SIGN_IDENTITY:--}" "$target"
    fi
}
install_component Alone2 lib7zip.dylib "$frameworks/lib7zip.dylib"
install_component SFXCon 7zCon "$docs/7zCon.sfx"
cp Vendor/7zip/DOC/{License,copying,readme,unRarLicense}.txt "$docs/"
cp Vendor/7zip/CPP/7zip/UI/FileManager/*.bmp Vendor/7zip/CPP/7zip/UI/FileManager/FM.ico "$docs/"
mkdir -p "$docs/Lang"
cp Vendor/Lang/*.txt Vendor/Lang/en.ttt "$docs/Lang/"
