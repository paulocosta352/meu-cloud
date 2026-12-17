# Frontend: Flutter app

The Meu Cloud app for **Android, iOS and Web**, from a single codebase. The web build is
served by the backend itself (see the [main README](../README.md)).

## Run and build

```powershell
cd C:\dev\meu-cloud\frontend
flutter pub get

flutter run                                        # connected phone or emulator
flutter build apk --release                        # Android APK
flutter build web --release --no-web-resources-cdn # website (the backend serves build/web)
```

On mobile, the server address is entered on the login screen and saved. To pin it at
build time (hiding the field on login):
`flutter run --dart-define=API_URL=http://<address>:3000`. On the web, the app always uses the
server that served the page.

## Structure

```
lib/
├── main.dart                 startup: server address, session, login ↔ files
├── core/
│   ├── api/                  ApiClient (Dio), ApiException, ServerSettings (server address)
│   ├── format/               sizes, speeds, time remaining (TransferStats)
│   ├── errors/               friendlyError (user-facing message; technical detail only in the log)
│   │                         and installErrorHandlers (uncaught errors, at startup)
│   ├── ui/                   ActionLock (per-action lock: nothing runs twice) and DraftGuard
│   │                         ("Back" asks before discarding a filled-in form)
│   └── platform/             browser-only code (download, localStorage, folder picker,
│                             drag-and-drop) behind conditional imports; local_files.dart holds the
│                             browser-independent part (tested on the VM);
│                             android_folders.dart: "Upload folder" on Android (channel to
│                             MainActivity.kt, system folder picker / SAF)
├── l10n/                     languages: app_pt.arb and app_en.arb (strings), l10n.dart (context.l10n,
│                             `strings` for code without a screen, device language by default),
│                             saved choice and picker; app_localizations*.dart are generated
├── theme/                    light and dark themes (Material 3 from a seed color),
│                             app_colors.dart (the only place with colors: context.appColors),
│                             saved choice (ThemeSettings) and picker (ThemePicker),
│                             screen transitions (in the theme) and fade_switch.dart (FadeSwitch and
│                             FadeFutureBuilder: loading → content without jumps)
└── features/
    ├── analysis/             "Storage analysis": by type, folders, largest, oldest and duplicates
    ├── auth/                 login, password recovery, session (saved token), "My account" (delete account)
    ├── backup/               automatic photo backup (Android): gallery (photo_manager),
    │                         BackupRunner (one pass: finds what's missing, uploads, resumes),
    │                         state in files shared with the background process (with a lock),
    │                         WorkManager scheduling, the "Photo backup" screen and the
    │                         BackupIndicator (photos pending upload, in the file list bar)
    ├── onboarding/           welcome tutorial (OnboardingScreen, 4-5 swipeable pages) and
    │                         OnboardingSettings (already seen on this device; like the theme)
    ├── home/                 "More" tab (MoreScreen: Sharing, Tools, Account). The main
    │                         navigation (Files · Photos · Recent · More; bottom bar on mobile,
    │                         side rail from 600 px) lives in FilesScreen, which links to everything
    ├── files/                Explorer-style list (and search, also within files): views, sorting, thumbnails, selection,
    │                         search, rename, copy/cut/paste, download,
    │                         viewer that swipes between photos, videos and PDFs (zoom, arrows); ResumableUploader (chunked
    │                         uploads that resume after network failures)
    ├── external/             "Disk folders" (admin): pick the folder on disk and who can see it
    ├── favorites/            favorites (star) and the "Recent and favorites" screen
    ├── links/                public links: "Share link" (expiry, password), "My links"
    │                         and the public page /s/<token> (opens without login, on the web)
    ├── gamedisk/             "Game disk" (admin): iSCSI with CHAP for the gaming PC
    ├── disks/                "Disks and redundancy" (admin): physical disks, pools, create
    ├── access/               "Remote access" (admin): Tailscale, public domain, HTTPS
    ├── server_backup/        "Off-site backup" (admin): destinations, progress, browse and restore
    ├── health/               "Disk health" (admin): alerts, disks, ZFS pools and space
    ├── network/              "Network" (admin): real-time traffic and speed tests
    ├── photos/               "Photos": monthly timeline and map (flutter_map + OpenStreetMap)
    ├── requests/             file requests: create, "My requests" and the public page /r/<token>
    ├── setup/                setup wizard (server code → disk → administrator)
    ├── shares/               share folders with cloud users ("Share with people") and the
    │                         "Shared with me" tab (FilesRepository.forShare adds ?share= to requests)
    ├── vault/                in-app encrypted vault (vault_crypto.dart: chunked PBKDF2 + AES-256-GCM)
    ├── versions/             file "Versions": view and restore previous ones
    ├── storage/              Storage screen and quotas (admin)
    └── trash/                Trash: restore, delete permanently, empty
test/
├── core/ and features/       unit and widget tests (mirror lib/)
└── helpers/                  fakes: FakeApiClient, FakeTokenStorage, FakeFilePicker, ...
```

