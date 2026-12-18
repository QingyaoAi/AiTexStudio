#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

APP_VERSION="${APP_VERSION:-1.0.0}"
BUILD_NUMBER="${BUILD_NUMBER:-1}"
UNIVERSAL=1
SKIP_BUILD=0
SKIP_SMOKE_TEST=0

while [ $# -gt 0 ]; do
    case "$1" in
        --native)
            UNIVERSAL=0
            ;;
        --universal)
            UNIVERSAL=1
            ;;
        --version)
            APP_VERSION="$2"
            shift
            ;;
        --build-number)
            BUILD_NUMBER="$2"
            shift
            ;;
        --skip-build)
            SKIP_BUILD=1
            ;;
        --skip-smoke-test)
            SKIP_SMOKE_TEST=1
            ;;
        -h|--help)
            echo "Usage: $0 [--universal|--native] [--version X.Y.Z] [--build-number N] [--skip-build] [--skip-smoke-test]"
            exit 0
            ;;
        *)
            echo "Unknown argument: $1" >&2
            exit 1
            ;;
    esac
    shift
done

if [ "$SKIP_BUILD" -eq 0 ]; then
    BUILD_ARGS=(--version "$APP_VERSION" --build-number "$BUILD_NUMBER")
    if [ "$UNIVERSAL" -eq 1 ]; then
        BUILD_ARGS+=(--universal)
    fi
    "$ROOT_DIR/scripts/build-macos.sh" "${BUILD_ARGS[@]}"
fi

APP_DIR="$ROOT_DIR/build/AiTexStudio.app"
if [ ! -d "$APP_DIR" ]; then
    echo "ERROR: App bundle not found at $APP_DIR" >&2
    exit 1
fi

ARCH_INFO="$(lipo -archs "$APP_DIR/Contents/MacOS/AiTexStudio")"
if [[ "$ARCH_INFO" == *"arm64"* && "$ARCH_INFO" == *"x86_64"* ]]; then
    ARCH_LABEL="macOS-Universal"
else
    ARCH_LABEL="macOS-$(uname -m)"
fi

echo "==> Verifying code signature on $APP_DIR..."
codesign --verify --deep --strict --verbose=2 "$APP_DIR"

if [ "$SKIP_SMOKE_TEST" -eq 0 ]; then
    echo "==> Running app smoke test..."
    "$APP_DIR/Contents/MacOS/AiTexStudio" --smoke-test
fi

VOL_NAME="AiTexStudio"
STAGING_DIR="$ROOT_DIR/build/dmg-staging"
RW_DMG="$ROOT_DIR/build/AiTexStudio-${APP_VERSION}-rw.dmg"
DMG_NAME="AiTexStudio-${APP_VERSION}-${ARCH_LABEL}.dmg"
DMG_PATH="$ROOT_DIR/build/$DMG_NAME"
SHA_PATH="${DMG_PATH}.sha256"
MOUNT_DIR=""

cleanup() {
    if [ -n "$MOUNT_DIR" ] && [ -d "$MOUNT_DIR" ]; then
        hdiutil detach "$MOUNT_DIR" -quiet || hdiutil detach "$MOUNT_DIR" -force -quiet || true
    fi
    rm -f "$RW_DMG"
    rm -rf "$STAGING_DIR"
}
trap cleanup EXIT

echo "==> Preparing DMG staging directory..."
rm -rf "$STAGING_DIR" "$RW_DMG" "$DMG_PATH" "$SHA_PATH"
mkdir -p "$STAGING_DIR"
ditto "$APP_DIR" "$STAGING_DIR/AiTexStudio.app"
ln -s /Applications "$STAGING_DIR/Applications"

echo "==> Creating temporary read-write disk image..."
hdiutil create \
    -volname "$VOL_NAME" \
    -srcfolder "$STAGING_DIR" \
    -fs HFS+ \
    -format UDRW \
    -ov \
    "$RW_DMG" >/dev/null

# Attach read-write image to assign custom volume icon if SetFile is available
if [ -x /usr/bin/SetFile ] && [ -f "$APP_DIR/Contents/Resources/AiTexStudio.icns" ]; then
    MOUNT_DIR="$ROOT_DIR/build/dmg-mount"
    mkdir -p "$MOUNT_DIR"
    hdiutil attach "$RW_DMG" -mountpoint "$MOUNT_DIR" -nobrowse -readwrite >/dev/null
    cp "$APP_DIR/Contents/Resources/AiTexStudio.icns" "$MOUNT_DIR/.VolumeIcon.icns"
    /usr/bin/SetFile -a V "$MOUNT_DIR/.VolumeIcon.icns" || true
    /usr/bin/SetFile -a C "$MOUNT_DIR" || true
    sync
    hdiutil detach "$MOUNT_DIR" -quiet
    rmdir "$MOUNT_DIR" 2>/dev/null || true
    MOUNT_DIR=""
fi

echo "==> Compressing final DMG -> $DMG_PATH..."
hdiutil convert "$RW_DMG" \
    -format UDZO \
    -imagekey zlib-level=9 \
    -ov \
    -o "$DMG_PATH" >/dev/null

echo "==> Verifying generated DMG..."
hdiutil verify "$DMG_PATH" >/dev/null
MOUNT_DIR="$ROOT_DIR/build/dmg-verify-mount"
mkdir -p "$MOUNT_DIR"
hdiutil attach "$DMG_PATH" -mountpoint "$MOUNT_DIR" -nobrowse -readonly >/dev/null
test -d "$MOUNT_DIR/AiTexStudio.app"
test -L "$MOUNT_DIR/Applications"
codesign --verify --deep --strict "$MOUNT_DIR/AiTexStudio.app"
hdiutil detach "$MOUNT_DIR" -quiet
rmdir "$MOUNT_DIR" 2>/dev/null || true
MOUNT_DIR=""

(
    cd "$ROOT_DIR/build"
    shasum -a 256 "$DMG_NAME" > "$(basename "$SHA_PATH")"
)

echo "==> DMG ready:"
ls -lh "$DMG_PATH"
cat "$SHA_PATH"
