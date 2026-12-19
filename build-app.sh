#!/bin/bash
set -e

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
BUILD_DIR="$PROJECT_DIR/build"
APP_NAME="TypelessCoreAI"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
ENTITLEMENTS="$PROJECT_DIR/TypelessMLX/TypelessMLX.entitlements"
INSTALL_DIR="/Applications/$APP_NAME.app"
COREAI_REVISION="5de95c6cd29e5e390fb36d87e13b2396668f7974"
APP_VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$PROJECT_DIR/TypelessMLX/Info.plist" 2>/dev/null || echo "0.0.0")
DMG_PATH="$BUILD_DIR/${APP_NAME}-${APP_VERSION}.dmg"
ZIP_PATH="$BUILD_DIR/${APP_NAME}-${APP_VERSION}.zip"
INSTALL_APP=0
NOTARIZE=0
HARDENED_RUNTIME=0
ALLOW_ADHOC_SIGNING="${ALLOW_ADHOC_SIGNING:-0}"
SIGN_IDENTITY="${SIGN_IDENTITY:-}"
NOTARY_PROFILE="${NOTARY_PROFILE:-TypelessCoreAI}"

usage() {
    cat <<EOF
Usage: $0 [--install|-i] [--allow-adhoc] [--notarize]

Options:
  --notarize              Sign with a Developer ID Application identity plus the
                          hardened runtime and a secure timestamp, then submit the
                          app and the DMG to Apple notarization and staple both.

Environment:
  SIGN_IDENTITY           Code signing identity to use, for example:
                          Apple Development: Your Name (TEAMID)
  ALLOW_ADHOC_SIGNING=1   Allow ad-hoc signing when no identity is available.
                          Privacy permissions may not persist across rebuilds.
  NOTARY_PROFILE          notarytool keychain profile name (default: TypelessCoreAI).
                          Create it once:
                            xcrun notarytool store-credentials TypelessCoreAI \\
                              --apple-id <apple-id> --team-id <TEAMID> \\
                              --password <app-specific-password>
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
        --notarize)
            NOTARIZE=1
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

find_developer_id_identity() {
    security find-identity -v -p codesigning 2>/dev/null |
        awk -F '"' '/"Developer ID Application: / { print $2; exit }'
}

# codesign also accepts a SHA-1 hash; resolve it to the certificate name so the
# Developer ID checks below see the real identity type.
resolve_identity_name() {
    security find-identity -v -p codesigning 2>/dev/null |
        awk -v hash="$1" -F '"' '$0 ~ hash { print $2; exit }'
}

case "$SIGN_IDENTITY" in
    [0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f])
        RESOLVED_IDENTITY="$(resolve_identity_name "$SIGN_IDENTITY" || true)"
        if [ -n "$RESOLVED_IDENTITY" ]; then
            echo "🔎 Resolved signing identity: $RESOLVED_IDENTITY"
            SIGN_IDENTITY="$RESOLVED_IDENTITY"
        fi
        ;;
esac

if [ "$NOTARIZE" = "1" ]; then
    # Notarization only accepts a Developer ID Application signature.
    if [ -z "$SIGN_IDENTITY" ]; then
        SIGN_IDENTITY="$(find_developer_id_identity || true)"
    fi
    case "$SIGN_IDENTITY" in
        "Developer ID Application: "*) ;;
        *)
            echo "❌ --notarize requires a Developer ID Application identity." >&2
            echo "   Found: ${SIGN_IDENTITY:-none}" >&2
            echo "   List identities: security find-identity -v -p codesigning" >&2
            exit 1
            ;;
    esac
    if ! xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null 2>&1; then
        echo "❌ notarytool keychain profile '$NOTARY_PROFILE' is missing or invalid." >&2
        echo "   Create it with:" >&2
        echo "     xcrun notarytool store-credentials \"$NOTARY_PROFILE\" \\" >&2
        echo "       --apple-id <apple-id> --team-id <TEAMID> --password <app-specific-password>" >&2
        exit 1
    fi
    HARDENED_RUNTIME=1
    ALLOW_ADHOC_SIGNING=0
elif [ -z "$SIGN_IDENTITY" ]; then
    SIGN_IDENTITY="$(find_default_signing_identity || true)"
fi

# A Developer ID signature is for distribution: always harden it.
case "$SIGN_IDENTITY" in
    "Developer ID Application: "?*) HARDENED_RUNTIME=1 ;;
esac

echo "╔══════════════════════════════════════╗"
echo "║   TypelessCoreAI Build v${APP_VERSION}        ║"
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
cp ".build/release/TypelessCoreAI" "$APP_BUNDLE/Contents/MacOS/TypelessCoreAI"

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

