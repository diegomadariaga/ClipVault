# ClipVault

Aplicación nativa y liviana de **historial de portapapeles en la barra de menú de macOS**, escrita en **Swift 6 + SwiftUI + AppKit**, compilable **sin Xcode** usando únicamente las Command Line Tools de Apple.

## Características principales
- **100% Local-First**: SQLite local (`WAL`) + **FTS5 contentless** (`remove_diacritics 2`) para búsqueda instantánea y cero telemetría.
- **Retención de 3 meses + Compresión automática**:
  - Textos antiguos (> 7 días) comprimidos con **LZFSE** sin pérdida (manteniendo búsqueda FTS5 y descompresión transparente).
  - Imágenes antiguas no favoritas (> 14 días) compactadas a **HEIC/JPEG**.
  - Purga automática a los 90 días (**los Favoritos nunca expiran ni pierden calidad**).
- **Favoritos organizados en grupos/carpetas personalizadas**: crea grupos (ej. `General`, `Trabajo`, `Personal`, `Snippets`), agrega alias opcionales y copia con **1 clic**.
- **Imágenes + OCR automático (Apple Vision)**: extrae texto en segundo plano, lo indexa en el buscador FTS5 y ofrece botón directo **Copiar OCR**.
- **Contexto de origen**: registra la app activa y, en navegadores compatibles (Safari, Chrome, Arc, Brave, Edge, Vivaldi, Opera), la **URL exacta** y modo **Incógnito** (vía Automatización, sin pedir Accesibilidad ni Grabación de Pantalla).
- **Seguridad y lista negra**:
  - Respeta `org.nspasteboard.ConcealedType` / `TransientType`.
  - Detecta API keys (AWS, Stripe, GitHub, OpenAI, Anthropic, Google, Slack), tokens Bearer, JWT, claves PEM y tarjetas de crédito (con validación Luhn) — enmascarados y con auto-eliminación a los 30 minutos (o ignorado inmediato en Ajustes).
  - Lista negra editable por app, modo Incógnito y patrones de ventana/URL.
- **Atajo global opcional `⌘⇧V`**: activable/desactivable desde Ajustes (vía Carbon, sin Accesibilidad).

## Compilar y ejecutar (sin Xcode)

Requisitos: macOS 14+ y Command Line Tools (`xcode-select --install`).

```bash
# Ejecutar pruebas unitarias e integración (Swift Testing, sin Xcode)
cd ClipVault
chmod +x scripts/run_tests.sh scripts/build_app.sh
./scripts/run_tests.sh

# Compilar y empaquetar dist/ClipVault.app (release, firmado ad-hoc)
./scripts/build_app.sh

# Abrir la aplicación
open dist/ClipVault.app

# Opcional: instalar en /Applications
./scripts/build_app.sh --install
```
