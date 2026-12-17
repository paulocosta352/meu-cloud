import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:material_ui/material_ui.dart';

import 'core/api/api_client.dart';
import 'core/api/api_exception.dart';
import 'core/api/server_settings.dart';
import 'core/platform/browser_download.dart';
import 'features/auth/auth_repository.dart';
import 'features/auth/login_screen.dart';
import 'features/auth/token_storage.dart';
import 'features/invites/invites_repository.dart';
import 'features/backup/backup_store.dart';
import 'features/backup/backup_worker.dart';
import 'features/backup/media_library.dart';
import 'features/backup/photo_backup.dart';
import 'features/files/files_repository.dart';
import 'features/files/files_screen.dart';
import 'features/links/links_repository.dart';
import 'features/links/public_share_screen.dart';
import 'features/requests/requests_repository.dart';
import 'features/vault/vault_repository.dart';
import 'features/network/network_repository.dart';
import 'features/health/health_repository.dart';
import 'features/updates/updates_repository.dart';
import 'features/server_backup/server_backup_repository.dart';
import 'features/access/access_repository.dart';
import 'features/disks/disks_repository.dart';
import 'features/gamedisk/gamedisk_repository.dart';
import 'features/requests/requests_screens.dart';
import 'features/setup/setup_repository.dart';
import 'features/setup/setup_screen.dart';
import 'features/shares/shares_repository.dart';
import 'features/external/external_repository.dart';
import 'features/favorites/favorites_repository.dart';
import 'features/storage/storage_repository.dart';
import 'features/trash/trash_repository.dart';
import 'l10n/l10n.dart';
import 'l10n/language_settings.dart';
import 'theme/app_theme.dart';
import 'theme/theme_settings.dart';
import 'core/errors/friendly_error.dart';
import 'features/auth/account_export.dart';
import 'features/legal/legal.dart';
import 'features/onboarding/onboarding_screen.dart';
import 'features/onboarding/onboarding_settings.dart';

/// Initial server address (override with --dart-define=API_URL=...).
/// Mobile: defaults to the server's fixed IP on the private Tailscale network;
/// the user can change it on the login screen (it is saved).
/// Browser: the server that served the page (site and API share the same origin).
const _apiUrlOverride = String.fromEnvironment('API_URL');
const _mobileDefaultApiUrl = 'http://100.116.60.28:3000';

String get apiUrl {
  if (_apiUrlOverride.isNotEmpty) return _apiUrlOverride;
  return kIsWeb ? Uri.base.origin : _mobileDefaultApiUrl;
}

/// App translations (including Material) and the available languages.
const _localizationsDelegates = appLocalizationsDelegates;
const _supportedLocales = AppLocalizations.supportedLocales;

/// Applies the chosen (or device) language to strings outside screens and to
/// server error messages.
Locale _applyLocale(ApiClient api, String? chosen, List<Locale>? device) {
  final locale = resolveLocale(chosen, device);
  strings = lookupAppLocalizations(locale);
  api.language = locale.languageCode;
  return locale;
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  installErrorHandlers();
  final api = ApiClient(baseUrl: apiUrl);
  final language = LanguageSettings(LanguageStorage());
  final theme = ThemeSettings(ThemeStorage());
  final onboarding = OnboardingSettings(OnboardingStorage());
  await Future.wait([
    language.load(),
    theme.load(),
    onboarding.load(),
  ]); // independent: run concurrently
  _applyLocale(
    api,
    language.value,
    WidgetsBinding.instance.platformDispatcher.locales,
  );

  // Public link (web): /s/<token> opens the link page, no login.
  final shared = kIsWeb
      ? RegExp(r'^/s/([\w.-]+)$').firstMatch(Uri.base.path)
      : null;
  // File request (web): /r/<token> opens the upload page, no login.
  final requested = kIsWeb
      ? RegExp(r'^/r/([\w.-]+)$').firstMatch(Uri.base.path)
      : null;
  if (requested != null) {
    runApp(
      MaterialApp(
        onGenerateTitle: (context) => context.l10n.appTitle,
        theme: buildLightTheme(),
        darkTheme: buildDarkTheme(),
        localizationsDelegates: _localizationsDelegates,
        supportedLocales: _supportedLocales,
        localeListResolutionCallback: (device, _) =>
            _applyLocale(api, null, device),
        home: PublicRequestScreen(
          client: PublicRequestClient(api, requested.group(1)!),
        ),
      ),
    );
    return;
  }
  if (shared != null) {
    runApp(
      MaterialApp(
        onGenerateTitle: (context) => context.l10n.appTitle,
        theme: buildLightTheme(),
        darkTheme: buildDarkTheme(),
        localizationsDelegates: _localizationsDelegates,
        supportedLocales: _supportedLocales,
        localeListResolutionCallback: (device, _) =>
            _applyLocale(api, null, device),
        home: PublicShareScreen(
          client: PublicLinkClient(api, shared.group(1)!),
          onDownload: startBrowserDownload,
        ),
      ),
    );
    return;
  }
  ServerSettings? server;
  if (!kIsWeb && _apiUrlOverride.isEmpty) {
    server = ServerSettings(api, ServerStorage());
    await server.load();
  }
  final auth = AuthRepository(api, TokenStorage());
  final files = FilesRepository(api);
  final storage = StorageRepository(api);
  final trash = TrashRepository(api);
  final links = LinksRepository(api);
  final shares = SharesRepository(api);
  final favorites = FavoritesRepository(api);
  // Automatic photo backup: Android only (no gallery on the web).
  PhotoBackup? backup;
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    backup = PhotoBackup(
      api: api,
      store: FileBackupStore(await backupDirectory()),
      library: PhotoManagerLibrary(),
      network: ConnectivityNetworkInfo(),
      scheduler: WorkmanagerBackupScheduler(),
    );
  }
  runApp(
    MeuCloudApp(
      api: api,
      setup: SetupRepository(api),
      language: language,
      theme: theme,
      onboarding: onboarding,
      auth: auth,
      files: files,
      storage: storage,
      trash: trash,
      server: server,
      backup: backup,
      links: links,
      shares: shares,
      favorites: favorites,
    ),
  );
}

