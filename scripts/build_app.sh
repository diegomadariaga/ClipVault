#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
APP_NAME="ClipVault"
BUILD_DIR="$PROJECT_DIR/.build/release-direct"
DIST_DIR="$PROJECT_DIR/dist"
APP_BUNDLE="$DIST_DIR/${APP_NAME}.app"
INSTALL_TO_APPLICATIONS=false

for arg in "$@"; do
    case "$arg" in
        --install)
            INSTALL_TO_APPLICATIONS=true
            ;;
        -h|--help)
            echo "Uso: $0 [--install]"
            echo "  Compila ClipVault en modo release sin Xcode usando swiftc y genera dist/ClipVault.app"
            echo "  --install   Copia ClipVault.app a /Applications/"
            exit 0
            ;;
        *)
            echo "Opción desconocida: $arg" >&2
            exit 1
            ;;
    esac
done

cd "$PROJECT_DIR"
SDK="$(xcrun --show-sdk-path)"
ARCH="$(uname -m)"
TARGET="${ARCH}-apple-macosx14.0"

rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR"

echo "==> Compilando ClipVaultCore ($TARGET, Swift 6, -O)..."
CORE_SOURCES=()
while IFS= read -r file; do
    CORE_SOURCES+=("$file")
done < <(find Sources/ClipVaultCore -name '*.swift' | sort)

swiftc -O -swift-version 6 -sdk "$SDK" -target "$TARGET" \
    -parse-as-library -emit-module -emit-library -static \
    -module-name ClipVaultCore \
    -emit-module-path "$BUILD_DIR/ClipVaultCore.swiftmodule" \
    -o "$BUILD_DIR/libClipVaultCore.a" \
    "${CORE_SOURCES[@]}"

echo "==> Compilando ClipVaultApp ($TARGET, Swift 6, -O)..."
APP_SOURCES=()
while IFS= read -r file; do
    APP_SOURCES+=("$file")
done < <(find Sources/ClipVaultApp -name '*.swift' | sort)

swiftc -O -swift-version 6 -sdk "$SDK" -target "$TARGET" \
    -I "$BUILD_DIR" -L "$BUILD_DIR" -lClipVaultCore \
    -lsqlite3 \
    -framework AppKit -framework SwiftUI -framework Vision \
    -framework UniformTypeIdentifiers -framework ImageIO \
    -framework CryptoKit -framework Carbon -framework ServiceManagement \
    -o "$BUILD_DIR/ClipVaultApp" \
    "${APP_SOURCES[@]}"

echo "==> Ensamblando bundle $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"

cp "$BUILD_DIR/ClipVaultApp" "$APP_BUNDLE/Contents/MacOS/ClipVaultApp"
chmod +x "$APP_BUNDLE/Contents/MacOS/ClipVaultApp"
cp "$PROJECT_DIR/Resources/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
if [[ -f "$PROJECT_DIR/Resources/PrivacyInfo.xcprivacy" ]]; then
    cp "$PROJECT_DIR/Resources/PrivacyInfo.xcprivacy" "$APP_BUNDLE/Contents/Resources/PrivacyInfo.xcprivacy"
fi
echo -n "APPL????" > "$APP_BUNDLE/Contents/PkgInfo"

echo "==> Firmando bundle ad-hoc (codesign)..."
codesign --force --deep --sign - "$APP_BUNDLE"

echo "==> Verificando firma..."
codesign --verify --verbose=2 "$APP_BUNDLE"

echo "==> Bundle creado con éxito: $APP_BUNDLE"

if [[ "$INSTALL_TO_APPLICATIONS" == true ]]; then
    echo "==> Instalando en /Applications/${APP_NAME}.app..."
    rm -rf "/Applications/${APP_NAME}.app"
    cp -R "$APP_BUNDLE" "/Applications/${APP_NAME}.app"
    echo "==> Instalado en /Applications/${APP_NAME}.app"
fi
