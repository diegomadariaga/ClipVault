#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
APP_NAME="ClipVault"
DIST_DIR="$PROJECT_DIR/dist"
APP_BUNDLE="$DIST_DIR/${APP_NAME}.app"
DMG_NAME="${APP_NAME}.dmg"
DMG_PATH="$DIST_DIR/$DMG_NAME"
SHA_PATH="$DIST_DIR/${DMG_NAME}.sha256"

VERSION=""
DRY_RUN=false
SKIP_TESTS=false

usage() {
    cat <<EOF
Uso: $0 <X.Y.Z> [--dry-run] [--skip-tests]

Empaqueta y publica una versión de ${APP_NAME}:
  1. Valida formato semántico (X.Y.Z), estado de git y sesión de gh.
  2. Ejecuta ./scripts/run_tests.sh (salvo --skip-tests).
  3. Compila ${APP_NAME}.app con ./scripts/build_app.sh --version X.Y.Z.
  4. Genera dist/${DMG_NAME} (UDZO) y dist/${DMG_NAME}.sha256.
  5. Crea tag vX.Y.Z y publica GitHub Release (salvo --dry-run).

Opciones:
  --dry-run     Ejecuta tests, build y DMG localmente sin crear tag ni publicar en GitHub.
  --skip-tests  Omite ./scripts/run_tests.sh.
  -h, --help    Muestra esta ayuda.
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --dry-run)
            DRY_RUN=true
            shift
            ;;
        --skip-tests)
            SKIP_TESTS=true
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        -*)
            echo "Error: opción desconocida '$1'" >&2
            usage >&2
            exit 1
            ;;
        *)
            if [[ -n "$VERSION" ]]; then
                echo "Error: se especificó más de una versión ('$VERSION' y '$1')." >&2
                exit 1
            fi
            VERSION="$1"
            shift
            ;;
    esac
done

if [[ -z "$VERSION" ]]; then
    echo "Error: debes indicar una versión (ej. $0 1.0.0)." >&2
    usage >&2
    exit 1
fi

if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "Error: versión inválida '$VERSION'. Usa formato semántico X.Y.Z (ej. 1.0.0)." >&2
    exit 1
fi

TAG="v$VERSION"

cd "$PROJECT_DIR"

echo "==> Validando entorno..."
for cmd in hdiutil shasum gh git; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        echo "Error: no se encontró el comando requerido '$cmd'." >&2
        exit 1
    fi
done

if ! gh auth status >/dev/null 2>&1; then
    echo "Error: GitHub CLI (gh) no tiene una sesión activa. Ejecuta 'gh auth login'." >&2
    exit 1
fi

if [[ "$DRY_RUN" == false ]]; then
    if [[ -n "$(git status --porcelain)" ]]; then
        echo "Error: hay cambios sin commitear en el repositorio. Haz commit o usa --dry-run." >&2
        exit 1
    fi

    if git rev-parse "$TAG" >/dev/null 2>&1; then
        echo "Error: el tag local '$TAG' ya existe." >&2
        exit 1
    fi

    if git ls-remote --exit-code --tags origin "refs/tags/$TAG" >/dev/null 2>&1; then
        echo "Error: el tag remoto '$TAG' ya existe en origin." >&2
        exit 1
    fi
else
    echo "==> Modo --dry-run activo (no se creará tag ni se publicará en GitHub)."
fi

if [[ "$SKIP_TESTS" == false ]]; then
    echo "==> Ejecutando pruebas..."
    "$SCRIPT_DIR/run_tests.sh"
else
    echo "==> Omitiendo pruebas (--skip-tests)."
fi

echo "==> Compilando ${APP_NAME}.app v${VERSION}..."
"$SCRIPT_DIR/build_app.sh" --version "$VERSION"

BUILT_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP_BUNDLE/Contents/Info.plist")"
if [[ "$BUILT_VERSION" != "$VERSION" ]]; then
    echo "Error: CFBundleShortVersionString ($BUILT_VERSION) no coincide con $VERSION." >&2
    exit 1
fi
echo "==> Versión verificada en Info.plist: $BUILT_VERSION"

echo "==> Empaquetando $DMG_PATH..."
STAGING_DIR="$(mktemp -d "${TMPDIR:-/tmp}/${APP_NAME}-dmg.XXXXXX")"
cleanup() {
    rm -rf "$STAGING_DIR"
}
trap cleanup EXIT

cp -R "$APP_BUNDLE" "$STAGING_DIR/${APP_NAME}.app"
ln -s /Applications "$STAGING_DIR/Applications"

mkdir -p "$DIST_DIR"
rm -f "$DMG_PATH" "$SHA_PATH"

hdiutil create \
    -volname "$APP_NAME" \
    -srcfolder "$STAGING_DIR" \
    -ov \
    -format UDZO \
    "$DMG_PATH"

(
    cd "$DIST_DIR"
    shasum -a 256 "$DMG_NAME" > "$(basename "$SHA_PATH")"
)

SHA256_HASH="$(awk '{print $1}' "$SHA_PATH")"
echo "==> DMG generado: $DMG_PATH"
echo "==> SHA-256: $SHA256_HASH"

if [[ "$DRY_RUN" == true ]]; then
    echo "==> Dry-run completado con éxito. Artefactos listos en dist/:"
    ls -lh "$DMG_PATH" "$SHA_PATH"
    exit 0
fi

echo "==> Creando y subiendo tag $TAG..."
git tag -a "$TAG" -m "Release $TAG"
git push origin "$TAG"

RELEASE_NOTES="$(cat <<EOF
## Instalación / Installation

1. Descarga \`${DMG_NAME}\` y arrastra **${APP_NAME}.app** a **Applications**.
2. Como la app usa firma ad-hoc (sin notarizar), la primera vez ejecuta en Terminal:
   \`\`\`bash
   xattr -cr /Applications/${APP_NAME}.app
   \`\`\`
   *(O ábrela desde Ajustes del Sistema → Privacidad y seguridad → Abrir igualmente).*

## Verificación / Checksum (SHA-256)

\`\`\`text
${SHA256_HASH}  ${DMG_NAME}
\`\`\`
EOF
)"

echo "==> Publicando Release $TAG en GitHub..."
gh release create "$TAG" "$DMG_PATH" "$SHA_PATH" \
    --title "${APP_NAME} ${TAG}" \
    --notes "$RELEASE_NOTES" \
    --generate-notes

echo "==> Release ${TAG} publicado con éxito."
