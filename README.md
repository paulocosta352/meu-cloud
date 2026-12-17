# Meu Cloud

**A self-hosted personal cloud, like Google Drive, that runs on your own hardware.**
A home server stores the files. One Flutter codebase gives you apps for **Android, iOS and the web**
to upload, organise, preview and share them from anywhere. Each person gets a private space,
the family shares a common one, and the data stays on the owner's disks, with protection against disk failure.

[![Backend CI](https://github.com/paulocosta352/meu-cloud/actions/workflows/backend-ci.yml/badge.svg)](https://github.com/paulocosta352/meu-cloud/actions/workflows/backend-ci.yml)
[![Frontend CI](https://github.com/paulocosta352/meu-cloud/actions/workflows/frontend-ci.yml/badge.svg)](https://github.com/paulocosta352/meu-cloud/actions/workflows/frontend-ci.yml)
![TypeScript](https://img.shields.io/badge/TypeScript-strict-3178C6?logo=typescript&logoColor=white)
![Node.js](https://img.shields.io/badge/Node.js-24-339933?logo=nodedotjs&logoColor=white)
![Flutter](https://img.shields.io/badge/Flutter-Android%20·%20iOS%20·%20Web-02569B?logo=flutter&logoColor=white)
![Tests](https://img.shields.io/badge/tests-4200%2B-brightgreen)

> 🇵🇹 [Versão em português](README.pt.md)

---

## Highlights

| | |
| --- | --- |
| **Full-stack, built end to end** | TypeScript/Fastify REST API, SQLite, and a Flutter app for Android, iOS and web, all in one repo |
| **4,200+ automated tests** | ~2,300 backend tests (Vitest: unit and integration) and ~1,900 frontend tests (unit, widget and browser). CI runs on Ubuntu and Windows |
| **Security-first** | Two security audits, end-to-end encrypted vault (AES-256-GCM + PBKDF2), signed updates (Ed25519), revocable JWT sessions, path-traversal and zip-bomb protection, CSP |
| **Built for real-world networks** | Resumable chunked uploads, HTTP Range downloads, streamed ZIP64, brotli/gzip compression |
| **Ships as a product** | Installers for Windows (`.exe` service), Linux (`.deb`, systemd) and macOS (`.pkg`, launchd), built by GitHub Actions with SHA-256 checksums and an SBOM |
| **Accessible and localised** | WCAG 2.1 AA pass with automated contrast and tap-target tests; English and Portuguese with ARB/JSON message catalogues |
| **Privacy and compliance** | GDPR data export, versioned terms and privacy consent, and an invite-only registration flow |

## Features

**Files**
- Explorer-style browsing: details, list and icon views, sortable columns, server-generated thumbnails for photos and videos (sharp, ffmpeg), multi-select, rename, copy, cut and paste.
- **Resumable uploads** in 8 MB chunks with automatic retries and atomic writes, so files are never left half written. Folder upload and drag and drop on the web, with streaming so multi-GB files never fill memory.
- **Trash** with restore, **file versions** (keep the last N, restore any), and **ZIP download** of folders and selections, streamed with ZIP64.
- **Search** by name (accent and case insensitive) and **full-text search inside documents** (PDF, DOCX, XLSX, PPTX, ODF, plain text) with SQLite FTS5, plus **OCR** of images with Tesseract.
- **Storage analysis and duplicate detection** by content hash.

**Sharing**
- Share folders with other users, either **view only** or **can edit**.
- **Public links** with an expiry date and an optional password, and **file requests**, so people without an account can upload into one of your folders.

**Photos**
- **Automatic photo backup** on Android, running in the background with WorkManager, Wi-Fi only by default, and resumable.
- **Timeline** by EXIF capture date and a **map** of geotagged photos (OpenStreetMap).

**Security and privacy**
- **Encrypted vault**: files and file names are encrypted on the device (AES-256-GCM, PBKDF2-SHA256 with 310k iterations), so the server never sees the key. It includes a recovery key and handles files up to 4 GB, encrypted in chunks.
- bcrypt passwords, revocable JWT sessions, account lockout, "sign out other devices", security headers (CSP, anti-clickjacking) and uniform error responses with a `requestId`.
- Invite-only registration, password reset by email, and account deletion or **data export**.

**Server administration (from the app)**
- **Setup wizard**: no config files are needed. The server prints a one-time code, and you choose the disk and create the admin account in the browser.
- **Disks and redundancy**: create mirrors or parity sets with the OS tools (**ZFS** on Linux, **Storage Spaces** on Windows, **AppleRAID** on macOS), replace failed disks, and **migrate to a new disk** with file-by-file verification.
- **Disk health**: SMART and ZFS monitoring with alerts and email notifications.
- **Off-site backup** to S3-compatible storage (B2, R2, Wasabi, AWS, MinIO), a folder or SFTP. Backups are **encrypted before they leave the server** (AES-256-GCM with scrypt) and **incremental with content-defined chunking (FastCDC)**, and the app can verify and restore them.
- **Remote access over HTTPS**: Tailscale, or a public domain with **Let's Encrypt** certificates that the server requests and renews itself (no nginx and no certbot).
- **In-app updates**, accepted only when the Ed25519 signature and the SHA-256 checksum are valid.
- Live network traffic, speed tests, quotas, and an optional iSCSI "games disk".

## Architecture

```mermaid
flowchart LR
    subgraph Clients["Flutter app (one codebase)"]
        A[Android]
        I[iOS]
        W[Web]
    end
    subgraph Server["Node.js 24 · Fastify · TypeScript"]
        API[REST API<br/>JWT auth · i18n errors]
        DB[(SQLite<br/>+ FTS5)]
        MEDIA[sharp / ffmpeg<br/>thumbnails · OCR]
        JOBS[Background jobs<br/>health · backup · indexing]
    end
    DISK[(Server disks<br/>ZFS / Storage Spaces / AppleRAID)]
    OFF[(Off-site backup<br/>S3 · SFTP · folder)]

    Clients -- "HTTPS / JSON + streams<br/>(Tailscale or public domain)" --> API
    API --> DB
    API --> MEDIA
    API -- streams --> DISK
    JOBS -- "encrypted, incremental" --> OFF
```

- **Backend**: a modular Fastify app, with one folder per domain (auth, files, trash, shares, vault and so on). It is strict TypeScript, and files are handled as streams end to end. Quotas are enforced while the data is arriving, and the server refuses to write if the storage disk is not mounted.
- **Frontend**: a feature-first Flutter app with the Dio HTTP client and ARB localisation. It adapts to screen size (bottom bar on phones, side rail on wide screens) and shows the last cached listing while fetching the new one.

More detail and the design decisions are in [docs/architecture.md](docs/architecture.md).

## Tech stack

| Area | Technologies |
| --- | --- |
| Backend | Node.js 24, TypeScript, Fastify 5, SQLite (FTS5), sharp, ffmpeg, Tesseract, Vitest |
| Frontend | Flutter / Dart, Dio, WorkManager, flutter_test |
| Security | bcrypt, JWT, AES-256-GCM, PBKDF2, scrypt, Ed25519 |
| Infra / DevOps | GitHub Actions (CI on Ubuntu and Windows, release pipeline), systemd, launchd, Windows services, Tailscale, Let's Encrypt (ACME) |

## Repository layout

```
meu-cloud/
├── backend/     TypeScript API (Fastify, SQLite)
│   ├── src/     application code, one module per domain
│   └── tests/   unit and integration tests (Vitest)
├── frontend/    Flutter app (Android, iOS, Web)
│   ├── lib/     feature-first code
│   └── test/    unit, widget and browser tests
├── packaging/   installers for Windows, Linux and macOS
├── docs/        architecture, API, errors, storage, backup, security and more
└── .github/     CI and release workflows
```

## Getting started

**Requirements:** Node.js 24+ and Flutter (stable). Optional: ffmpeg for video thumbnails and Tesseract for OCR.

```bash
# Backend
cd backend
npm install
npm run dev          # http://localhost:3000
```

On the first run the server starts a **setup wizard** and prints a one-time code (for example `K7QP-2M9X`).
Open the server address in a browser, enter the code, pick a disk and create the admin account. No `.env` file is needed,
although one still works if you prefer to configure the server by hand (`cp .env.example .env`).

```bash
# Web app (the backend serves it)
cd frontend
flutter build web --release --no-web-resources-cdn

# Android
flutter build apk --release
```

## Quality

```bash
scripts/check.sh          # checks only the parts that changed, in parallel
scripts/check.sh --all    # full backend and frontend checks
```

| Command (in `backend/`) | What it does |
| --- | --- |
| `npm test` | Unit and integration tests |
| `npm run test:coverage` | Tests with a coverage report |
| `npm run check` | Type checks, lint, formatting and tests (the same as CI) |
| `npm run bench` | Response-time and payload benchmarks |

Frontend: `flutter analyze`, `flutter test` and `dart test -p chrome`.

## Documentation

- [User guide](docs/user-guide.en.md) · [Guia de utilização (PT)](docs/guia-utilizador.md)
- [Architecture and decisions](docs/architecture.md) · [API reference](docs/api.md) · [Error catalogue](docs/errors.md)
- [Security policy](SECURITY.md) · [Security audit](docs/security-audit.md) · [Accessibility statement](docs/legal/accessibility.md)
- [Installing](docs/install.md) · [Disks and redundancy](docs/disks.md) · [Remote access](docs/access.md) · [Off-site backup](docs/backup.md)

Some documents are only available in Portuguese.

## Roadmap

- [x] Files, sharing, public links, file requests, versions, trash and search (including full-text search and OCR)
- [x] Android photo backup, photo timeline and map
- [x] Encrypted vault and encrypted, incremental off-site backups
- [x] Disk management, disk health monitoring and in-app server administration
- [x] Installers for Windows, Linux and macOS, and signed in-app updates
- [x] Dark mode, English and Portuguese, accessibility (WCAG 2.1 AA)
- [ ] Test the installers on real machines and code-sign them (Windows and Apple)
- [ ] iOS builds (Codemagic) and store publishing
- [ ] Haptics and Lottie animations

## Author

**Paulo Costa** · [GitHub](https://github.com/paulocosta352)

© Paulo Costa. All rights reserved. The source code is published so that it can be read and reviewed.