class MeuCloudApp extends StatefulWidget {
  const MeuCloudApp({
    super.key,
    required this.api,
    required this.auth,
    this.setup,
    this.language,
    this.theme,
    this.onboarding,
    required this.files,
    this.storage,
    this.trash,
    this.server,
    this.backup,
    this.links,
    this.shares,
    this.favorites,
  });

  final ApiClient api;
  final AuthRepository auth;

  /// Setup wizard (server not configured yet). `null` in tests.
  final SetupRepository? setup;
  final FilesRepository files;

  /// Language chosen in "My account" (null in tests: the device language).
  final LanguageSettings? language;

  /// Theme chosen in "My account" (null in tests: the device theme).
  final ThemeSettings? theme;

  /// Whether the welcome tutorial was seen on this device (null in tests: not shown).
  final OnboardingSettings? onboarding;
  final StorageRepository? storage;
  final TrashRepository? trash;

  /// `null` on the web (the server is the one that served the page).
  final ServerSettings? server;

  /// `null` on the web and in tests.
  final PhotoBackup? backup;
  final LinksRepository? links;
  final SharesRepository? shares;
  final FavoritesRepository? favorites;

  @override
  State<MeuCloudApp> createState() => _MeuCloudAppState();
}

class _MeuCloudAppState extends State<MeuCloudApp> {
  /// The vault (the key only exists in memory while it is unlocked).
  late final _vault = VaultRepository(widget.api);

  /// Without [MeuCloudApp.language] (tests): always the device language.
  final _deviceLanguage = ValueNotifier<String?>(null);
  final _deviceTheme = ThemeSettings();
  User? _user;
  bool _restoring = true;

  /// The server isn't configured yet: show the setup wizard.
  SetupStatus? _setup;
  AppLifecycleListener? _lifecycle;

  @override
  void initState() {
    super.initState();
    _start();
    // When returning to the app, the backup runs a pass (new photos upload right away).
    if (widget.backup != null) {
      _lifecycle = AppLifecycleListener(onResume: widget.backup!.resumed);
    }
  }

  /// First: is the server configured? Then: is there a saved session?
  Future<void> _start() async {
    // Both server queries run concurrently (one round trip instead of
    // two); the session is only used if the server doesn't need the wizard.
    final session = widget.auth.restoreSession();
    if (await _checkSetup()) {
      session.ignore();
      setState(() => _restoring = false);
      return;
    }
    session.then((user) {
      setState(() {
        _user = user;
        _restoring = false;
      });
      if (user != null) {
        widget.backup?.start(user);
        _loadPublicUrl();
      }
    });
  }

  /// Asks the server whether it needs the setup wizard; if so, shows it. With no network or an
  /// older server, proceeds to login as usual.
  Future<bool> _checkSetup() async {
    final setup = widget.setup;
    if (setup == null) return false;
    try {
      final status = await setup.status();
      if (status == null) return false;
      if (mounted) setState(() => _setup = status);
      return true;
    } on ApiException {
      return false;
    }
  }