cp "scripts/cohere_worker.py" "$APP_BUNDLE/Contents/Resources/cohere_worker.py"
cp "scripts/setup-cohere.sh" "$APP_BUNDLE/Contents/Resources/setup-cohere.sh"

# Copy Info.plist
cp "TypelessMLX/Info.plist" "$APP_BUNDLE/Contents/Info.plist"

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

CODESIGN_FLAGS=(--force --sign "$SIGN_IDENTITY" --entitlements "$ENTITLEMENTS" --preserve-metadata=identifier)
if [ "$HARDENED_RUNTIME" = "1" ]; then
    # Notarization requires the hardened runtime and a secure timestamp.
    CODESIGN_FLAGS+=(--options runtime --timestamp)
    echo "  🛡  Hardened runtime + secure timestamp"
else
    CODESIGN_FLAGS+=(--timestamp=none)
fi

# Sign nested executables before the bundle; --deep is unsupported for submission.
if [ -f "$APP_BUNDLE/Contents/MacOS/typeless-coreai" ]; then
    codesign "${CODESIGN_FLAGS[@]}" "$APP_BUNDLE/Contents/MacOS/typeless-coreai" 2>&1
fi
codesign "${CODESIGN_FLAGS[@]}" "$APP_BUNDLE/Contents/MacOS/TypelessCoreAI" 2>&1
codesign "${CODESIGN_FLAGS[@]}" "$APP_BUNDLE" 2>&1

# Verify signature
codesign --verify --deep --strict --verbose=2 "$APP_BUNDLE"
codesign -dvv "$APP_BUNDLE" 2>&1 | grep -E "Identifier|Authority|TeamIdentifier|Signature" || true
codesign -dr - "$APP_BUNDLE" 2>&1 | sed 's/^/# /' || true

# --- Step 3b: Notarize the app ---
if [ "$NOTARIZE" = "1" ]; then
    echo ""
    echo "📝 Notarizing app..."
    rm -f "$ZIP_PATH"
    ditto -c -k --keepParent "$APP_BUNDLE" "$ZIP_PATH"
    xcrun notarytool submit "$ZIP_PATH" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$APP_BUNDLE"
    xcrun stapler validate "$APP_BUNDLE"
    rm -f "$ZIP_PATH"
    echo "  ✅ App notarized and stapled"
fi

# --- Step 4: Create DMG ---
echo ""
echo "💿 Creating DMG..."
hdiutil create -volname "$APP_NAME" -srcfolder "$APP_BUNDLE" -ov -format UDZO "$DMG_PATH" 2>&1

# Gatekeeper assesses the disk image's own primary signature, so sign it too.
if [ "$HARDENED_RUNTIME" = "1" ]; then
    codesign --force --sign "$SIGN_IDENTITY" --timestamp "$DMG_PATH" 2>&1
    (cd "$BUILD_DIR" && shasum -a 256 "$(basename "$DMG_PATH")" > "$(basename "$DMG_PATH").sha256")
    echo "  🔐 DMG signed"
fi

DMG_SIZE=$(du -sh "$DMG_PATH" | awk '{print $1}')
echo "  ✅ DMG: $DMG_PATH ($DMG_SIZE)"

# --- Step 4b: Notarize the DMG ---
if [ "$NOTARIZE" = "1" ]; then
    echo ""
    echo "📝 Notarizing DMG..."
    xcrun notarytool submit "$DMG_PATH" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$DMG_PATH"
    xcrun stapler validate "$DMG_PATH"
    (cd "$BUILD_DIR" && shasum -a 256 "$(basename "$DMG_PATH")" > "$(basename "$DMG_PATH").sha256")
    DMG_SIZE=$(du -sh "$DMG_PATH" | awk '{print $1}')
    echo "  ✅ DMG notarized and stapled"
    echo "  🔎 Gatekeeper check:"
    spctl --assess --type open --context context:primary-signature -vv "$DMG_PATH"
fi

# --- Step 5: Report ---
echo ""
APP_SIZE=$(du -sh "$APP_BUNDLE" | awk '{print $1}')
BINARY_SIZE=$(du -sh "$APP_BUNDLE/Contents/MacOS/TypelessCoreAI" | awk '{print $1}')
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
    killall "$APP_NAME" 2>/dev/null || true
    killall TypelessMLX 2>/dev/null || true
    sleep 1
    rm -rf "$INSTALL_DIR"
    cp -R "$APP_BUNDLE" "$INSTALL_DIR"
    echo "✅ Installed to $INSTALL_DIR"
    echo ""
    echo "🚀 Launching TypelessCoreAI..."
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
echo "  4. Core AI 選項需要本機 Breeze 模型"
echo "  5. 完成後預設按 Right Option 開始錄音；可在偏好設定中自訂快捷鍵"
