#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

UNIVERSAL=0
APP_VERSION="${APP_VERSION:-1.0.0}"
BUILD_NUMBER="${BUILD_NUMBER:-1}"
CODESIGN_IDENTITY="${CODESIGN_IDENTITY:--}"

while [ $# -gt 0 ]; do
    case "$1" in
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
        -h|--help)
            echo "Usage: $0 [--universal] [--version X.Y.Z] [--build-number N]"
            exit 0
            ;;
        *)
            echo "Unknown argument: $1" >&2
            exit 1
            ;;
    esac
    shift
done

ARCH_FLAGS=()
if [ "$UNIVERSAL" -eq 1 ]; then
    ARCH_FLAGS=(--arch arm64 --arch x86_64)
    echo "==> Building AiTexStudio v${APP_VERSION} (Release, Universal arm64 + x86_64, whole-module + dead_strip)..."
else
    echo "==> Building AiTexStudio v${APP_VERSION} (Release, native arch, whole-module + dead_strip)..."
fi

swift build -c release \
    "${ARCH_FLAGS[@]}" \
    -Xswiftc -O \
    -Xswiftc -whole-module-optimization \
    -Xcc -O3 \
    -Xlinker -dead_strip

BIN_PATH="$(swift build -c release "${ARCH_FLAGS[@]}" --show-bin-path)/AiTexStudio"
if [ ! -f "$BIN_PATH" ]; then
    echo "ERROR: Release binary not found at $BIN_PATH"
    exit 1
fi

APP_DIR="$ROOT_DIR/build/AiTexStudio.app"
CONTENTS="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS/MacOS"
RES_DIR="$CONTENTS/Resources"

echo "==> Assembling $APP_DIR..."
rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RES_DIR/templates"

cp "$BIN_PATH" "$MACOS_DIR/AiTexStudio"
strip -x "$MACOS_DIR/AiTexStudio"
chmod +x "$MACOS_DIR/AiTexStudio"

# Bundle finalized Concept A icon & splash assets
cp "$ROOT_DIR/texstudio.icns" "$RES_DIR/AiTexStudio.icns"
cp "$ROOT_DIR/images/appicon.png" "$RES_DIR/appicon.png"
cp "$ROOT_DIR/images/splash.png" "$RES_DIR/splash.png"
cp "$ROOT_DIR/images/splash_large.png" "$RES_DIR/splash_large.png"

# Bundle LaTeX starter templates
cp "$ROOT_DIR"/templates/template_*.tex "$RES_DIR/templates/" 2>/dev/null || true

# Pack ALL 4,606 TeXstudio .cwl completion files into a single O(1) memory-mapped zlib archive
python3 - "$ROOT_DIR/completion" "$RES_DIR/completion.cwlpack" <<'PY'
import glob, json, os, struct, sys, zlib

src_dir, out_path = sys.argv[1], sys.argv[2]
files = sorted(glob.glob(os.path.join(src_dir, "*.cwl")))
index = {}
chunks = []
offset = 0

for path in files:
    pkg = os.path.basename(path)[:-4]
    raw = open(path, "rb").read()
    co = zlib.compressobj(level=9, method=zlib.DEFLATED, wbits=-15)
    comp = co.compress(raw) + co.flush()
    index[pkg] = [offset, len(comp), len(raw)]
    chunks.append(comp)
    offset += len(comp)

index_bytes = json.dumps(index, separators=(",", ":")).encode("utf-8")
with open(out_path, "wb") as out:
    out.write(b"ATSCWL01")
    out.write(struct.pack("<II", len(files), len(index_bytes)))
    out.write(index_bytes)
    for c in chunks:
        out.write(c)

size_mb = os.path.getsize(out_path) / (1024 * 1024)
print(f"Packed ALL {len(files)} .cwl completion files into completion.cwlpack ({size_mb:.2f} MB).")
PY

# Write clean native macOS Info.plist
cat > "$CONTENTS/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleDevelopmentRegion</key>
	<string>en</string>
	<key>CFBundleDisplayName</key>
	<string>AiTexStudio</string>
	<key>CFBundleDocumentTypes</key>
	<array>
		<dict>
			<key>CFBundleTypeExtensions</key>
			<array>
				<string>tex</string>
				<string>TEX</string>
				<string>tikz</string>
				<string>bib</string>
				<string>BIB</string>
				<string>sty</string>
				<string>cls</string>
			</array>
			<key>CFBundleTypeIconFile</key>
			<string>AiTexStudio.icns</string>
			<key>CFBundleTypeName</key>
			<string>LaTeX Document</string>
			<key>CFBundleTypeRole</key>
			<string>Editor</string>
			<key>LSHandlerRank</key>
			<string>Alternate</string>
		</dict>
	</array>
	<key>CFBundleExecutable</key>
	<string>AiTexStudio</string>
	<key>CFBundleIconFile</key>
	<string>AiTexStudio.icns</string>
	<key>CFBundleIdentifier</key>
	<string>com.qingyaoai.AiTexStudio</string>
	<key>CFBundleInfoDictionaryVersion</key>
	<string>6.0</string>
	<key>CFBundleName</key>
	<string>AiTexStudio</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleShortVersionString</key>
	<string>${APP_VERSION}</string>
	<key>CFBundleVersion</key>
	<string>${BUILD_NUMBER}</string>
	<key>LSApplicationCategoryType</key>
	<string>public.app-category.developer-tools</string>
	<key>LSMinimumSystemVersion</key>
	<string>14.0</string>
	<key>NSHighResolutionCapable</key>
	<true/>
	<key>NSHumanReadableCopyright</key>
	<string>AiTexStudio — Native macOS LaTeX &amp; AI Editor (inspired by TeXstudio)</string>
	<key>NSPrincipalClass</key>
	<string>NSApplication</string>
</dict>
</plist>
PLIST

plutil -lint "$CONTENTS/Info.plist"

if [ "$CODESIGN_IDENTITY" = "-" ]; then
    echo "==> Ad-hoc code signing $APP_DIR..."
    codesign --force --deep --sign - "$APP_DIR"
else
    echo "==> Code signing $APP_DIR with identity '$CODESIGN_IDENTITY'..."
    codesign --force --deep --options runtime --timestamp --sign "$CODESIGN_IDENTITY" "$APP_DIR"
fi

echo "==> Bundle summary:"
du -sh "$APP_DIR" "$MACOS_DIR/AiTexStudio" "$RES_DIR"
echo "==> Architectures:"
lipo -info "$MACOS_DIR/AiTexStudio"
echo "==> Linked dynamic libraries:"
otool -L "$MACOS_DIR/AiTexStudio"
echo "==> Done: $APP_DIR"
