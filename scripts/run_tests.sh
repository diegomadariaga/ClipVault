#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BUILD_DIR="$PROJECT_DIR/.build/tests-direct"
CLT_DIR="/Library/Developer/CommandLineTools"
TESTING_FW_DIR="$CLT_DIR/Library/Developer/Frameworks"
TESTING_PLUGIN_DIR="$CLT_DIR/usr/lib/swift/host/plugins/testing"

cd "$PROJECT_DIR"
SDK="$(xcrun --show-sdk-path)"
ARCH="$(uname -m)"
TARGET="${ARCH}-apple-macosx14.0"

rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR"

echo "==> Compilando ClipVaultCore para pruebas ($TARGET)..."
CORE_SOURCES=()
while IFS= read -r file; do
    CORE_SOURCES+=("$file")
done < <(find Sources/ClipVaultCore -name '*.swift' | sort)

swiftc -Onone -g -swift-version 6 -sdk "$SDK" -target "$TARGET" \
    -parse-as-library -emit-module -emit-library -static \
    -module-name ClipVaultCore \
    -emit-module-path "$BUILD_DIR/ClipVaultCore.swiftmodule" \
    -o "$BUILD_DIR/libClipVaultCore.a" \
    "${CORE_SOURCES[@]}"

echo "==> Compilando ClipVaultCoreTests con Swift Testing..."
cat > "$BUILD_DIR/TestMain.swift" <<'EOF'
import Darwin
import Testing

@main
struct ClipVaultTestRunner {
    static func main() async {
        let exitCode: CInt = await Testing.__swiftPMEntryPoint()
        Darwin.exit(exitCode)
    }
}
EOF

TEST_SOURCES=("$BUILD_DIR/TestMain.swift")
while IFS= read -r file; do
    TEST_SOURCES+=("$file")
done < <(find Tests/ClipVaultCoreTests -name '*.swift' | sort)

swiftc -Onone -g -swift-version 6 -sdk "$SDK" -target "$TARGET" \
    -parse-as-library \
    -I "$BUILD_DIR" -L "$BUILD_DIR" -lClipVaultCore \
    -F "$TESTING_FW_DIR" -framework Testing \
    -plugin-path "$TESTING_PLUGIN_DIR" \
    -Xlinker -rpath -Xlinker "$TESTING_FW_DIR" \
    -Xlinker -rpath -Xlinker "$CLT_DIR/Library/Developer/usr/lib" \
    -lsqlite3 \
    -framework AppKit -framework Vision \
    -framework UniformTypeIdentifiers -framework ImageIO \
    -framework CryptoKit \
    -o "$BUILD_DIR/ClipVaultCoreTests" \
    "${TEST_SOURCES[@]}"

echo "==> Ejecutando suite de pruebas..."
"$BUILD_DIR/ClipVaultCoreTests"