  void _setupDone(User? user) {
    setState(() => _setup = null);
    if (user != null) _loggedIn(user);
  }

  @override
  void dispose() {
    _lifecycle?.dispose();
    super.dispose();
  }

  void _loggedIn(User user) {
    setState(() => _user = user);
    widget.backup?.start(user);
    _loadPublicUrl();
  }

  /// The server's public address, for shared links (without it, the current one is used).
  Future<void> _loadPublicUrl() async {
    try {
      final data = await widget.api.get('/access/public-url');
      widget.api.publicBaseUrl = data['publicUrl'] as String?;
    } on ApiException {
      widget.api.publicBaseUrl = null;
    }
  }

  Future<void> _logout() async {
    _vault.lock();
    await widget.backup?.stop();
    await widget.auth.logout();
    setState(() => _user = null);
  }

  /// Deletes the account on the server; on success, logs out as with "Sign out".
  Future<void> _deleteAccount(String password) async {
    await widget.auth.deleteAccount(password);
    await _logout();
  }

  /// The screen to show now. Called INSIDE the ListenableBuilder so that, when
  /// the tutorial is marked as seen, the app moves straight to the files.
  Widget _currentScreen() {
    final Widget screen;
    if (_restoring) {
      screen = const Scaffold(body: Center(child: CircularProgressIndicator()));
    } else if (_setup != null) {
      screen = SetupScreen(
        setup: widget.setup!,
        auth: widget.auth,
        status: _setup!,
        onDone: _setupDone,
      );
    } else if (_user == null) {
      screen = LoginScreen(
        auth: widget.auth,
        server: widget.server,
        language: widget.language,
        onLoggedIn: _loggedIn,
        onServerReady: _checkSetup,
      );
    } else if (!_user!.legalAccepted) {
      // Older account or new Terms: accept before continuing.
      screen = LegalGateScreen(
        load: widget.auth.legalText,
        onAccept: () async {
          final user = await widget.auth.acceptLegal();
          if (mounted) setState(() => _user = user);
        },
        onLogout: _logout,
      );
    } else if (widget.onboarding?.value == false) {
      // First time on this device: the tutorial before the file list.
      screen = OnboardingScreen(
        isAdmin: _user!.isAdmin,
        photoBackup: widget.backup != null,
        onDone: widget.onboarding!.markSeen,
        language: widget.language,
      );
    } else {
      screen = FilesScreen(
        files: widget.files,
        storage: widget.storage,
        trash: widget.trash,
        backup: widget.backup,
        links: widget.links,
        shares: widget.shares,
        favorites: widget.favorites,
        user: _user!,
        onLogout: _logout,
        onDeleteAccount: _deleteAccount,
        language: widget.language,
        theme: widget.theme,
        external: ExternalRepository(widget.api),
        requests: FileRequestsRepository(widget.api),
        vault: _vault,
        network: NetworkRepository(widget.api),
        health: HealthRepository(widget.api),
        updates: UpdatesRepository(widget.api),
        serverBackup: ServerBackupRepository(widget.api),
        access: AccessRepository(widget.api),
        disks: DisksRepository(widget.api),
        games: GameDiskRepository(widget.api),
        invites: InvitesRepository(widget.api),
        onChangePassword: widget.auth.changePassword,
        onChangeEmail: widget.auth.changeEmail,
        legal: widget.auth.legalText,
        onExport: (context) => exportAccount(context, widget.api),
        onLogoutOthers: widget.auth.logoutOthers,
      );
    }

    return screen;
  }

  @override
  Widget build(BuildContext context) {
    // Switches language without restarting: the app rebuilds with the new one.
    // ... and theme, also without restarting.
    final language = widget.language ?? _deviceLanguage;
    return ListenableBuilder(
      listenable: Listenable.merge([
        language,
        widget.theme ?? _deviceTheme,
        ?widget.onboarding,
      ]),
      builder: (context, _) => _app(language.value, _currentScreen()),
    );
  }

  Widget _app(String? chosen, Widget screen) => MaterialApp(
    onGenerateTitle: (context) => context.l10n.appTitle,
    theme: buildLightTheme(),
    darkTheme: buildDarkTheme(),
    themeMode: (widget.theme ?? _deviceTheme).value,
    localizationsDelegates: _localizationsDelegates,
    supportedLocales: _supportedLocales,
    // Chosen in "My account" or, by default, the device setting.
    locale: chosen == null ? null : Locale(chosen),
    localeListResolutionCallback: (preferred, _) =>
        _applyLocale(widget.api, null, preferred),
    home: screen,
  );
}
