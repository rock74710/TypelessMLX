#!/bin/bash
set -e

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
BUILD_DIR="$PROJECT_DIR/build"
APP_NAME="TypelessMLX"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
ENTITLEMENTS="$PROJECT_DIR/TypelessMLX/TypelessMLX.entitlements"
INSTALL_DIR="/Applications/$APP_NAME.app"
COREAI_REVISION="5de95c6cd29e5e390fb36d87e13b2396668f7974"
APP_VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$PROJECT_DIR/TypelessMLX/Info.plist" 2>/dev/null || echo "0.0.0")
DMG_PATH="$BUILD_DIR/${APP_NAME}-${APP_VERSION}.dmg"
INSTALL_APP=0
ALLOW_ADHOC_SIGNING="${ALLOW_ADHOC_SIGNING:-0}"
SIGN_IDENTITY="${SIGN_IDENTITY:-}"

usage() {
    cat <<EOF
Usage: $0 [--install|-i] [--allow-adhoc]

Environment:
  SIGN_IDENTITY           Code signing identity to use, for example:
                          Apple Development: Your Name (TEAMID)
  ALLOW_ADHOC_SIGNING=1   Allow ad-hoc signing when no identity is available.
                          Privacy permissions may not persist across rebuilds.
EOF
}

for arg in "$@"; do
    case "$arg" in
        --install|-i)
            INSTALL_APP=1
            ;;
        --allow-adhoc)
            ALLOW_ADHOC_SIGNING=1
            ;;
        --help|-h)
            usage
            exit 0
            ;;
        *)
            echo "Unknown argument: $arg" >&2
            usage >&2
            exit 2
            ;;
    esac
done

find_default_signing_identity() {
    security find-identity -v -p codesigning 2>/dev/null |
        awk -F '"' '
            /"Apple Development: / { print $2; found = 1; exit }
            /"Developer ID Application: / && fallback == "" { fallback = $2 }
            END { if (!found && fallback != "") print fallback }
        '
}

if [ -z "$SIGN_IDENTITY" ]; then
    SIGN_IDENTITY="$(find_default_signing_identity || true)"
fi

echo "╔══════════════════════════════════════╗"
echo "║   TypelessMLX Build v${APP_VERSION}        ║"
echo "╚══════════════════════════════════════╝"
echo ""

if [ -z "$SIGN_IDENTITY" ]; then
    if [ "$ALLOW_ADHOC_SIGNING" = "1" ]; then
        SIGN_IDENTITY="-"
        echo "⚠️  Using ad-hoc signing because ALLOW_ADHOC_SIGNING=1."
        echo "   Accessibility/Input Monitoring permissions may need re-approval after rebuilds."
    else
        echo "❌ No Apple code signing identity found."
        echo ""
        echo "Create an Apple Development certificate in Xcode, then run:"
        echo "  security find-identity -v -p codesigning"
        echo "  export SIGN_IDENTITY=\"Apple Development: Your Name (TEAMID)\""
        echo "  $0 --install"
        echo ""
        echo "For disposable builds only:"
        echo "  ALLOW_ADHOC_SIGNING=1 $0 --install"
        exit 1
    fi
else
    echo "🔐 Signing identity: $SIGN_IDENTITY"
fi

# The helper requires macOS 27 and Xcode 27. Keep the existing build on older hosts.
MACOS_MAJOR="$(sw_vers -productVersion | cut -d. -f1)"
COREAI_HELPER=""
if [ "$(uname -m)" = "arm64" ] && [ "$MACOS_MAJOR" -ge 27 ]; then
    mkdir -p "$PROJECT_DIR/.build"
    COREAI_SOURCE="$(mktemp -d "$PROJECT_DIR/.build/coreai-helper.XXXXXX")"
    git clone --depth 1 --branch 1.0.0 https://github.com/apple/coreai-models.git "$COREAI_SOURCE"
    if [ "$(git -C "$COREAI_SOURCE" rev-parse HEAD)" != "$COREAI_REVISION" ]; then
        echo "Unexpected revision for the Core AI helper" >&2
        exit 1
    fi
    git -C "$COREAI_SOURCE" apply "$PROJECT_DIR/scripts/coreai/breeze.patch"
    swift build --package-path "$COREAI_SOURCE" -c release --product speech-recognizer
    COREAI_BIN_DIR="$(swift build --package-path "$COREAI_SOURCE" -c release --show-bin-path)"
    COREAI_HELPER="$COREAI_BIN_DIR/speech-recognizer"
fi

# --- Step 1: Build release binary ---
echo "🔨 Building release binary..."
cd "$PROJECT_DIR"
swift build -c release 2>&1

# --- Step 2: Create app bundle ---
echo ""
echo "📦 Creating app bundle..."

rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"

# Copy executable
cp ".build/release/TypelessMLX" "$APP_BUNDLE/Contents/MacOS/TypelessMLX"

