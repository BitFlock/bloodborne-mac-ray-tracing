#!/usr/bin/env bash
# Builds the release: bloodborne-mac's own app (the version the patches are made for) with this
# repository's bb-probe and libbbgpu.dylib in it, as "Bloodborne RT.app", zipped into dist/.
#   bash scripts/package.sh rt1             build (scripts/setup.sh), then package v0.10.3-rt1
#   bash scripts/package.sh rt1 --no-build  package what runtime/out/ holds
# The app keeps bloodborne-mac's bundle identifier, so it shares the official app's settings and
# saves. Only those two files differ from the official download, which is checked by its SHA-256.
set -euo pipefail
cd -- "$(dirname -- "$0")/.."

APP_VERSION=0.10.3 # bloodborne-mac's release whose runtime (c61d264) the patches are made for
APP_ZIP_URL=https://github.com/bloodborne-native/bloodborne-mac/releases/download/v$APP_VERSION/bloodborne_mac-v$APP_VERSION-macos-arm64.zip
APP_ZIP_SHA256=4a88f8157a4af743e3d4189d12fa74f9a7896fc1ce00c85f7a6e509e02f2989f
APP_NAME="Bloodborne RT"

REV=${1:-}
if [[ ! $REV =~ ^rt[0-9]+$ ]]; then
    echo "usage: bash scripts/package.sh rt<n> [--no-build]" >&2
    exit 1
fi
VERSION=v$APP_VERSION-$REV
if [[ ${2:-} != --no-build ]]; then
    bash scripts/setup.sh
fi
PROBE=runtime/out/bb-probe
GPU=runtime/out/gpu/libbbgpu.dylib
for f in "$PROBE" "$GPU"; do
    [[ -f $f ]] || { echo "$f is missing: build first (bash scripts/setup.sh)" >&2; exit 1; }
done

mkdir -p dist/cache
ZIP=dist/cache/$(basename "$APP_ZIP_URL")
if [[ ! -f $ZIP ]] || [[ $(shasum -a 256 "$ZIP" | cut -d' ' -f1) != "$APP_ZIP_SHA256" ]]; then
    echo "downloading bloodborne-mac v$APP_VERSION"
    curl -fL --progress-bar -o "$ZIP.part" "$APP_ZIP_URL"
    mv "$ZIP.part" "$ZIP"
fi
if [[ $(shasum -a 256 "$ZIP" | cut -d' ' -f1) != "$APP_ZIP_SHA256" ]]; then
    echo "$ZIP is not the expected download (SHA-256 differs)" >&2
    exit 1
fi

WORK=dist/work
rm -rf "$WORK"
mkdir -p "$WORK"
ditto -x -k "$ZIP" "$WORK"
APP="$WORK/$APP_NAME.app"
mv "$WORK/Bloodborne.app" "$APP"
C="$APP/Contents"

cp "$PROBE" "$C/MacOS/bb-probe"
cp "$GPU" "$C/Frameworks/libbbgpu.dylib"
chmod 755 "$C/MacOS/bb-probe" "$C/Frameworks/libbbgpu.dylib"
# The build's rpaths point into runtime/; in the app the libraries are in Contents/Frameworks,
# as in the official build (bb-probe: @executable_path/../Frameworks only, libbbgpu: none).
rpaths() { otool -l "$1" | awk '/cmd LC_RPATH/ {getline; getline; print $2}'; }
while read -r p; do
    [[ -n $p ]] && install_name_tool -delete_rpath "$p" "$C/MacOS/bb-probe" 2>/dev/null
done < <(rpaths "$C/MacOS/bb-probe")
install_name_tool -add_rpath @executable_path/../Frameworks "$C/MacOS/bb-probe" 2>/dev/null
while read -r p; do
    [[ -n $p ]] && install_name_tool -delete_rpath "$p" "$C/Frameworks/libbbgpu.dylib" 2>/dev/null
done < <(rpaths "$C/Frameworks/libbbgpu.dylib")
# Every library they load must be in the app or the system.
for f in "$C/MacOS/bb-probe" "$C/Frameworks/libbbgpu.dylib"; do
    if otool -l "$f" | grep -q "$PWD"; then
        echo "$f still refers to $PWD" >&2
        exit 1
    fi
    while read -r lib; do
        case $lib in
            @rpath/*) [[ -f $C/Frameworks/${lib#@rpath/} ]] || { echo "$f needs $lib, not in the app" >&2; exit 1; } ;;
            /System/* | /usr/lib/*) ;;
            *) echo "$f needs $lib, outside the app" >&2; exit 1 ;;
        esac
    done < <(otool -L "$f" | tail -n +2 | awk '{print $1}' | grep -v "^@rpath/$(basename "$f")$")
done

PLIST="$C/Info.plist"
plutil -replace CFBundleName -string "$APP_NAME" "$PLIST"
plutil -replace CFBundleDisplayName -string "$APP_NAME" "$PLIST"
plutil -replace CFBundleVersion -string "$VERSION" "$PLIST"

xattr -cr "$APP"
# Ad hoc, as the official app: the two new files, then the bundle (its main executable seals the
# changed Info.plist). Everything else keeps the official signatures and bytes.
codesign --force --sign - "$C/MacOS/bb-probe" "$C/Frameworks/libbbgpu.dylib" >/dev/null 2>&1
codesign --force --sign - "$APP" >/dev/null 2>&1
codesign --verify --deep --strict "$APP"

OUT=dist/Bloodborne-RT-$VERSION-macos-arm64.zip
rm -f "$OUT"
ditto -c -k --keepParent "$APP" "$OUT"
(cd dist && shasum -a 256 "$(basename "$OUT")" > SHA256SUMS.txt)
echo "packaged $OUT"
cat dist/SHA256SUMS.txt
