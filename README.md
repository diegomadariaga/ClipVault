<p align="right">
  <strong>English</strong> | <a href="README.es.md">Español</a>
</p>

<div align="center">

# ClipVault

**Native, lightweight, local-first clipboard history manager for the macOS menu bar.**  
Built with Swift 6, SwiftUI, and AppKit — zero external dependencies.

[![Latest Release](https://img.shields.io/github/v/release/diegomadariaga/ClipVault?label=release&color=007AFF)](https://github.com/diegomadariaga/ClipVault/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/diegomadariaga/ClipVault/total?color=34C759)](https://github.com/diegomadariaga/ClipVault/releases)
[![macOS 14+ Apple Silicon](https://img.shields.io/badge/macOS-14%2B%20%7C%20Apple%20Silicon-000000?logo=apple&logoColor=white)](#requirements)
[![Swift 6](https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white)](Package.swift)
[![MIT License](https://img.shields.io/github/license/diegomadariaga/ClipVault?color=blue)](LICENSE)

[**Download ClipVault.dmg**](https://github.com/diegomadariaga/ClipVault/releases/latest/download/ClipVault.dmg) · [All Releases](https://github.com/diegomadariaga/ClipVault/releases)

</div>

<!--
## Screenshots

<p align="center">
  <img src="docs/screenshots/popover.png" alt="ClipVault menu bar popover" width="420" />
  <img src="docs/screenshots/settings.png" alt="ClipVault settings" width="420" />
</p>
-->

## Features

- **Instant Local-First Search**
  - Backed by local **SQLite (`WAL`)** + **contentless FTS5** (`remove_diacritics 2`) for instant full-text search across clips, OCR text, source apps, and URLs.
- **90-Day Retention & Automatic Compression**
  - Text older than 7 days is losslessly compressed with **LZFSE** while keeping FTS5 search and transparent decompression.
  - Non-favorite images older than 14 days are automatically compacted to **HEIC/JPEG**.
  - Automatic purge after 90 days — **Favorites never expire or lose quality**.
- **Favorites & Custom Groups**
  - Organize pinned clips into custom groups/folders (e.g., `General`, `Work`, `Personal`, `Snippets`), attach optional aliases, and copy with **1 click**.
- **Images & Automatic OCR (Apple Vision)**
  - Extracts text from copied images in the background, indexes it in FTS5, and offers a direct **Copy OCR** button.
- **Source Context & Browser Awareness**
  - Records the active app and, in supported browsers (Safari, Chrome, Arc, Brave, Edge, Vivaldi, Opera), captures the **exact URL** and **Incognito/Private mode** via Automation (no Accessibility or Screen Recording permissions required).
- **Security, Secret Detection & Blacklist**
  - Respects `org.nspasteboard.ConcealedType` and `TransientType`.
  - Detects API keys (AWS, Stripe, GitHub, OpenAI, Anthropic, Google, Slack), Bearer tokens, JWTs, PEM keys, and credit cards (with Luhn validation) — masked and auto-deleted after 30 minutes (or ignored immediately in Settings).
  - Editable blacklist by app, Incognito mode, and window/URL patterns.
- **Optional Global Shortcut (`⌘⇧V`)**
  - Toggleable from Settings via Carbon APIs, with no Accessibility permission required.

## Requirements

- **macOS 14.0+ (Sonoma)**
- **Apple Silicon (`arm64`)** for the prebuilt `.dmg` (building from source compiles natively for your Mac's architecture)
- **Zero external dependencies** (uses only native Apple frameworks and system SQLite)

## Installation

### From DMG (Recommended)

1. Download [**ClipVault.dmg**](https://github.com/diegomadariaga/ClipVault/releases/latest/download/ClipVault.dmg) from the latest release.
2. Open the `.dmg` and drag **ClipVault.app** into **Applications**.

> [!NOTE]
> **Gatekeeper notice (unsigned / unnotarized app)**  
> ClipVault is ad-hoc signed (without an Apple Developer account), so macOS Gatekeeper may block it on first launch. To open it the first time, use either of these options:
>
> - **Terminal:**
>   ```bash
>   xattr -cr /Applications/ClipVault.app
>   ```
> - **System Settings:** Go to **Privacy & Security**, scroll down to the ClipVault notice, and click **Open Anyway**.

### From Source

Only Apple's **Xcode Command Line Tools** (`xcode-select --install`) are required — no full Xcode installation needed.

```bash
git clone https://github.com/diegomadariaga/ClipVault.git
cd ClipVault

# Run unit and integration tests (Swift Testing)
./scripts/run_tests.sh

# Build dist/ClipVault.app and install to /Applications
./scripts/build_app.sh --install
```

## Privacy & Architecture

ClipVault is designed to be **100% local-first**:

- **Zero telemetry & zero network access** — all clipboard data stays exclusively on your Mac.
- **Minimal permissions** — never requests Accessibility or Screen Recording; Automation is optional and only used to read the active browser tab URL and detect Incognito/Private windows.
- **Privacy manifest** — ships with [`Resources/PrivacyInfo.xcprivacy`](Resources/PrivacyInfo.xcprivacy) declaring no tracking and no collected data.

### Project Structure

```text
Sources/
├── ClipVaultCore/          # Core library (no SwiftUI dependency)
│   ├── Classification/     # Content classification & secret detection
│   ├── Context/            # Active app/browser context & blacklist matching
│   ├── Models/             # Clipboard items, settings, search filters
│   ├── OCR/                # Background image OCR using Apple Vision
│   ├── Services/           # Pasteboard monitor, coordinator, maintenance scheduler
│   └── Storage/            # SQLite + FTS5 database, LZFSE compression, image store
└── ClipVaultApp/           # Menu bar app (SwiftUI + AppKit + Carbon hotkey)
    ├── ViewModels/         # History & search state
    └── Views/              # Popover UI, item rows, detail view, settings

Resources/                  # Info.plist and PrivacyInfo.xcprivacy
Tests/ClipVaultCoreTests/   # Unit & integration tests (Swift Testing)
scripts/
├── run_tests.sh            # Compile & run tests without Xcode
├── build_app.sh            # Compile release binary, bundle & ad-hoc sign ClipVault.app
└── release.sh              # Test, build, package DMG + SHA-256 & publish GitHub Release
```

## License

Released under the [MIT License](LICENSE).