if [ -n "${COREAI_HELPER:-}" ]; then
    cp "$COREAI_HELPER" "$APP_BUNDLE/Contents/MacOS/typeless-coreai"
    COREAI_LICENSES="$APP_BUNDLE/Contents/Resources/licenses/coreai"
    mkdir -p "$COREAI_LICENSES"
    cp "$COREAI_SOURCE/LICENSE" "$COREAI_LICENSES/coreai-models.txt"
    for checkout in "$COREAI_SOURCE/.build/checkouts/"*; do
        for license in "$checkout"/LICENSE* "$checkout"/NOTICE*; do
            [ -f "$license" ] || continue
            cp "$license" "$COREAI_LICENSES/$(basename "$checkout")-$(basename "$license").txt"
        done
    done
fi

# Copy Info.plist
cp "TypelessMLX/Info.plist" "$APP_BUNDLE/Contents/Info.plist"

# Copy backend Python files
mkdir -p "$APP_BUNDLE/Contents/Resources/backend"
cp backend/transcribe_server.py "$APP_BUNDLE/Contents/Resources/backend/"
cp backend/model_validation.py "$APP_BUNDLE/Contents/Resources/backend/"
cp backend/model_manifest.json "$APP_BUNDLE/Contents/Resources/backend/"
cp backend/convert.py "$APP_BUNDLE/Contents/Resources/backend/"
cp backend/requirements.txt "$APP_BUNDLE/Contents/Resources/backend/"
echo "  ✅ Python backend bundled"

# Copy app icon
if [ -f "$PROJECT_DIR/icon/AppIcon.icns" ]; then
    cp "$PROJECT_DIR/icon/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
    echo "  ✅ App icon bundled"
fi

# Create PkgInfo
echo -n "APPL????" > "$APP_BUNDLE/Contents/PkgInfo"

# --- Step 3: Code signing ---
echo ""
echo "🔐 Code signing..."
codesign --force --deep --sign "$SIGN_IDENTITY" \
    --entitlements "$ENTITLEMENTS" \
    --preserve-metadata=identifier \
    "$APP_BUNDLE" 2>&1

# Verify signature
codesign --verify --deep --strict --verbose=2 "$APP_BUNDLE"
codesign -dvv "$APP_BUNDLE" 2>&1 | grep -E "Identifier|Authority|TeamIdentifier|Signature" || true
codesign -dr - "$APP_BUNDLE" 2>&1 | sed 's/^/# /' || true

# --- Step 4: Create DMG ---
echo ""
echo "💿 Creating DMG..."
hdiutil create -volname "$APP_NAME" -srcfolder "$APP_BUNDLE" -ov -format UDZO "$DMG_PATH" 2>&1
DMG_SIZE=$(du -sh "$DMG_PATH" | awk '{print $1}')
echo "  ✅ DMG: $DMG_PATH ($DMG_SIZE)"

# --- Step 5: Report ---
echo ""
APP_SIZE=$(du -sh "$APP_BUNDLE" | awk '{print $1}')
BINARY_SIZE=$(du -sh "$APP_BUNDLE/Contents/MacOS/TypelessMLX" | awk '{print $1}')
echo "═══════════════════════════════════════"
echo "  ✅ Build complete! v${APP_VERSION}"
echo "  📍 $APP_BUNDLE"
echo "  💿 $DMG_PATH"
echo "  📏 App size: $APP_SIZE"
echo "  📏 Binary: $BINARY_SIZE"
echo "  📏 DMG: $DMG_SIZE"
echo "═══════════════════════════════════════"

# --- Step 6: Install (optional) ---
if [ "$INSTALL_APP" = "1" ]; then
    echo ""
    echo "📲 Installing to /Applications..."
    killall TypelessMLX 2>/dev/null || true
    sleep 1
    rm -rf "$INSTALL_DIR"
    cp -R "$APP_BUNDLE" "$INSTALL_DIR"
    echo "✅ Installed to $INSTALL_DIR"
    echo ""
    echo "🚀 Launching TypelessMLX..."
    open "$INSTALL_DIR"
else
    echo ""
    echo "To install: $0 --install"
    echo "To run:     open \"$APP_BUNDLE\""
fi

echo ""
echo "⚠️  首次使用注意事項："
echo "  1. 授權麥克風存取（系統設定 → 隱私權 → 麥克風）"
echo "  2. 授權輔助使用（系統設定 → 隱私權 → 輔助使用）"
echo "  3. 授權輸入監控（系統設定 → 隱私權 → 輸入監控）"
echo "  4. MLX 模型需要 Python 環境。Core AI 選項需要本機 Breeze 模型"
echo "  5. Breeze 優先使用本機 8-bit artifact（~1.5GB）；缺少時沿用舊 FP16 或既有 HF repo"
echo "  6. 完成後預設按 Right Option 開始錄音；可在偏好設定中自訂快捷鍵"