Every feature follows the same pattern: **screen → repository → `ApiClient`**. Screens never
make HTTP requests directly, which lets them be tested with a `FakeApiClient`.

## Rules

- **No hard-coded text**: screens use the string key (`context.l10n.cancel`) and code
  without a `BuildContext` uses `strings.cancel`. New strings go into `lib/l10n/app_pt.arb` **and**
  `app_en.arb` (the `test/l10n` test fails if any is missing). To add a language: copy
  `app_en.arb` to `app_<code>.arb` and translate it; the rest is generated (`flutter gen-l10n`).

- **No colors in screen code**: screens use the theme (`Theme.of(context).colorScheme`) or
  `context.appColors`; new colors go into `lib/theme/app_colors.dart`, with light and dark
  versions.
- **No raw errors on screen**: show `friendlyError(e)` (the server message, or a simple
  sentence; the technical detail goes to the log), never `'$e'`.
- **Actions that talk to the server** use `runLocked` (the `ActionLock` mixin): a second tap
  while the first is running is ignored, and the button can be disabled with `isRunning`.
- **Dialogs with fields** use `scrollable: true` (the keyboard never covers the field or button), and
  full-screen forms sit inside a `DraftGuard`.
- **Destructive actions** (delete, revoke, remove) go at the end of menus, separated and in
  red, and their confirm button uses `destructiveButtonStyle(context)`.
- The app talks **only** to the backend HTTP API (see [docs/api.md](../docs/api.md)).
  It doesn't decide permissions: it trusts the server's responses.
- Errors are handled by the `error.code` field (see [docs/errors.md](../docs/errors.md)). The
  server's message, in the app's language, is shown to the user.
- Session: on mobile, the token is stored encrypted (Keystore/Keychain). On the web it lives in
  `localStorage`, because WebCrypto only exists over HTTPS or on localhost.

## Background photo backup (Android)

- Android's WorkManager wakes the app roughly every 30 minutes (Wi-Fi only, or any network
  if the user allows it, and battery not low). It runs in a separate Dart isolate with nothing
  from the app in memory: it reads options, state and the token from disk.
- The open app and the background task share the files in `photo_backup/` (the app folder). A
  lock (`lock`, created exclusively, with a heartbeat) ensures only one runs the backup at a
  time; a lock with no heartbeat for 2 minutes belongs to a dead process and is taken over.
- Each background pass is capped at 8 minutes (Android allows ~10). Each upload's id is saved
  before its bytes are sent, so the next pass resumes the upload instead of starting over.
- Permissions in `android/app/src/main/AndroidManifest.xml`: `READ_MEDIA_IMAGES`/`VIDEO`
  (Android 13+), `READ_MEDIA_VISUAL_USER_SELECTED` (partial access, Android 14+),
  `ACCESS_MEDIA_LOCATION` (without it, Android strips GPS from photos), `INTERNET` and
  `usesCleartextTraffic` (the server speaks HTTP inside the Tailscale network, which is already encrypted).

## Quality

```powershell
flutter analyze   # no warnings
flutter test      # unit and widget tests (on the VM)

# Browser-only code (files marked with @TestOn('browser')).
# It doesn't use Flutter, so it runs with the Dart test runner, in Chrome:
dart test -p chrome test/core/platform/browser_files_web_test.dart
```

Or, from the repository root, `scripts/check.sh`, which checks the backend and frontend in
parallel (including the browser tests).

## Main dependencies

| Package | Purpose |
| --- | --- |
| `dio` | HTTP requests with progress (upload/download) |
| `flutter_secure_storage` | Storing the token encrypted on mobile |
| `file_picker` | Picking files to upload and "Save as" |
| `video_player` | Video player |
| `pdfrx` | In-app PDFs (Android and web; on the web it uses PDFium in WebAssembly) |
| `web` | Browser APIs (download, localStorage, folder picker, drag-and-drop) in the web build |
| `photo_manager` | Photo backup: albums and original files from the Android gallery |
| `workmanager` | Background photo backup (Android WorkManager) |
| `connectivity_plus` | Detecting Wi-Fi vs. mobile data (Wi-Fi-only backup) |
| `path_provider` | App folder where the backup stores options and state |
| `test` (dev) | Tests for browser-only code (`dart test -p chrome`) |
