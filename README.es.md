<p align="right">
  <a href="README.md">English</a> | <strong>Español</strong>
</p>

<div align="center">

# ClipVault

**Gestor de historial de portapapeles nativo, liviano y local-first para la barra de menú de macOS.**  
Escrito en Swift 6, SwiftUI y AppKit — cero dependencias externas.

[![Último Release](https://img.shields.io/github/v/release/diegomadariaga/ClipVault?label=release&color=007AFF)](https://github.com/diegomadariaga/ClipVault/releases/latest)
[![Descargas](https://img.shields.io/github/downloads/diegomadariaga/ClipVault/total?color=34C759)](https://github.com/diegomadariaga/ClipVault/releases)
[![macOS 14+ Apple Silicon](https://img.shields.io/badge/macOS-14%2B%20%7C%20Apple%20Silicon-000000?logo=apple&logoColor=white)](#requisitos)
[![Swift 6](https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white)](Package.swift)
[![Licencia MIT](https://img.shields.io/github/license/diegomadariaga/ClipVault?color=blue)](LICENSE)

[**Descargar ClipVault.dmg**](https://github.com/diegomadariaga/ClipVault/releases/latest/download/ClipVault.dmg) · [Todos los Releases](https://github.com/diegomadariaga/ClipVault/releases)

</div>

<!--
## Capturas de pantalla

<p align="center">
  <img src="docs/screenshots/popover.png" alt="Popover de ClipVault en la barra de menú" width="420" />
  <img src="docs/screenshots/settings.png" alt="Ajustes de ClipVault" width="420" />
</p>
-->

## Funcionalidades

- **Búsqueda instantánea 100% local**
  - Respaldado por **SQLite local (`WAL`)** + **FTS5 contentless** (`remove_diacritics 2`) para búsqueda instantánea en clips, texto OCR, app de origen y URLs.
- **Retención de 3 meses y compresión automática**
  - Textos antiguos (> 7 días) comprimidos con **LZFSE** sin pérdida, manteniendo búsqueda FTS5 y descompresión transparente.
  - Imágenes antiguas no favoritas (> 14 días) compactadas automáticamente a **HEIC/JPEG**.
  - Purga automática a los 90 días — **los Favoritos nunca expiran ni pierden calidad**.
- **Favoritos y grupos personalizados**
  - Organiza clips fijados en grupos/carpetas personalizadas (ej. `General`, `Trabajo`, `Personal`, `Snippets`), agrega alias opcionales y copia con **1 clic**.
- **Imágenes + OCR automático (Apple Vision)**
  - Extrae texto de imágenes copiadas en segundo plano, lo indexa en el buscador FTS5 y ofrece botón directo **Copiar OCR**.
- **Contexto de origen y navegadores**
  - Registra la app activa y, en navegadores compatibles (Safari, Chrome, Arc, Brave, Edge, Vivaldi, Opera), la **URL exacta** y modo **Incógnito** vía Automatización (sin pedir Accesibilidad ni Grabación de Pantalla).
- **Seguridad, detección de secretos y lista negra**
  - Respeta `org.nspasteboard.ConcealedType` y `TransientType`.
  - Detecta API keys (AWS, Stripe, GitHub, OpenAI, Anthropic, Google, Slack), tokens Bearer, JWT, claves PEM y tarjetas de crédito (con validación Luhn) — enmascarados y con auto-eliminación a los 30 minutos (o ignorado inmediato en Ajustes).
  - Lista negra editable por app, modo Incógnito y patrones de ventana/URL.
- **Atajo global opcional (`⌘⇧V`)**
  - Activable/desactivable desde Ajustes mediante Carbon, sin requerir permiso de Accesibilidad.

## Requisitos

- **macOS 14.0+ (Sonoma)**
- **Apple Silicon (`arm64`)** para el `.dmg` precompilado (compilando desde código fuente se adapta automáticamente a la arquitectura de tu Mac)
- **Cero dependencias externas** (solo frameworks nativos de Apple y SQLite del sistema)

## Instalación

### Desde DMG (recomendado)

1. Descarga [**ClipVault.dmg**](https://github.com/diegomadariaga/ClipVault/releases/latest/download/ClipVault.dmg) desde el último release.
2. Abre el `.dmg` y arrastra **ClipVault.app** a **Applications**.

> [!NOTE]
> **Aviso de Gatekeeper (app sin notarizar)**  
> ClipVault usa firma ad-hoc (sin cuenta de Apple Developer), por lo que macOS Gatekeeper puede bloquearla al abrirla por primera vez. Usa cualquiera de estas dos opciones:
>
> - **Terminal:**
>   ```bash
>   xattr -cr /Applications/ClipVault.app
>   ```
> - **Ajustes del Sistema:** Ve a **Privacidad y seguridad**, baja hasta el aviso de ClipVault y haz clic en **Abrir igualmente**.

### Desde código fuente

Solo requiere las **Xcode Command Line Tools** de Apple (`xcode-select --install`), sin necesidad de instalar Xcode completo.

```bash
git clone https://github.com/diegomadariaga/ClipVault.git
cd ClipVault

# Ejecutar pruebas unitarias e integración (Swift Testing)
./scripts/run_tests.sh

# Compilar dist/ClipVault.app e instalar en /Applications
./scripts/build_app.sh --install
```

## Privacidad y arquitectura

ClipVault está diseñado para funcionar **100% local-first**:

- **Sin telemetría ni conexiones de red** — todo tu historial permanece exclusivamente en tu Mac.
- **Permisos mínimos** — no solicita Accesibilidad ni Grabación de Pantalla; el permiso de Automatización es opcional y solo se usa para leer la URL activa del navegador y detectar ventanas en modo Incógnito.
- **Manifiesto de privacidad** — incluye [`Resources/PrivacyInfo.xcprivacy`](Resources/PrivacyInfo.xcprivacy) declarando cero rastreo y cero recolección de datos.

### Mapa del proyecto

```text
Sources/
├── ClipVaultCore/          # Librería principal (sin dependencia de SwiftUI)
│   ├── Classification/     # Clasificación de contenido y detección de secretos
│   ├── Context/            # Contexto de app/navegador activo y lista negra
│   ├── Models/             # Modelos de clips, ajustes y filtros de búsqueda
│   ├── OCR/                # OCR en segundo plano con Apple Vision
│   ├── Services/           # Monitor de portapapeles, coordinador y mantenimiento
│   └── Storage/            # Base SQLite + FTS5, compresión LZFSE y almacén de imágenes
└── ClipVaultApp/           # App de barra de menú (SwiftUI + AppKit + atajo Carbon)
    ├── ViewModels/         # Estado de historial y búsqueda
    └── Views/              # Popover, filas, vista de detalle y ajustes

Resources/                  # Info.plist y PrivacyInfo.xcprivacy
Tests/ClipVaultCoreTests/   # Pruebas unitarias e integración (Swift Testing)
scripts/
├── run_tests.sh            # Compila y ejecuta pruebas sin Xcode
├── build_app.sh            # Compila binario release, empaqueta y firma ad-hoc ClipVault.app
└── release.sh              # Ejecuta tests, compila, crea DMG + SHA-256 y publica Release en GitHub
```

## Licencia

Distribuido bajo la [Licencia MIT](LICENSE).
