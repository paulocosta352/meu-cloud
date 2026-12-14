// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'Meu Cloud';

  @override
  String get cancel => 'Cancel';

  @override
  String get discardTitle => 'Discard what you entered?';

  @override
  String get discardBody =>
      'If you leave now, you lose what you filled in on this form.';

  @override
  String get keepEditing => 'Keep editing';

  @override
  String get discard => 'Discard';

  @override
  String get close => 'Close';

  @override
  String get ok => 'OK';

  @override
  String get password => 'Password';

  @override
  String get required => 'Required';

  @override
  String get loadError => 'Couldn\'t load';

  @override
  String get download => 'Download';

  @override
  String get spacePersonal => 'Personal';

  @override
  String get spaceShared => 'Shared';

  @override
  String get decimalSeparator => '.';

  @override
  String durationDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count days',
      one: '1 day',
    );
    return '$_temp0';
  }

  @override
  String durationHours(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count hours',
      one: '1 hour',
    );
    return '$_temp0';
  }

  @override
  String get errorUnexpectedResponse => 'Unexpected response from the server';

  @override
  String get errorUnknown => 'Unknown error';

  @override
  String get errorUnexpected => 'Something went wrong. Please try again.';

  @override
  String get errorNetwork =>
      'Couldn\'t reach the server. Check your connection.';

  @override
  String get errorFileShorter =>
      'The file ended sooner than expected (did it change meanwhile?)';

  @override
  String errorReadFile(String name) {
    return 'Couldn\'t read \"$name\"';
  }

  @override
  String get errorReadFolder => 'Couldn\'t read a folder\'s contents';

  @override
  String get sortName => 'Name';

  @override
  String get sortModified => 'Date modified';

  @override
  String get sortSize => 'Size';

  @override
  String get sortType => 'Type';

  @override
  String get viewDetails => 'Details';

  @override
  String get viewList => 'List';

  @override
  String get viewMediumIcons => 'Medium icons';

  @override
  String get viewLargeIcons => 'Large icons';

  @override
  String get linkNoExpiry => 'Never';

  @override
  String get language => 'Language';

  @override
  String get languageDevice => 'Same as device';

  @override
  String get theme => 'Theme';

  @override
  String get themeDevice => 'Same as device';

  @override
  String get themeLight => 'Light';

  @override
  String get themeDark => 'Dark';

  @override
  String get loginServerError => 'Couldn\'t connect to the server';

  @override
  String loginFailed(String error) {
    return 'Couldn\'t sign in ($error)';
  }

  @override
  String get loginServer => 'Server';

  @override
  String get loginServerHint => 'e.g. 100.116.60.28:3000';

  @override
  String get loginServerInvalid => 'Invalid address';

  @override
  String get loginUsername => 'Username';

  @override
  String get passwordHide => 'Hide password';

  @override
  String get passwordShow => 'Show password';

  @override
  String get loginSubmit => 'Sign in';

  @override
  String get loginForgot => 'I forgot my password';

  @override
  String get forgotTitle => 'Reset password';

  @override
  String get forgotCodeSent =>
      'If the account exists and has an email, we sent a 6-digit code. Enter it below with your new password.';

  @override
  String get forgotIntro =>
      'Enter your username or email. We\'ll send a code to the account\'s email.';

  @override
  String get forgotLogin => 'Username or email';

  @override
  String get forgotCode => 'Code (6 digits)';

  @override
  String get forgotCodeInvalid => 'The code has 6 digits';

  @override
  String get forgotNewPassword => 'New password';

  @override
  String get passwordMinLength => 'At least 8 characters';

  @override
  String get forgotRepeat => 'Repeat new password';

  @override
  String get forgotMismatch => 'The passwords don\'t match';

  @override
  String get forgotSave => 'Save new password';

  @override
  String get forgotSend => 'Send code';

  @override
  String get forgotResend => 'Didn\'t get it — send another code';

  @override
  String get accountTitle => 'My account';

  @override
  String get roleAdmin => 'Administrator';

  @override
  String get roleUser => 'User';

  @override
  String get accountDeleteSection => 'Delete account';

  @override
  String get accountDeleteExplain =>
      'Permanently deletes your account and your personal files, including the Trash, favourites, links and the folders you shared. What you put in the shared space stays, because it belongs to everyone. This can\'t be undone.';

  @override
  String get accountDelete => 'Delete account';

  @override
  String get accountTypePassword => 'Type your password';

  @override
  String get accountDeleteConfirm => 'Delete your account for good?';

  @override
  String get accountDeleteConfirmText => 'To confirm, type your password.';

  @override
  String get quickAccessTitle => 'Quick access';

  @override
  String get quickRecent => 'Recent';

  @override
  String get quickFavorites => 'Favourites';

  @override
  String get quickNoFiles => 'No files yet.';

  @override
  String get quickNoFavorites =>
      'You have no favourites yet. In the menu of a file or folder, use \"Add to favourites\".';

  @override
  String get linkCopied => 'Link copied';

  @override
  String get linkRevokeTitle => 'Revoke link?';

  @override
  String get linkRevoke => 'Revoke';

  @override
  String get linkRevoked => 'Link revoked';

  @override
  String get myLinksTitle => 'My links';

  @override
  String get linkCopy => 'Copy link';

  @override
  String get linkNoEnd => 'no expiry';

  @override
  String get linkExpired => 'expired';

  @override
  String get linkWithPassword => 'with password';

  @override
  String linkRevokeText(String name) {
    return 'Anyone with the link to \"$name\" will no longer be able to open it.';
  }

  @override
  String linkExpiresOn(String date) {
    return 'expires on $date';
  }

  @override
  String get myLinksEmpty =>
      'You haven\'t created any links yet. On a file or folder, use \"Share link\".';

  @override
  String get linkCreate => 'Create link';

  @override
  String get linkWhoCanSee =>
      'Anyone with the link can view and download, without an account.';

  @override
  String get linkValidity => 'Expires';

  @override
  String get linkPasswordOptional => 'Password (optional)';

  @override
  String get linkPasswordHelp =>
      'If you set one, whoever opens the link has to type it.';

  @override
  String get linkNeverExpires => 'Doesn\'t expire.';

  @override
  String get linkProtected => 'Password protected.';

  @override
  String shareTitle(String name) {
    return 'Share \"$name\"';
  }

  @override
  String linkExpiresIn(String time) {
    return 'Expires in $time.';
  }

  @override
  String get linkReachNote =>
      'It only works for people who can reach the server (today: through Tailscale or the home network). You can revoke it in \"My links\".';

  @override
  String get folderUp => 'Up one folder';

  @override
  String get folderEmpty => 'Empty folder';

  @override
  String get linkNeedsPassword => 'This link is password protected.';

  @override
  String get linkOpen => 'Open';

  @override
  String get shareUsername => 'Username';

  @override
  String get shareAction => 'Share';

  @override
  String get shareCanEdit => 'Can edit';

  @override
  String get shareCanEditHelp =>
      'Upload, rename and delete. Off: view and download only.';

  @override
  String get shareWithAccess => 'With access';

  @override
  String get shareNobody => 'Nobody yet.';

  @override
  String get shareViewOnly => 'View only';

  @override
  String shareRemoveAccess(String user) {
    return 'Remove access for $user';
  }

  @override
  String get storageCloudQuota => 'Cloud quota';

  @override
  String get storageTitle => 'Storage';

  @override
  String get refresh => 'Refresh';

  @override
  String get storageLocal => 'Location';

  @override
  String get storageServerFolder => 'Folder on the server';

  @override
  String get storageServerDisk => 'Server disk';

  @override
  String get storageOthers => 'Other';

  @override
  String get storageFree => 'Free';

  @override
  String get storageTotal => 'Total';

  @override
  String get storageEditCloudQuota => 'Change cloud quota';

  @override
  String get storageFiles => 'Files';

  @override
  String get storagePersonalSpaces => 'Personal spaces';

  @override
  String get storageSharedSpace => 'Shared space';

  @override
  String get storageUsers => 'Users';

  @override
  String get storageMySpace => 'My space';

  @override
  String get storagePerUser => 'Per user';

  @override
  String get storageUsed => 'Used';

  @override
  String get storageQuotaInvalid => 'Enter a value in GB greater than 0';

  @override
  String get storageLimit => 'Limit';

  @override
  String get storageNoLimit => 'No limit';

  @override
  String get save => 'Save';

  @override
  String get storageStatus => 'Status';

  @override
  String get storageAvailable => 'Available';

  @override
  String storageUserQuota(String user) {
    return '$user\'s quota';
  }

  @override
  String storageEditUserQuota(String user) {
    return 'Change $user\'s quota';
  }

  @override
  String storageFileCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files',
      one: '1 file',
    );
    return '$_temp0';
  }

  @override
  String storageUpdatedAt(String time) {
    return 'Updated at $time';
  }

  @override
  String storageUsedNoLimit(String used) {
    return '$used · no limit';
  }

  @override
  String storageUsedOf(String used, String total, int percent) {
    return '$used of $total ($percent%)';
  }

  @override
  String get trashDeleteForever => 'Delete forever';

  @override
  String get trashDeleteConfirm => 'Delete forever?';

  @override
  String get trashEmptyConfirm => 'Empty the Trash?';

  @override
  String get trashEmptyText =>
      'Everything in the Trash will be deleted from the server. This can\'t be undone.';

  @override
  String get trashEmptied => 'Trash emptied';

  @override
  String get trashIsEmpty => 'The Trash is empty';

  @override
  String get trashRoot => 'root';

  @override
  String get deselectAll => 'Deselect all';

  @override
  String get selectAll => 'Select all';

  @override
  String get trashRestore => 'Restore';

  @override
  String get trashEmpty => 'Empty the Trash';

  @override
  String get trashAutoDeleteUnknown =>
      'Items are deleted forever automatically after a while.';

  @override
  String trashRestored(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items restored',
      one: '1 item restored',
    );
    return '$_temp0';
  }

  @override
  String trashDeleteText(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count items will be deleted from the server. This can\'t be undone.',
      one: '1 item will be deleted from the server. This can\'t be undone.',
    );
    return '$_temp0';
  }

  @override
  String trashDeleted(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items deleted forever',
      one: '1 item deleted forever',
    );
    return '$_temp0';
  }

  @override
  String trashAutoDelete(String time) {
    return 'Items are deleted forever automatically $time after going to the Trash.';
  }

  @override
  String trashItemDetails(String details, String where, String time) {
    return '$details · was in $where\nDeleted forever in $time';
  }

  @override
  String selectedCount(int count) {
    return '$count selected';
  }

  @override
  String trashTitle(String space) {
    return 'Trash ($space)';
  }

  @override
  String get spacePersonalLower => 'personal';

  @override
  String get spaceSharedLower => 'shared';

  @override
  String get previous => 'Previous';

  @override
  String get next => 'Next';

  @override
  String get viewerCantOpen => 'Couldn\'t open this file';

  @override
  String get viewerCantOpenImage => 'Couldn\'t open the image';

  @override
  String get viewerWatchVideo => 'Watch video';

  @override
  String viewerPosition(int index, int total) {
    return '$index of $total';
  }

  @override
  String get videoCantPlay => 'Couldn\'t play the video';

  @override
  String get videoPause => 'Pause';

  @override
  String get videoPlay => 'Play';

  @override
  String get backupNoAccessSnack =>
      'Without access to your photos, backup can\'t be turned on.';

  @override
  String get settings => 'Settings';

  @override
  String get backupTitle => 'Photo backup';

  @override
  String backupIndicator(int count) {
    return 'Photo backup: $count left';
  }

  @override
  String get backupAuto => 'Automatic backup';

  @override
  String get backupAppNoAccess => 'The app doesn\'t have access to your photos';

  @override
  String get backupGrantAccess => 'Allow access';

  @override
  String get backupLimited => 'Access to some photos only';

  @override
  String get backupLimitedHelp =>
      'Only the photos you picked when allowing access are backed up.';

  @override
  String get backupOptions => 'Options';

  @override
  String get backupIncludeVideos => 'Include videos';

  @override
  String get backupMobileData => 'Use mobile data';

  @override
  String get backupMobileDataHelp => 'Off: uploads only on Wi-Fi.';

  @override
  String get backupAlbums => 'Albums to back up';

  @override
  String get backupNoAlbums => 'No albums found.';

  @override
  String get backupRunNow => 'Back up now';

  @override
  String get backupNoAccess => 'No access to photos';

  @override
  String get backupSessionExpired => 'Session expired';

  @override
  String get backupStoppedError => 'Backup stopped with an error';

  @override
  String get backupNeverRan => 'Hasn\'t run yet';

  @override
  String get backupAllCopied => 'Everything backed up';

  @override
  String get agoNow => 'just now';

  @override
  String backupAutoHelp(String folder) {
    return 'Copies the photos and videos on the phone to \"$folder\", by year and month.';
  }

  @override
  String get backupBackgroundNote =>
      'With the app closed, Android backs up roughly every 30 minutes, when there is network and enough battery. Opening the app runs a pass straight away. If an upload stops halfway, it continues where it left off.';

  @override
  String backupAlbumCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items',
      one: '1 item',
    );
    return '$_temp0';
  }

  @override
  String backupCurrentProgress(String name, String sent, String size) {
    return '$name · $sent of $size';
  }

  @override
  String backupLastCheck(String when) {
    return 'Last check: $when';
  }

  @override
  String backupNotCopied(int count) {
    return 'Not backed up ($count):';
  }

  @override
  String backupCopying(int current, int total) {
    return 'Backing up $current of $total';
  }

  @override
  String backupWaitingWifi(String pending) {
    return 'Waiting for Wi-Fi$pending';
  }

  @override
  String backupNoServer(String pending) {
    return 'No connection to the server$pending';
  }

  @override
  String backupRemaining(int count) {
    return '$count left — continues on the next pass';
  }

  @override
  String backupPending(int count) {
    return ' ($count to back up)';
  }

  @override
  String agoMinutes(int count) {
    return '$count min ago';
  }

  @override
  String agoHours(int count) {
    return '$count h ago';
  }

  @override
  String agoDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count days ago',
      one: '1 day ago',
    );
    return '$_temp0';
  }

  @override
  String backupUnexpected(String error) {
    return 'Unexpected error: $error';
  }

  @override
  String get backupOtherAccount =>
      'The app has another account signed in. Turn backup on again.';

  @override
  String get backupNoAccessDot =>
      'The app doesn\'t have access to your photos.';

  @override
  String backupGone(String name) {
    return '$name (no longer on the phone)';
  }

  @override
  String backupFileError(String name, String error) {
    return '$name ($error)';
  }

  @override
  String backupCantRead(String name, String error) {
    return '$name (couldn\'t read: $error)';
  }

  @override
  String get backupSessionExpiredLong =>
      'Your session expired. Sign in to the app again.';

  @override
  String get backupNoServerLong =>
      'No connection to the server. Try again later.';

  @override
  String get leaveFolderTitle => 'Leave folder?';

  @override
  String get leave => 'Leave';

  @override
  String get uploadBusy =>
      'There\'s already an upload in progress. Wait for it to finish.';

  @override
  String get downloadZip => 'Download as ZIP';

  @override
  String get favoriteRemove => 'Remove from favourites';

  @override
  String get favoriteAdd => 'Add to favourites';

  @override
  String get shareWithPeople => 'Share with people';

  @override
  String get shareLink => 'Share link';

  @override
  String get rename => 'Rename';

  @override
  String get copy => 'Copy';

  @override
  String get cut => 'Cut (move)';

  @override
  String get select => 'Select';

  @override
  String get zipTooBig =>
      'ZIP too large to save on the phone (max. 300 MB, for now).';

  @override
  String get fileTooBig =>
      'File too large to save on the phone (max. 300 MB, for now).';

  @override
  String get deleteConfirm => 'Delete?';

  @override
  String get deleteGoesToTrash =>
      'It goes to the Trash, where you can restore it.';

  @override
  String get delete => 'Delete';

  @override
  String get viewTrash => 'View Trash';

  @override
  String get uploading => 'Uploading';

  @override
  String get downloading => 'Downloading';

  @override
  String get downloadZipShort => 'Download (ZIP)';

  @override
  String get deleteSelected => 'Delete selected';

  @override
  String get sort => 'Sort';

  @override
  String get ascending => 'Ascending';

  @override
  String get descending => 'Descending';

  @override
  String get view => 'View';

  @override
  String get newFolder => 'New folder';

  @override
  String get uploadFolder => 'Upload folder';

  @override
  String get search => 'Search';

  @override
  String get recentAndFavorites => 'Recent and favourites';

  @override
  String get moreOptions => 'More options';

  @override
  String get navFiles => 'Files';

  @override
  String get navMore => 'More';

  @override
  String get onboardingSkip => 'Skip';

  @override
  String get onboardingNext => 'Next';

  @override
  String get onboardingStart => 'Get started';

  @override
  String get onboardingHelp => 'How to use Meu Cloud';

  @override
  String onboardingStep(int current, int total) {
    return 'Step $current of $total';
  }

  @override
  String get onboardingWelcomeTitle => 'Welcome to Meu Cloud';

  @override
  String get onboardingWelcomeBody =>
      'Your files live on your own server, at home, not in another company\'s cloud. Reach them from here, your phone or the browser.';

  @override
  String get onboardingFilesTitle => 'Upload and organise';

  @override
  String get onboardingFilesBody =>
      'Tap \"Upload\" to store files and create folders to keep them tidy. At the top you pick the space: Personal (just yours), Shared (everyone in the cloud) or With me (what others shared with you).';

  @override
  String get onboardingPhotosTitle => 'Your photos';

  @override
  String get onboardingPhotosBody =>
      'In the \"Photos\" tab you see your photos and videos by date and on a map, by where they were taken.';

  @override
  String get onboardingPhotosBackup =>
      'On this phone, new photos can go to the cloud on their own: turn it on in More → Photo backup.';

  @override
  String get onboardingShareTitle => 'Share';

  @override
  String get onboardingShareBody =>
      'From a file or folder menu (long press or ⋮): create a link for people without an account, with expiry and password, request files from someone, or share a folder with people in the cloud.';

  @override
  String get onboardingAdminTitle => 'You run the server';

  @override
  String get onboardingAdminBody =>
      'In More → Server settings you see disk space and health, set up the off-site backup and internet access. All from the app.';

  @override
  String get moreSharing => 'Sharing';

  @override
  String get moreTools => 'Tools';

  @override
  String get moreAccount => 'Account';

  @override
  String get trash => 'Trash';

  @override
  String get searchMoreResults =>
      'There are more results. Type more words to narrow the search.';

  @override
  String get cancelSelection => 'Cancel selection';

  @override
  String get closeSearch => 'Close search';

  @override
  String get searchEverywhere => 'Search the whole space';

  @override
  String get clear => 'Clear';

  @override
  String get spaceIncoming => 'Shared with me';

  @override
  String get upload => 'Upload';

  @override
  String get noSharesWithMe => 'Nobody has shared folders with you yet.';

  @override
  String get leaveFolder => 'Leave folder';

  @override
  String get searchHint => 'Type to search this folder and its subfolders';

  @override
  String get dropHint => 'Files and folders (with subfolders)';

  @override
  String get kindFolder => 'Folder';

  @override
  String get kindFile => 'File';

  @override
  String get pasteHere => 'Paste here';

  @override
  String get favorite => 'Favourite';

  @override
  String get moreActions => 'More actions';

  @override
  String get newName => 'New name';

  @override
  String get create => 'Create';

  @override
  String favoriteRemoved(String name) {
    return '\"$name\" removed from favourites';
  }

  @override
  String favoriteAdded(String name) {
    return '\"$name\" added to favourites';
  }

  @override
  String itemsMoved(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items moved',
      one: '1 item moved',
    );
    return '$_temp0';
  }

  @override
  String itemsCopied(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items copied',
      one: '1 item copied',
    );
    return '$_temp0';
  }

  @override
  String leaveFolderText(String name, String owner) {
    return 'You will no longer see \"$name\". $owner can share it again.';
  }

  @override
  String cantReadPicked(String error) {
    return 'Couldn\'t read the chosen files: $error';
  }

  @override
  String cantReadFolder(String error) {
    return 'Couldn\'t read the folder: $error';
  }

  @override
  String cantReadDropped(String error) {
    return 'Couldn\'t read what was dropped: $error';
  }

  @override
  String cantUpload(String error) {
    return 'Couldn\'t upload: $error';
  }

  @override
  String filesUploaded(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files uploaded',
      one: '1 file uploaded',
    );
    return '$_temp0';
  }

  @override
  String emptyFoldersCreated(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count empty folders created',
      one: '1 empty folder created',
    );
    return '$_temp0';
  }

  @override
  String andMore(int count) {
    return ' and $count more';
  }

  @override
  String uploadErrors(int count, String path, String error, String more) {
    return '$count with errors: \"$path\" ($error)$more';
  }

  @override
  String downloadNamed(String name) {
    return 'Download \"$name\"';
  }

  @override
  String deleteNamed(String name) {
    return 'Delete \"$name\"';
  }

  @override
  String savedNamed(String name) {
    return '\"$name\" saved';
  }

  @override
  String folderGoesToTrash(String name) {
    return 'The folder \"$name\" goes to the Trash.';
  }

  @override
  String itemGoesToTrash(String name) {
    return '\"$name\" goes to the Trash.';
  }

  @override
  String itemsGoToTrash(int count) {
    return '$count items go to the Trash.';
  }

  @override
  String folderWillBeDeleted(String name) {
    return 'The folder \"$name\" will be permanently deleted.';
  }

  @override
  String itemWillBeDeleted(String name) {
    return '\"$name\" will be permanently deleted.';
  }

  @override
  String itemsWillBeDeleted(int count) {
    return '$count items will be permanently deleted.';
  }

  @override
  String folderHasItems(String name, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items',
      one: '1 item',
    );
    return 'The folder \"$name\" has $_temp0 inside. Everything in it also goes to the Trash.';
  }

  @override
  String foldersHaveItems(int count, String names) {
    return '$count folders have content ($names). Everything in them also goes to the Trash.';
  }

  @override
  String itemWentToTrash(String name) {
    return '\"$name\" went to the Trash';
  }

  @override
  String itemsWentToTrash(int count) {
    return '$count items went to the Trash';
  }

  @override
  String timeLeft(String time) {
    return '$time left';
  }

  @override
  String logout(String user) {
    return 'Sign out ($user)';
  }

  @override
  String searchIn(String folder) {
    return 'Search in \"$folder\"';
  }

  @override
  String sharedBy(String owner, String access) {
    return 'From $owner · $access';
  }

  @override
  String get accessCanEdit => 'can edit';

  @override
  String get accessViewOnly => 'view only';

  @override
  String noResults(String query) {
    return 'No results for \"$query\"';
  }

  @override
  String dropToUpload(String target) {
    return 'Drop to upload to \"$target\"';
  }

  @override
  String kindFileExt(String ext) {
    return '$ext file';
  }

  @override
  String itemCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items',
      one: '1 item',
    );
    return '$_temp0';
  }

  @override
  String itemsToMove(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items to move',
      one: '1 item to move',
    );
    return '$_temp0';
  }

  @override
  String itemsToCopy(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items to copy',
      one: '1 item to copy',
    );
    return '$_temp0';
  }

  @override
  String inFolder(String folder, String size) {
    return 'In $folder · $size';
  }

  @override
  String get setupTitle => 'Set up Meu Cloud';

  @override
  String setupStep(int current, int total) {
    return 'Step $current of $total';
  }

  @override
  String get setupWelcome => 'Welcome!';

  @override
  String get setupCodeExplain =>
      'This server isn\'t set up yet. To prove you\'re the one in charge, type the server code. It appears in the server window or, if you installed it, it\'s in the setup-code.txt file (administrators only): Windows C:\\ProgramData\\MeuCloud\\config · Linux: sudo cat /etc/meu-cloud/setup-code.txt · macOS: sudo cat \"/Library/Application Support/MeuCloud/setup-code.txt\"';

  @override
  String get setupCode => 'Server code';

  @override
  String get setupContinue => 'Continue';

  @override
  String get setupWhereTitle => 'Where should files be kept?';

  @override
  String get setupWhereExplain =>
      'Pick the disk. I\'ve already selected the one that looks best: the largest disk that isn\'t the system disk.';

  @override
  String get setupOtherFolder => 'Another folder';

  @override
  String get setupOtherFolderHelp => 'For choosing the exact folder.';

  @override
  String get setupFolderPath => 'Folder';

  @override
  String get setupFolderPathHint => 'e.g. D:\\MeuCloud or /mnt/data/MeuCloud';

  @override
  String get setupPathRequired => 'Type the folder where files should be kept';

  @override
  String get setupSystemDiskWarning =>
      'This is the system disk. It works, but if it fails you lose the system and the files at the same time. If you have another disk, it is better to use it.';

  @override
  String get setupNetworkDiskWarning =>
      'This disk is on the network. It works, but the cloud stops whenever the network or that device fails.';

  @override
  String setupWillCreate(String path) {
    return 'Files will be kept in $path';
  }

  @override
  String get setupUseThis => 'Use this disk';

  @override
  String get setupRecommended => 'Recommended';

  @override
  String get setupSystemDisk => 'System';

  @override
  String get setupNetworkDisk => 'Network';

  @override
  String setupDiskFree(String free, String total) {
    return '$free free of $total';
  }

  @override
  String get setupAdminTitle => 'Your account';

  @override
  String get setupAdminExplain =>
      'You\'ll be the administrator: you create invites for your family and manage the storage.';

  @override
  String get setupUsernameRule => 'At least 3 characters';

  @override
  String get setupEmailOptional => 'Email (optional)';

  @override
  String get setupEmailHelp => 'To reset your password if you forget it.';

  @override
  String get setupFinish => 'Create account and sign in';

  @override
  String get migrationTitle => 'Move to another disk';

  @override
  String get migrationOpen => 'Move to another disk';

  @override
  String migrationCurrent(String path) {
    return 'The cloud is in $path';
  }

  @override
  String get migrationExplain =>
      'Pick the new disk. The server copies everything, checks nothing is missing and only then starts using it. The old disk stays untouched: delete the old copy whenever you like.';

  @override
  String get migrationStart => 'Move to this disk';

  @override
  String get migrationConfirmTitle => 'Move the cloud to another disk?';

  @override
  String migrationConfirmText(String path) {
    return 'I\'ll copy everything to $path. While copying, the cloud is read-only (you can view and download, but not upload or change anything).';
  }

  @override
  String get migrationCopying => 'Copying…';

  @override
  String get migrationVerifying => 'Checking nothing is missing…';

  @override
  String migrationProgress(
    String copied,
    String total,
    int files,
    int totalFiles,
  ) {
    return '$copied of $total · $files of $totalFiles files';
  }

  @override
  String get migrationReadOnlyNote =>
      'Until it finishes, the cloud is read-only.';

  @override
  String migrationFailed(String error) {
    return 'The move failed and the cloud stayed on the old disk: $error';
  }

  @override
  String migrationDone(String path, String old) {
    return 'Done: the cloud is now in $path. The old copy is still in $old; delete it whenever you like.';
  }

  @override
  String migrationFixedByEnv(String path) {
    return 'The cloud is in $path, set in STORAGE_DIR (.env file or Docker). To move it, change it there, or remove STORAGE_DIR to manage it here.';
  }

  @override
  String diskFolderSubtitle(String access) {
    return 'Server disk · $access';
  }

  @override
  String get deleteOnDiskForever =>
      'This folder is on a server disk: deleting is permanent, it doesn\'t go to the Trash.';

  @override
  String itemDeletedForever(String name) {
    return '\"$name\" was deleted for good';
  }

  @override
  String itemsDeletedForever(int count) {
    return '$count items deleted for good';
  }

  @override
  String get externalTitle => 'Disk folders';

  @override
  String get externalAdd => 'Add folder';

  @override
  String get externalAddConfirm => 'Add';

  @override
  String get externalExplain =>
      'Folders that already exist on the server disks (for example, old photos). They stay where they are: the cloud never copies or deletes them. Choose who sees them; they show up in the \"Shared with me\" tab.';

  @override
  String get externalEmpty => 'You haven\'t added any folders yet.';

  @override
  String get externalUnavailable => 'This folder\'s disk isn\'t connected.';

  @override
  String get externalNobody => 'Nobody has access yet';

  @override
  String externalPeople(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count people have access',
      one: '1 person has access',
    );
    return '$_temp0';
  }

  @override
  String get externalPickDisk => 'Choose the disk';

  @override
  String get externalUseThisFolder => 'Use this folder';

  @override
  String get externalNoSubfolders => 'There are no subfolders here.';

  @override
  String get externalName => 'Name in the cloud';

  @override
  String get externalEveryone => 'Everyone';

  @override
  String get externalEveryoneNone => 'Only people I choose';

  @override
  String get externalEveryoneView => 'Everyone can view';

  @override
  String get externalEveryoneEdit => 'Everyone can edit';

  @override
  String get externalFilesStay => 'Files aren\'t moved or copied.';

  @override
  String get externalPerPerson => 'Person by person';

  @override
  String get externalNoAccess => 'No access';

  @override
  String get externalRemove => 'Remove from the cloud';

  @override
  String get externalRemoveTitle => 'Remove the folder from the cloud?';

  @override
  String externalRemoveText(String path) {
    return 'It will no longer show in the cloud. The files in $path stay as they are.';
  }

  @override
  String get externalEditNote =>
      'People who can edit upload, create folders and rename in this disk folder. Deleting there is permanent (it doesn\'t go to the Trash).';

  @override
  String get analysisTitle => 'Space analysis';

  @override
  String get analysisOpen => 'Space analysis';

  @override
  String get analysisAgain => 'Analyse again';

  @override
  String get analysisSummary => 'Summary';

  @override
  String get analysisLargest => 'Largest';

  @override
  String get analysisOldest => 'Oldest';

  @override
  String get analysisDuplicates => 'Duplicates';

  @override
  String get analysisScanning => 'Looking at the files…';

  @override
  String get analysisHashing => 'Looking for identical files…';

  @override
  String analysisScanned(int count) {
    return '$count files checked';
  }

  @override
  String analysisFailed(String error) {
    return 'The analysis failed: $error';
  }

  @override
  String analysisTotal(String size, int count) {
    return '$size in $count files';
  }

  @override
  String analysisDuplicateSaving(String size) {
    return 'You can free $size by deleting repeated copies.';
  }

  @override
  String get analysisByKind => 'By type';

  @override
  String get analysisFolders => 'What takes the most space';

  @override
  String analysisFoldersIn(String folder) {
    return 'What takes the most space in $folder';
  }

  @override
  String get analysisNoSubfolders => 'There are no subfolders here.';

  @override
  String get analysisNoFiles => 'There are no files.';

  @override
  String get analysisNoDuplicates => 'There are no repeated files. 🎉';

  @override
  String analysisDuplicatesExplain(int groups, String size) {
    return '$groups files have identical copies (by content, not by name). Deleting the copies frees $size.';
  }

  @override
  String analysisKeepOldestAll(int count) {
    return 'Keep only the oldest of each ($count copies to delete)';
  }

  @override
  String get analysisKeepOldest => 'Keep the oldest';

  @override
  String analysisGroupTitle(int count, String size) {
    return '$count copies of $size';
  }

  @override
  String analysisGroupSaving(String size) {
    return 'Frees $size';
  }

  @override
  String analysisOriginal(String date) {
    return 'oldest · $date';
  }

  @override
  String analysisDeleteTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Delete $count files?',
      one: 'Delete 1 file?',
    );
    return '$_temp0';
  }

  @override
  String get kindImages => 'Photos and images';

  @override
  String get kindVideos => 'Videos';

  @override
  String get kindAudio => 'Music and audio';

  @override
  String get kindDocuments => 'Documents';

  @override
  String get kindArchives => 'Archives (ZIP, ISO...)';

  @override
  String get kindOther => 'Other';

  @override
  String get versionsMenu => 'Versions';

  @override
  String versionsTitle(String name) {
    return 'Versions of \"$name\"';
  }

  @override
  String get versionsExplain =>
      'When you replace a file, the previous version is kept here (the last 10, for 30 days).';

  @override
  String get versionsEmpty => 'There are no previous versions yet.';

  @override
  String versionsReplacedOn(String date) {
    return 'Replaced on $date';
  }

  @override
  String versionsFileDate(String date) {
    return 'file from $date';
  }

  @override
  String get versionsRestore => 'Restore';

  @override
  String get versionsRestoreTitle => 'Restore this version?';

  @override
  String versionsRestoreText(String name) {
    return '\"$name\" goes back to this version. What is there now is also kept as a version.';
  }

  @override
  String get versionsRestored => 'Version restored';

  @override
  String get replaceTitle => 'Files with these names already exist';

  @override
  String replaceText(int count, String names) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files already exist here: $names',
      one: '1 file already exists here: $names',
    );
    return '$_temp0';
  }

  @override
  String get replaceReplace => 'Replace (keeps the previous version)';

  @override
  String get replaceKeepBoth => 'Keep both';

  @override
  String get requestMenu => 'Request files';

  @override
  String requestCreateTitle(String folder) {
    return 'Request files for \"$folder\"';
  }

  @override
  String get requestExplain =>
      'Create a link so other people (even without an account) can send you files into this folder. They can\'t see what\'s already there.';

  @override
  String get requestTitleLabel => 'Title (e.g. Wedding photos)';

  @override
  String get requestTitleRequired => 'Type a title';

  @override
  String get requestCreate => 'Create link';

  @override
  String get requestCreatedNote =>
      'Send this link to whoever will send you the files. You can turn the link off in \"My requests\".';

  @override
  String get myRequestsTitle => 'My requests';

  @override
  String get myRequestsEmpty =>
      'You haven\'t requested files yet. In the menu of a folder, use \"Request files\".';

  @override
  String get requestRevoke => 'Turn off';

  @override
  String get requestRevokeTitle => 'Turn off the request?';

  @override
  String requestRevokeText(String title) {
    return 'The link for \"$title\" stops working. Files already received stay.';
  }

  @override
  String get requestRevoked => 'Request turned off';

  @override
  String get requestNeedsPassword => 'This request is password protected.';

  @override
  String requestFrom(String owner) {
    return 'Requested by $owner';
  }

  @override
  String get requestPublicExplain =>
      'Choose the files to send. You can\'t see what other people have already sent.';

  @override
  String get requestYourName => 'Your name (optional)';

  @override
  String get requestChooseFiles => 'Choose files and send';

  @override
  String requestReceived(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files received. Thank you!',
      one: '1 file received. Thank you!',
    );
    return '$_temp0';
  }

  @override
  String get photosTitle => 'Photos';

  @override
  String get photosTimeline => 'Timeline';

  @override
  String get photosMap => 'Map';

  @override
  String photosMapGroup(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count photos at this place',
      one: '1 photo at this place',
    );
    return '$_temp0';
  }

  @override
  String photosScanning(int count) {
    return 'Looking for new photos… ($count checked)';
  }

  @override
  String get photosScanningEmpty => 'Looking for photos…';

  @override
  String get photosEmpty => 'There are no photos or videos in this space yet.';

  @override
  String get photosNoPlaces =>
      'No photos have a location. Only photos taken with location turned on in the camera show on the map.';

  @override
  String photosMonth(String month, int year) {
    return '$month $year';
  }

  @override
  String get monthJan => 'January';

  @override
  String get monthFeb => 'February';

  @override
  String get monthMar => 'March';

  @override
  String get monthApr => 'April';

  @override
  String get monthMay => 'May';

  @override
  String get monthJun => 'June';

  @override
  String get monthJul => 'July';

  @override
  String get monthAug => 'August';

  @override
  String get monthSep => 'September';

  @override
  String get monthOct => 'October';

  @override
  String get monthNov => 'November';

  @override
  String get monthDec => 'December';

  @override
  String get contentResultsTitle => 'Inside files';

  @override
  String get vaultTitle => 'Vault';

  @override
  String get vaultCreateExplain =>
      'The vault keeps files encrypted here in the app, with a password just for it. The server gets them already scrambled: not even whoever runs the server can read them.';

  @override
  String get vaultNoRecovery =>
      'When you create the vault you\'ll get a recovery key. Keep it safe: without the password and without that key, nobody (not even the server) can open the files.';

  @override
  String get vaultLockedExplain =>
      'The vault is locked. Type the vault password to open it.';

  @override
  String get vaultPassword => 'Vault password';

  @override
  String get vaultCreate => 'Create the vault';

  @override
  String get vaultUnlock => 'Open';

  @override
  String get vaultForgot => 'I forgot the vault password';

  @override
  String get vaultWrongPassword => 'Wrong vault password';

  @override
  String get vaultBrokenFile => 'This vault file is damaged or was changed';

  @override
  String get vaultLock => 'Lock the vault';

  @override
  String get vaultAdd => 'Add files';

  @override
  String get vaultOpenExplain =>
      'It locks by itself when you leave this screen.';

  @override
  String get vaultEmpty => 'The vault is empty.';

  @override
  String vaultFileTooBig(String name) {
    return '\"$name\" is over 4 GB (the vault maximum)';
  }

  @override
  String vaultDeleteTitle(String name) {
    return 'Delete \"$name\" from the vault?';
  }

  @override
  String get vaultDeleteText =>
      'It is deleted for good (the vault doesn\'t use the Trash).';

  @override
  String get vaultDestroyTitle => 'Delete the whole vault?';

  @override
  String get vaultDestroyText =>
      'Without the password there is no way to recover the files. This deletes the vault and everything in it, and you can create a new one.';

  @override
  String get vaultDestroy => 'Delete the vault';

  @override
  String get networkTitle => 'Network';

  @override
  String get networkTraffic => 'Server traffic (live)';

  @override
  String get networkUnavailable => 'Traffic can\'t be measured on this server.';

  @override
  String get networkWarmingUp => 'Starting to measure…';

  @override
  String networkReceiving(String speed) {
    return 'Receiving $speed';
  }

  @override
  String networkSending(String speed) {
    return 'Sending $speed';
  }

  @override
  String get networkAppTest => 'Speed between this app and the server';

  @override
  String get networkAppTestExplain =>
      'Downloads and uploads 10 MB of test data. This is the speed that matters for your uploads and downloads (over Tailscale or the home network).';

  @override
  String get networkInternetTest => 'Server\'s internet';

  @override
  String get networkInternetTestExplain =>
      'The server measures its own internet connection on Cloudflare\'s test servers (it only sends test data).';

  @override
  String get networkRunTest => 'Test';

  @override
  String get networkTesting => 'Testing…';

  @override
  String networkDownload(String mbps) {
    return 'Download $mbps Mbps';
  }

  @override
  String networkUpload(String mbps) {
    return 'Upload $mbps Mbps';
  }

  @override
  String networkLatency(int ms) {
    return 'Latency $ms ms';
  }

  @override
  String get healthTitle => 'Disk health';

  @override
  String get healthCheckNow => 'Check now';

  @override
  String get healthAllGood => 'All good';

  @override
  String healthProblems(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count problems',
      one: '1 problem',
    );
    return '$_temp0';
  }

  @override
  String healthCheckedAt(String when) {
    return 'Checked on $when';
  }

  @override
  String get healthDisks => 'Disks';

  @override
  String get healthNoSmart =>
      'This server can\'t read the disks\' health. On Linux or macOS install smartmontools (smartctl) and restart the server.';

  @override
  String get healthNoDisks => 'No disks were found.';

  @override
  String get healthPools => 'ZFS pools';

  @override
  String healthPoolLine(String state, int percent) {
    return '$state · $percent% full';
  }

  @override
  String get healthSpace => 'Space';

  @override
  String get healthStorageMissing => 'The storage disk isn\'t available.';

  @override
  String get healthHistory => 'Resolved problems';

  @override
  String get healthEmailNote =>
      'The server checks on its own every so often. When a new problem shows up, it emails the admins who have an email on their account.';

  @override
  String healthResolvedAt(String when) {
    return 'Resolved on $when';
  }

  @override
  String healthSince(String when) {
    return 'Since $when';
  }

  @override
  String healthHours(int hours) {
    return '$hours h powered on';
  }

  @override
  String healthWear(int percent) {
    return '$percent% worn';
  }

  @override
  String healthBadSectors(int count) {
    return '$count bad sectors';
  }

  @override
  String healthFreeOf(String free, String total) {
    return '$free free of $total';
  }

  @override
  String get serverBackupTitle => 'Off-site backup';

  @override
  String get serverBackupAdd => 'Add destination';

  @override
  String get serverBackupEmpty =>
      'No destinations yet. An off-site backup protects against fire, theft or every disk failing.';

  @override
  String get serverBackupExplain =>
      'Everything goes in: everyone\'s files, the database, versions, the vault and the disk folders. It\'s encrypted with the backup password before it leaves the server, and only what changed is sent.';

  @override
  String get serverBackupVerifying => 'Checking the backup…';

  @override
  String get serverBackupVerifyOk => 'The backup is fine';

  @override
  String get serverBackupVerifyBad => 'The backup has problems';

  @override
  String serverBackupVerifyDetails(
    int chunks,
    int missing,
    int checked,
    int damaged,
  ) {
    return '$chunks blocks in the last backup, $missing missing. $checked downloaded and decrypted at random, $damaged damaged.';
  }

  @override
  String get serverBackupSchedule => 'Schedule';

  @override
  String get serverBackupManualOnly => 'Manual only';

  @override
  String serverBackupDailyAt(String time) {
    return 'Every day at $time';
  }

  @override
  String serverBackupRemoveTitle(String name) {
    return 'Remove \"$name\"?';
  }

  @override
  String get serverBackupRemoveBody =>
      'The server stops backing up here. The backups already there aren\'t deleted: you can add the destination again with the same password.';

  @override
  String get serverBackupRemove => 'Remove';

  @override
  String get serverBackupPhaseConnecting => 'Connecting to the destination…';

  @override
  String get serverBackupPhaseScanning => 'Looking for changes…';

  @override
  String get serverBackupPhaseUploading => 'Sending the files…';

  @override
  String get serverBackupPhaseDatabase => 'Copying the database…';

  @override
  String get serverBackupPhaseFinishing => 'Finishing…';

  @override
  String get serverBackupPhaseRestoring => 'Restoring…';

  @override
  String serverBackupRunningTo(String name) {
    return 'Backup to $name';
  }

  @override
  String serverBackupRestoringTo(String name) {
    return 'Restoring from $name';
  }

  @override
  String serverBackupProgress(
    int done,
    int total,
    String bytesDone,
    String bytesTotal,
  ) {
    return '$done of $total files · $bytesDone of $bytesTotal';
  }

  @override
  String serverBackupUploaded(String bytes) {
    return '$bytes sent (the rest was already there)';
  }

  @override
  String get serverBackupFailed => 'The backup failed';

  @override
  String get serverBackupRestoreFailed => 'The restore failed';

  @override
  String serverBackupRestoreDone(int restored, int unchanged, int renamed) {
    return 'Restore finished: $restored files put back, $unchanged were already the same, $renamed saved alongside with \"(restaurado)\"';
  }

  @override
  String get serverBackupDone => 'Backup finished';

  @override
  String get serverBackupVerify => 'Check';

  @override
  String get serverBackupKit => 'Recovery kit';

  @override
  String get serverBackupKitTitle => 'Recovery kit';

  @override
  String get serverBackupKitExplain =>
      'A file with the destination, its access keys and the instructions to restore everything on a new machine if this server is lost. Keep it off the server (password manager, USB stick at another house).\n\nIt does not include the backup password: keep that somewhere else. Without it nothing can be recovered.';

  @override
  String get serverBackupKitAccountPassword => 'Your account password';

  @override
  String get serverBackupKitDownload => 'Download';

  @override
  String get serverBackupNever => 'No backup yet';

  @override
  String serverBackupLast(String when, int files, String size) {
    return 'Last: $when · $files files · $size';
  }

  @override
  String serverBackupCount(int count, int keep) {
    return '$count backups kept (max. $keep)';
  }

  @override
  String serverBackupLastError(String error) {
    return 'Last error: $error';
  }

  @override
  String get serverBackupRunNow => 'Back up now';

  @override
  String get serverBackupSeeBackups => 'Browse and restore';

  @override
  String get serverBackupRequired => 'Required';

  @override
  String get serverBackupConfirmSaved =>
      'Confirm you saved the password somewhere safe.';

  @override
  String serverBackupFoundExisting(int count) {
    return 'There was already a backup here: $count backups found.';
  }

  @override
  String get serverBackupKindS3 => 'Cloud';

  @override
  String get serverBackupKindFolder => 'Folder/disk';

  @override
  String get serverBackupKindSftp => 'SFTP';

  @override
  String get serverBackupS3Help =>
      'Any S3-compatible service: Backblaze B2, Cloudflare R2, Wasabi, AWS or MinIO. Create a bucket and a key with access to it only. Empty endpoint = AWS.';

  @override
  String get serverBackupFolderHelp =>
      'A folder on the server: a USB disk or a mounted network folder (e.g. a relative\'s NAS). It can\'t be inside the meu-cloud storage.';

  @override
  String get serverBackupSftpHelp =>
      'Any machine with SSH (a Raspberry Pi at someone\'s home, a VPS). The server\'s key is pinned on the first connection.';

  @override
  String get serverBackupName => 'Name';

  @override
  String get serverBackupNameHint =>
      'E.g. Backblaze, USB disk, Parents\' house';

  @override
  String get serverBackupEndpoint => 'Endpoint';

  @override
  String get serverBackupRegion => 'Region';

  @override
  String get serverBackupBucket => 'Bucket';

  @override
  String get serverBackupPrefix => 'Folder inside the bucket';

  @override
  String get serverBackupAccessKey => 'Access key ID';

  @override
  String get serverBackupSecretKey => 'Secret access key';

  @override
  String get serverBackupFolderPath => 'Folder on the server';

  @override
  String get serverBackupHost => 'Host';

  @override
  String get serverBackupPort => 'Port';

  @override
  String get serverBackupUser => 'Username';

  @override
  String get serverBackupSftpPassword => 'SSH password';

  @override
  String get serverBackupPrivateKey => 'Or SSH private key';

  @override
  String get serverBackupRemotePath => 'Folder on the SFTP server';

  @override
  String get serverBackupPasswordTitle => 'Backup password';

  @override
  String get serverBackupPasswordHelp =>
      'Everything is encrypted with this password before it leaves the server: whoever has the destination can\'t read anything. If the server is lost, you need this password to restore. Without it the backup is useless: keep it in a password manager or on paper, away from home.';

  @override
  String get serverBackupPassword => 'Password (min. 10 characters)';

  @override
  String get serverBackupPasswordRepeat => 'Repeat the password';

  @override
  String get serverBackupPasswordShort => 'At least 10 characters';

  @override
  String get serverBackupPasswordMismatch => 'The passwords don\'t match';

  @override
  String get serverBackupSavedPassword =>
      'I saved the password somewhere safe, outside this server';

  @override
  String get serverBackupConnecting => 'Connecting…';

  @override
  String get serverBackupConnect => 'Connect and save';

  @override
  String serverBackupSnapshotLine(int files, String size) {
    return '$files files · $size';
  }

  @override
  String get serverBackupRootCloud => 'meu-cloud';

  @override
  String get serverBackupRootExternal => 'Disk folders';

  @override
  String get serverBackupRootDatabase => 'Database';

  @override
  String get serverBackupRootUsers => 'Accounts (by number)';

  @override
  String get serverBackupRootShared => 'Shared';

  @override
  String get serverBackupRootSystem => 'System (versions, vault, …)';

  @override
  String serverBackupRestoreTitle(String name) {
    return 'Restore \"$name\"?';
  }

  @override
  String get serverBackupRestoreBody =>
      'Files go back where they were. Nothing is deleted or replaced: what\'s the same stays, and what\'s different stays as is, with the backup\'s version alongside with \"(restaurado)\" in the name.';

  @override
  String get serverBackupRestore => 'Restore';

  @override
  String get serverBackupRestoreStarted => 'Restore in progress…';

  @override
  String get serverBackupBrowseHelp =>
      'The database is only restored from the command line (server lost): see docs/backup.md.';

  @override
  String get accessTitle => 'Access from outside';

  @override
  String get accessRefresh => 'Refresh';

  @override
  String get accessDomainNeedsBoth => 'Enter the domain and the email.';

  @override
  String get accessRemoveDomainTitle => 'Remove the public domain?';

  @override
  String get accessRemoveDomainBody =>
      'The server stops answering on that domain and public links go back to the Tailscale address (if it is on).';

  @override
  String get accessRemoveDomain => 'Remove domain';

  @override
  String get accessHttpsPort => 'HTTPS port';

  @override
  String get accessHttpsPortHelp =>
      'Usually 443. Use another one only if 443 is taken.';

  @override
  String accessHttpsOn(int port) {
    return 'HTTPS on (port $port)';
  }

  @override
  String get accessHttpsOff => 'HTTPS off: turn on Tailscale or a domain below';

  @override
  String accessHttpsError(String error) {
    return 'Couldn\'t open the port: $error';
  }

  @override
  String get accessChangePort => 'Change port';

  @override
  String get accessPublicUrl => 'Public link address';

  @override
  String get accessCopy => 'Copy';

  @override
  String get accessRequesting => 'Requesting the certificate…';

  @override
  String accessCertError(String error) {
    return 'Couldn\'t get the certificate: $error';
  }

  @override
  String accessCertValid(String date) {
    return 'Certificate valid until $date (renews on its own)';
  }

  @override
  String get accessTailscale => 'Tailscale';

  @override
  String get accessTailscaleExplain =>
      'For you and your family: only people on your Tailscale network reach the server. Nothing is open to the internet.';

  @override
  String get accessTailscaleMissing =>
      'Tailscale isn\'t installed on this server (tailscale.com/download).';

  @override
  String get accessTailscaleOff =>
      'Tailscale is installed but off: open it and sign in.';

  @override
  String get accessTailscaleNoHttps =>
      'On, but HTTPS certificates are turned off in your Tailscale network.';

  @override
  String accessTailscaleReady(String host) {
    return 'Ready: https://$host';
  }

  @override
  String get accessTailscaleHowTo =>
      'To turn it on: go to login.tailscale.com → DNS → enable \"MagicDNS\" and \"HTTPS Certificates\". Then flip the switch above.';

  @override
  String get accessDomain => 'Public domain';

  @override
  String get accessDomainExplain =>
      'For people without Tailscale (e.g. opening a shared link or sending you files). Free Let\'s Encrypt certificate, requested and renewed by the server.';

  @override
  String get accessDomainSteps =>
      'First: 1) at your domain provider, create an A record from the domain to your home public IP; 2) on the router, forward ports 80 and 443 (TCP) to this server.';

  @override
  String get accessDomainName => 'Domain';

  @override
  String get accessDomainEmail => 'Email';

  @override
  String get accessDomainEmailHelp =>
      'Let\'s Encrypt warns you here if something goes wrong with the certificate.';

  @override
  String get accessPublicOnly => 'Public links and file requests only';

  @override
  String get accessPublicOnlyHelp =>
      'You can\'t sign in through the domain: it only opens shared links and file requests. Use Tailscale to sign in. It\'s the safest.';

  @override
  String get accessGetCertificate => 'Save and get certificate';

  @override
  String get accessDomainNoDns => 'The domain doesn\'t point to any IP yet.';

  @override
  String accessDomainPointsTo(String ips) {
    return 'Points to $ips';
  }

  @override
  String accessPort80Error(String error) {
    return 'Port 80 didn\'t open (needed for the certificate): $error';
  }

  @override
  String get accessTryAgain => 'Try again';

  @override
  String get disksTitle => 'Disks and redundancy';

  @override
  String get disksRefresh => 'Refresh';

  @override
  String get disksLayoutSingle => 'One disk (no redundancy)';

  @override
  String get disksLayoutMirror => 'Mirror';

  @override
  String get disksLayoutParity => 'Parity';

  @override
  String get disksLayoutParity2 => 'Double parity';

  @override
  String get disksBlockedSystem => 'System disk: never erased.';

  @override
  String get disksBlockedMounted => 'In use (mounted): can\'t be erased.';

  @override
  String get disksBlockedPool => 'Already part of a disk set.';

  @override
  String get disksBlockedOther => 'Can\'t be used.';

  @override
  String get disksCreating => 'Creating the disk set…';

  @override
  String get disksNotPrivileged =>
      'To create sets, the server must run as administrator (root on Linux and macOS). The meu-cloud installer handles this; by hand, start the server as administrator.';

  @override
  String get disksMissingZfs =>
      'On Linux sets use ZFS, which is not installed. Ubuntu/Debian: sudo apt install zfsutils-linux';

  @override
  String get disksPools => 'Existing sets';

  @override
  String get disksPhysical => 'Physical disks';

  @override
  String get disksChooseHelp =>
      'Choose the disks for a new set. The system disk and disks in use are locked. Disks with data are only used if you confirm, one by one, that they can be erased.';

  @override
  String disksSerial(String serial) {
    return 'serial $serial';
  }

  @override
  String disksHasData(String parts) {
    return 'Has data: $parts';
  }

  @override
  String disksWipeConfirm(String disk) {
    return 'I know $disk has data and I want to erase it';
  }

  @override
  String disksNewSet(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count disks',
      one: '1 disk',
    );
    return 'New set with $_temp0';
  }

  @override
  String disksEstimate(String size, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count disks failing',
      one: '1 disk failing',
      zero: 'no failures',
    );
    return 'Usable space: about $size · survives $_temp0';
  }

  @override
  String get disksNoRedundancy =>
      'No redundancy: if the disk fails you lose the files (the off-site backup is what saves you).';

  @override
  String get disksMixedSizes =>
      'Disks of different sizes: each counts as the smallest one.';

  @override
  String get disksName => 'Set name';

  @override
  String get disksNameHelp => '3 to 24 lowercase letters and numbers';

  @override
  String get disksMarkWipe =>
      'There are disks with data still to confirm (above).';

  @override
  String get disksReview => 'Review the plan';

  @override
  String disksJobRunning(String name) {
    return 'Creating \"$name\"…';
  }

  @override
  String disksJobDone(String name, String mount) {
    return '\"$name\" created at $mount';
  }

  @override
  String disksJobFailed(String name) {
    return 'Couldn\'t create \"$name\"';
  }

  @override
  String get disksUseForCloud => 'Use for meu-cloud';

  @override
  String get disksDismiss => 'Close';

  @override
  String get disksUseHelp =>
      'Moves meu-cloud to the new set with the disk move: copies everything and the current storage stays untouched.';

  @override
  String get disksPlanTitle => 'Plan';

  @override
  String disksPlanWarning(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'These $count disks will be ERASED.',
      one: 'This disk will be ERASED.',
    );
    return '$_temp0 Everything on them is lost.';
  }

  @override
  String get disksWillLoseData => 'its data will be lost';

  @override
  String disksPlanSummary(String size, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count disks failing',
      one: '1 disk failing',
      zero: 'no failures',
    );
    return 'Usable space: $size · survives $_temp0';
  }

  @override
  String disksPlanMount(String mount) {
    return 'Will be at $mount';
  }

  @override
  String get disksPlanCommands => 'Commands that will run';

  @override
  String get disksPlanContinue => 'Continue (will erase)';

  @override
  String get disksConfirmTitle => 'Erase the disks?';

  @override
  String disksConfirmBody(String name) {
    return 'There\'s no going back. Type the set name ($name) and your password.';
  }

  @override
  String get disksConfirmName => 'Set name';

  @override
  String get disksConfirmPassword => 'Your password';

  @override
  String get disksConfirmErase => 'Erase and create';

  @override
  String get gameDiskTitle => 'Game disk';

  @override
  String get gameDiskNew => 'New game disk';

  @override
  String get gameDiskExplain =>
      'A disk on the server that your PC sees as its own over the network (iSCSI), to install games (Steam, Epic…). The game runs on the PC; the server only stores the files. Use a 1 Gbps network cable: over Wi-Fi it is slow.';

  @override
  String get gameDiskOnlyLinux =>
      'The game disk needs a Linux server: Windows 10/11 and macOS have no iSCSI server (the gaming PC can be regular Windows).';

  @override
  String get gameDiskNeedsTargetcli =>
      'The iSCSI server is missing on Linux: sudo apt install targetcli-fb';

  @override
  String get gameDiskEmpty => 'No game disks yet.';

  @override
  String get gameDiskConnected => 'PC connected now';

  @override
  String get gameDiskNotConnected => 'no PC connected';

  @override
  String gameDiskForPc(String pc) {
    return 'only for $pc';
  }

  @override
  String get gameDiskDelete => 'Delete';

  @override
  String get gameDiskDeleteFailed => 'Couldn\'t delete';

  @override
  String get gameDiskCaution =>
      'One PC at a time: the same disk connected to two PCs corrupts the data. For two PCs, create a disk for each. Games are not in the off-site backup (they can be downloaded again).';

  @override
  String get gameDiskSize => 'Size (GB)';

  @override
  String get gameDiskWhere => 'Where';

  @override
  String gameDiskInPool(String pool) {
    return 'ZFS set \"$pool\" (recommended)';
  }

  @override
  String get gameDiskInFolder => 'In a file in a folder';

  @override
  String get gameDiskFolder => 'Folder';

  @override
  String get gameDiskPcName => 'PC\'s iSCSI name';

  @override
  String get gameDiskPcNameHelp =>
      'On Windows: search \"iSCSI Initiator\" in Start → \"Configuration\" tab → \"Initiator name\". Only that PC can connect.';

  @override
  String get gameDiskCreating => 'Creating…';

  @override
  String get gameDiskCreate => 'Create';

  @override
  String get gameDiskReadyTitle => 'Disk created: connect it on the PC';

  @override
  String get gameDiskServerAddress => 'Server address';

  @override
  String get gameDiskTarget => 'Target';

  @override
  String get gameDiskChapName => 'CHAP name';

  @override
  String get gameDiskChapSecret => 'CHAP secret';

  @override
  String get gameDiskSecretOnce =>
      'Copy the secret now: this is the only time it appears.';

  @override
  String get gameDiskWindowsSteps =>
      'On the PC (iSCSI Initiator): 1) Targets → type the server address (the home network one) → Quick Connect → Done. 2) Pick the target → Connect → tick \"Add this connection to the list of Favorite Targets\" → Advanced → \"Enable CHAP log on\" → Name and Secret from above → OK → OK. 3) Disk Management: initialize the new disk (GPT), create an NTFS partition and give it a letter. 4) In Steam: Settings → Storage → Add drive.';

  @override
  String gameDiskDeleteTitle(String name) {
    return 'Delete \"$name\"?';
  }

  @override
  String get gameDiskDeleteBody =>
      'Deletes the disk and ALL games on it. Disconnect it on the PC first. Type the name and your password.';

  @override
  String get serverSettingsTitle => 'Server settings';

  @override
  String get serverSettingsStorage => 'Storage';

  @override
  String get serverSettingsProtection => 'File protection';

  @override
  String get serverSettingsNetwork => 'Network and access';

  @override
  String get serverSettingsDisksHelp =>
      'Choose disks and combine them (one disk, mirror or parity)';

  @override
  String get serverSettingsMoveHelp =>
      'Move meu-cloud to another disk or set (copies and keeps the old one)';

  @override
  String get serverSettingsExternalHelp =>
      'Share folders from disks that already have files';

  @override
  String get serverSettingsGamesHelp =>
      'A disk your PC sees as its own, to install games (Linux server)';

  @override
  String get serverSettingsHealthHelp =>
      'Disk status, free space and email alerts';

  @override
  String get serverSettingsBackupHelp =>
      'Encrypted copy to the cloud, another disk or SFTP';

  @override
  String get serverSettingsAccessHelp =>
      'Access from outside home with HTTPS (Tailscale or domain)';

  @override
  String get serverSettingsNetworkHelp => 'Live traffic and speed tests';

  @override
  String get vaultRecoveryTitle => 'Recovery key';

  @override
  String get vaultRecoveryExplain =>
      'If you forget the vault password, this key opens it. Keep it away from this computer (in a password manager or on paper). This is the only time it appears: not even the server knows it.';

  @override
  String get vaultRecoverySaved => 'I saved the recovery key';

  @override
  String get vaultRecoveryCopy => 'Copy';

  @override
  String get vaultRecoveryNew => 'New recovery key';

  @override
  String get vaultRecoveryNewConfirm =>
      'The previous recovery key will stop working. Continue?';

  @override
  String get vaultRecoveryMissing =>
      'This vault has no recovery key yet: if you forget the password, you lose everything.';

  @override
  String get vaultRecoveryCreate => 'Create recovery key';

  @override
  String get vaultUseRecovery => 'I forgot the password: use the recovery key';

  @override
  String get vaultRecoverTitle => 'Recover the vault';

  @override
  String get vaultRecoveryField => 'Recovery key';

  @override
  String get vaultNewPassword => 'New vault password';

  @override
  String get vaultRecoverAction => 'Recover';

  @override
  String get vaultWrongRecovery =>
      'That recovery key doesn\'t open this vault.';

  @override
  String get vaultChangePassword => 'Change password';

  @override
  String get vaultPasswordChanged => 'Vault password changed.';

  @override
  String get vaultDestroyInstead => 'I don\'t have the key: delete the vault';

  @override
  String disksPoolTitle(String name) {
    return 'Set \"$name\"';
  }

  @override
  String disksPoolState(String state) {
    return 'State: $state';
  }

  @override
  String get disksPoolMembers => 'Disks in the set';

  @override
  String disksResilver(String percent, String eta) {
    return 'Rebuilding: $percent% ($eta left)';
  }

  @override
  String disksResilverNoEta(String percent) {
    return 'Rebuilding: $percent%';
  }

  @override
  String get disksResilverHelp =>
      'Files stay available while rebuilding. Do not turn the server off.';

  @override
  String get disksDegradedHelp =>
      'A disk failed: your files are fine, but the set cannot survive another failure. Plug in a new disk and tap \"Replace\" on the failed disk.';

  @override
  String get disksReplace => 'Replace';

  @override
  String disksReplaceTitle(String disk) {
    return 'Replace $disk';
  }

  @override
  String get disksReplaceChoose => 'Choose the new disk (same size or bigger):';

  @override
  String get disksReplaceNoFree =>
      'No free disks: plug in a new disk and refresh.';

  @override
  String get disksReplaceStarted =>
      'Replacement started: the rebuild shows here.';

  @override
  String get disksPoolOpen => 'See disks and replace';

  @override
  String get vaultPreview => 'View';

  @override
  String get vaultPreviewTooBig =>
      'This file is too big to view here: download it.';

  @override
  String get tryAgain => 'Try again';

  @override
  String get invitesTitle => 'Invites';

  @override
  String get invitesIntro =>
      'To create an account for a family member, create an invite and send them the code. In the app, they tap \"I have an invite\" on the sign-in screen.';

  @override
  String get invitesEmpty => 'No invites yet.';

  @override
  String get invitesNew => 'New invite';

  @override
  String get invitesCreate => 'Create';

  @override
  String get invitesValidity => 'Valid for:';

  @override
  String invitesDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count days',
      one: '1 day',
    );
    return '$_temp0';
  }

  @override
  String get invitesRole => 'The new account will be:';

  @override
  String get invitesAdminWarning =>
      'An administrator can manage the server, the disks and the other accounts.';

  @override
  String invitesActive(String date) {
    return 'Unused · valid until $date';
  }

  @override
  String get invitesUsed => 'Used';

  @override
  String get invitesExpired => 'Expired';

  @override
  String invitesCreated(String date) {
    return 'created on $date';
  }

  @override
  String get invitesRevoke => 'Revoke';

  @override
  String get invitesRevokeConfirm => 'Revoke this invite?';

  @override
  String get invitesRevokeText =>
      'The code will no longer work to create an account.';

  @override
  String get invitesCodeTitle => 'Invite created';

  @override
  String get invitesCodeOnce =>
      'Copy or share the code now: for security, it won\'t be shown again.';

  @override
  String get invitesCopied => 'Code copied';

  @override
  String invitesShareText(String code) {
    return 'Invite to meu-cloud. In the app, tap \"I have an invite\" and use the code: $code';
  }

  @override
  String get loginHaveInvite => 'I have an invite';

  @override
  String get registerTitle => 'Create account';

  @override
  String get registerIntro =>
      'Enter the invite code you received and choose your username and password.';

  @override
  String get registerCode => 'Invite code';

  @override
  String get registerEmail => 'Email';

  @override
  String get registerEmailHelp => 'Used to recover your password.';

  @override
  String get registerEmailInvalid => 'Invalid email';

  @override
  String get registerSubmit => 'Create account';

  @override
  String get accountChangePassword => 'Change password';

  @override
  String get accountChangeEmail => 'Change email';

  @override
  String get accountCurrentPassword => 'Current password';

  @override
  String get accountNewEmail => 'New email';

  @override
  String get accountPasswordChanged =>
      'Password changed. Other sessions were signed out.';

  @override
  String get accountEmailChanged => 'Email changed.';

  @override
  String get registerRepeat => 'Repeat password';

  @override
  String get updatesTitle => 'Updates';

  @override
  String get serverSettingsUpdatesHelp =>
      'Installed version and new server versions';

  @override
  String get updatesCheckNow => 'Check for updates';

  @override
  String updatesCurrent(String version) {
    return 'Installed version: $version';
  }

  @override
  String updatesAvailable(String version) {
    return 'A new version is available: $version';
  }

  @override
  String get updatesUpToDate => 'The server is up to date';

  @override
  String get updatesInstalling =>
      'Installing the update… The server restarts on its own within 1 or 2 minutes.';

  @override
  String get updatesNeverChecked => 'Not checked yet';

  @override
  String updatesCheckedAt(String when) {
    return 'Checked on $when';
  }

  @override
  String get updatesLastFailed => 'The last attempt failed. Try again later.';

  @override
  String get updatesInstall => 'Update now';

  @override
  String updatesInstallConfirmTitle(String version) {
    return 'Update to version $version?';
  }

  @override
  String get updatesInstallConfirmBody =>
      'The server will stop for 1 or 2 minutes while it installs, and anyone using the cloud loses the connection until it is back. Files and settings are not changed.';

  @override
  String get updatesManual =>
      'This server wasn\'t installed with an official installer: download the new version from the installers page and install it manually.';

  @override
  String get updatesNotes => 'What\'s new';

  @override
  String get updatesAuto => 'Install automatically at night';

  @override
  String get updatesAutoHelp =>
      'Between 04:00 and 05:00 (server time). When off, the server only lets you know.';

  @override
  String get updatesSignedNote =>
      'Only versions signed with the official Meu Cloud key are installed; a version without a valid signature is rejected.';

  @override
  String get legalLicense => 'Licence';

  @override
  String get legalTerms => 'Terms and privacy';

  @override
  String get legalOpenSource => 'Open-source licences';

  @override
  String get legalLoadError => 'Could not load the text.';

  @override
  String get legalAcceptPrefix => 'I have read and accept the ';

  @override
  String get legalAnd => ' and the ';

  @override
  String get legalMustAccept => 'You must accept to continue.';

  @override
  String get legalGateExplain =>
      'The Terms of use and privacy of this server are new or have changed. Read them and accept to continue.';

  @override
  String get legalRead => 'Read the Terms';

  @override
  String get legalAccept => 'I accept';

  @override
  String get legalDecline => 'I don\'t accept (sign out)';

  @override
  String get accountLogoutOthers => 'Sign out of other devices';

  @override
  String get accountLogoutOthersExplain =>
      'For a lost phone or a borrowed computer';

  @override
  String get accountLogoutOthersConfirm =>
      'Every other device using this account will have to sign in again. This device stays signed in.';

  @override
  String get accountLogoutOthersAction => 'Sign out';

  @override
  String get accountLogoutOthersDone => 'Signed out of other devices';

  @override
  String get accountExport => 'Export my data';

  @override
  String get accountExportExplain =>
      'A ZIP with your account, personal files, links, shares and the Vault (encrypted)';

  @override
  String get accountExportStarted =>
      'The export has started: your browser is downloading the ZIP.';

  @override
  String get accountExportPreparing =>
      'Preparing the export… this may take a while.';

  @override
  String get accountExportTooBig =>
      'The export is over 300 MB: do it from a computer\'s browser.';
}
