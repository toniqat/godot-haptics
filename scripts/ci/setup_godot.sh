#!/bin/bash
# Installs a Godot editor and the export templates one platform needs, for the
# test build workflow (.github/workflows/test-builds.yml).
#
#   ./scripts/ci/setup_godot.sh <version> <windows|android|ios>
#
# <version> is a Godot release such as 4.5 or 4.5.1 (stable only). Writes
# GODOT=<editor binary> to $GITHUB_ENV (or prints it outside Actions).
# Downloads go to .cache/godot/<version>/, which the workflow caches: the
# template archive is about 1 GB, so only the files the platform needs are kept.
set -e

VERSION=$1
TARGET=$2
if [ -z "$VERSION" ] || [ -z "$TARGET" ]; then
    echo "usage: $0 <version> <windows|android|ios>" >&2
    exit 1
fi

TAG="${VERSION}-stable"
BASE_URL="https://github.com/godotengine/godot/releases/download/${TAG}"
CACHE_DIR=".cache/godot/${VERSION}"
mkdir -p "$CACHE_DIR"
CACHE_DIR=$(cd "$CACHE_DIR" && pwd)

case "$TARGET" in
    windows)
        EDITOR_ZIP="Godot_v${TAG}_win64.exe.zip"
        EDITOR_BIN="Godot_v${TAG}_win64_console.exe"
        TEMPLATE_DIR="$(cygpath -u "$APPDATA")/Godot/export_templates/${VERSION}.stable"
        FILES="windows_debug_x86_64.exe windows_release_x86_64.exe windows_debug_x86_64_console.exe windows_release_x86_64_console.exe"
        ;;
    android)
        EDITOR_ZIP="Godot_v${TAG}_linux.x86_64.zip"
        EDITOR_BIN="Godot_v${TAG}_linux.x86_64"
        TEMPLATE_DIR="$HOME/.local/share/godot/export_templates/${VERSION}.stable"
        FILES="android_source.zip android_debug.apk android_release.apk"
        ;;
    ios)
        EDITOR_ZIP="Godot_v${TAG}_macos.universal.zip"
        EDITOR_BIN="Godot.app/Contents/MacOS/Godot"
        TEMPLATE_DIR="$HOME/Library/Application Support/Godot/export_templates/${VERSION}.stable"
        FILES="ios.zip"
        ;;
    *)
        echo "unknown target: $TARGET" >&2
        exit 1
        ;;
esac
FILES="$FILES version.txt"

# extract <zip> <dest> [members...]: unzip, or Python where there is no unzip
# (Git Bash on the Windows runner).
extract() {
    if command -v unzip >/dev/null 2>&1; then
        unzip -q -o "$1" "${@:3}" -d "$2"
    else
        python -c 'import sys, zipfile
z = zipfile.ZipFile(sys.argv[1])
z.extractall(sys.argv[2], sys.argv[3:] or None)' "$@"
    fi
}

# Editor
if [ ! -e "$CACHE_DIR/$EDITOR_BIN" ]; then
    echo ">> Downloading $EDITOR_ZIP"
    curl -fL --retry 3 -o "$CACHE_DIR/$EDITOR_ZIP" "$BASE_URL/$EDITOR_ZIP"
    extract "$CACHE_DIR/$EDITOR_ZIP" "$CACHE_DIR"
    rm "$CACHE_DIR/$EDITOR_ZIP"
fi
chmod +x "$CACHE_DIR/$EDITOR_BIN" 2>/dev/null || true

# Templates: keep only this platform's files from the archive
missing=0
for f in $FILES; do
    [ -f "$CACHE_DIR/templates/$f" ] || missing=1
done
if [ "$missing" = 1 ]; then
    TPZ="Godot_v${TAG}_export_templates.tpz"
    echo ">> Downloading $TPZ"
    curl -fL --retry 3 -o "$CACHE_DIR/$TPZ" "$BASE_URL/$TPZ"
    members=""
    for f in $FILES; do members="$members templates/$f"; done
    extract "$CACHE_DIR/$TPZ" "$CACHE_DIR" $members
    rm "$CACHE_DIR/$TPZ"
fi

mkdir -p "$TEMPLATE_DIR"
for f in $FILES; do
    cp "$CACHE_DIR/templates/$f" "$TEMPLATE_DIR/"
done
echo ">> Templates in $TEMPLATE_DIR:"
ls -l "$TEMPLATE_DIR"

GODOT="$CACHE_DIR/$EDITOR_BIN"
"$GODOT" --version
if [ -n "$GITHUB_ENV" ]; then
    echo "GODOT=$GODOT" >> "$GITHUB_ENV"
else
    echo "GODOT=$GODOT"
fi
