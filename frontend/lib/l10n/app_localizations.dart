import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_pt.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('pt'),
  ];

  /// No description provided for @appTitle.
  ///
  /// In pt, this message translates to:
  /// **'Meu Cloud'**
  String get appTitle;

  /// No description provided for @cancel.
  ///
  /// In pt, this message translates to:
  /// **'Cancelar'**
  String get cancel;

  /// No description provided for @discardTitle.
  ///
  /// In pt, this message translates to:
  /// **'Descartar o que escreveste?'**
  String get discardTitle;

  /// No description provided for @discardBody.
  ///
  /// In pt, this message translates to:
  /// **'Se saíres agora, perdes o que preencheste neste formulário.'**
  String get discardBody;

  /// No description provided for @keepEditing.
  ///
  /// In pt, this message translates to:
  /// **'Continuar a editar'**
  String get keepEditing;

  /// No description provided for @discard.
  ///
  /// In pt, this message translates to:
  /// **'Descartar'**
  String get discard;

  /// No description provided for @close.
  ///
  /// In pt, this message translates to:
  /// **'Fechar'**
  String get close;

  /// No description provided for @ok.
  ///
  /// In pt, this message translates to:
  /// **'OK'**
  String get ok;

  /// No description provided for @password.
  ///
  /// In pt, this message translates to:
  /// **'Password'**
  String get password;

  /// No description provided for @required.
  ///
  /// In pt, this message translates to:
  /// **'Obrigatório'**
  String get required;

  /// No description provided for @loadError.
  ///
  /// In pt, this message translates to:
  /// **'Erro ao carregar'**
  String get loadError;

  /// No description provided for @download.
  ///
  /// In pt, this message translates to:
  /// **'Descarregar'**
  String get download;

  /// No description provided for @spacePersonal.
  ///
  /// In pt, this message translates to:
  /// **'Pessoal'**
  String get spacePersonal;

  /// No description provided for @spaceShared.
  ///
  /// In pt, this message translates to:
  /// **'Partilhado'**
  String get spaceShared;

  /// Decimal separator in file sizes (1,5 MB).
  ///
  /// In pt, this message translates to:
  /// **','**
  String get decimalSeparator;

  /// No description provided for @durationDays.
  ///
  /// In pt, this message translates to:
  /// **'{count, plural, =1{1 dia} other{{count} dias}}'**
  String durationDays(int count);

  /// No description provided for @durationHours.
  ///
  /// In pt, this message translates to:
  /// **'{count, plural, =1{1 hora} other{{count} horas}}'**
  String durationHours(int count);

  /// No description provided for @errorUnexpectedResponse.
  ///
  /// In pt, this message translates to:
  /// **'Resposta inesperada do servidor'**
  String get errorUnexpectedResponse;

  /// No description provided for @errorUnknown.
  ///
  /// In pt, this message translates to:
  /// **'Erro desconhecido'**
  String get errorUnknown;

  /// No description provided for @errorUnexpected.
  ///
  /// In pt, this message translates to:
  /// **'Algo correu mal. Tenta outra vez.'**
  String get errorUnexpected;

  /// No description provided for @errorNetwork.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível contactar o servidor. Verifica a tua ligação.'**
  String get errorNetwork;

  /// No description provided for @errorFileShorter.
  ///
  /// In pt, this message translates to:
  /// **'O ficheiro acabou antes do esperado (mudou entretanto?)'**
  String get errorFileShorter;

  /// No description provided for @errorReadFile.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível ler \"{name}\"'**
  String errorReadFile(String name);

  /// No description provided for @errorReadFolder.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível ler o conteúdo de uma pasta'**
  String get errorReadFolder;

  /// No description provided for @sortName.
  ///
  /// In pt, this message translates to:
  /// **'Nome'**
  String get sortName;

  /// No description provided for @sortModified.
  ///
  /// In pt, this message translates to:
  /// **'Data de modificação'**
  String get sortModified;

  /// No description provided for @sortSize.
  ///
  /// In pt, this message translates to:
  /// **'Tamanho'**
  String get sortSize;

  /// No description provided for @sortType.
  ///
  /// In pt, this message translates to:
  /// **'Tipo'**
  String get sortType;

  /// No description provided for @viewDetails.
  ///
  /// In pt, this message translates to:
  /// **'Detalhes'**
  String get viewDetails;

  /// No description provided for @viewList.
  ///
  /// In pt, this message translates to:
  /// **'Lista'**
  String get viewList;

  /// No description provided for @viewMediumIcons.
  ///
  /// In pt, this message translates to:
  /// **'Ícones médios'**
  String get viewMediumIcons;

  /// No description provided for @viewLargeIcons.
  ///
  /// In pt, this message translates to:
  /// **'Ícones grandes'**
  String get viewLargeIcons;

  /// No description provided for @linkNoExpiry.
  ///
  /// In pt, this message translates to:
  /// **'Sem fim'**
  String get linkNoExpiry;

  /// No description provided for @language.
  ///
  /// In pt, this message translates to:
  /// **'Língua'**
  String get language;

  /// No description provided for @languageDevice.
  ///
  /// In pt, this message translates to:
  /// **'A do dispositivo'**
  String get languageDevice;

  /// No description provided for @theme.
  ///
  /// In pt, this message translates to:
  /// **'Tema'**
  String get theme;

  /// No description provided for @themeDevice.
  ///
  /// In pt, this message translates to:
  /// **'O do dispositivo'**
  String get themeDevice;

  /// No description provided for @themeLight.
  ///
  /// In pt, this message translates to:
  /// **'Claro'**
  String get themeLight;

  /// No description provided for @themeDark.
  ///
  /// In pt, this message translates to:
  /// **'Escuro'**
  String get themeDark;

  /// No description provided for @loginServerError.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível ligar ao servidor'**
  String get loginServerError;

  /// No description provided for @loginFailed.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível iniciar sessão ({error})'**
  String loginFailed(String error);

  /// No description provided for @loginServer.
  ///
  /// In pt, this message translates to:
  /// **'Servidor'**
  String get loginServer;

  /// No description provided for @loginServerHint.
  ///
  /// In pt, this message translates to:
  /// **'ex.: 100.116.60.28:3000'**
  String get loginServerHint;

  /// No description provided for @loginServerInvalid.
  ///
  /// In pt, this message translates to:
  /// **'Endereço inválido'**
  String get loginServerInvalid;

  /// No description provided for @loginUsername.
  ///
  /// In pt, this message translates to:
  /// **'Utilizador'**
  String get loginUsername;

  /// No description provided for @passwordHide.
  ///
  /// In pt, this message translates to:
  /// **'Esconder password'**
  String get passwordHide;

  /// No description provided for @passwordShow.
  ///
  /// In pt, this message translates to:
  /// **'Mostrar password'**
  String get passwordShow;

  /// No description provided for @loginSubmit.
  ///
  /// In pt, this message translates to:
  /// **'Entrar'**
  String get loginSubmit;

  /// No description provided for @loginForgot.
  ///
  /// In pt, this message translates to:
  /// **'Esqueci-me da password'**
  String get loginForgot;

  /// No description provided for @forgotTitle.
  ///
  /// In pt, this message translates to:
  /// **'Recuperar password'**
  String get forgotTitle;

  /// No description provided for @forgotCodeSent.
  ///
  /// In pt, this message translates to:
  /// **'Se a conta existir e tiver email, enviámos um código de 6 dígitos. Escreve-o abaixo com a nova password.'**
  String get forgotCodeSent;

  /// No description provided for @forgotIntro.
  ///
  /// In pt, this message translates to:
  /// **'Indica o teu nome de utilizador ou email. Vamos enviar um código para o email da conta.'**
  String get forgotIntro;

  /// No description provided for @forgotLogin.
  ///
  /// In pt, this message translates to:
  /// **'Utilizador ou email'**
  String get forgotLogin;

  /// No description provided for @forgotCode.
  ///
  /// In pt, this message translates to:
  /// **'Código (6 dígitos)'**
  String get forgotCode;

  /// No description provided for @forgotCodeInvalid.
  ///
  /// In pt, this message translates to:
  /// **'O código tem 6 dígitos'**
  String get forgotCodeInvalid;

  /// No description provided for @forgotNewPassword.
  ///
  /// In pt, this message translates to:
  /// **'Nova password'**
  String get forgotNewPassword;

  /// No description provided for @passwordMinLength.
  ///
  /// In pt, this message translates to:
  /// **'Pelo menos 8 caracteres'**
  String get passwordMinLength;

  /// No description provided for @forgotRepeat.
  ///
  /// In pt, this message translates to:
  /// **'Repetir nova password'**
  String get forgotRepeat;

  /// No description provided for @forgotMismatch.
  ///
  /// In pt, this message translates to:
  /// **'As passwords não coincidem'**
  String get forgotMismatch;

  /// No description provided for @forgotSave.
  ///
  /// In pt, this message translates to:
  /// **'Guardar nova password'**
  String get forgotSave;

  /// No description provided for @forgotSend.
  ///
  /// In pt, this message translates to:
  /// **'Enviar código'**
  String get forgotSend;

  /// No description provided for @forgotResend.
  ///
  /// In pt, this message translates to:
  /// **'Não recebi — enviar outro código'**
  String get forgotResend;

  /// No description provided for @accountTitle.
  ///
  /// In pt, this message translates to:
  /// **'A minha conta'**
  String get accountTitle;

  /// No description provided for @roleAdmin.
  ///
  /// In pt, this message translates to:
  /// **'Administrador'**
  String get roleAdmin;

  /// No description provided for @roleUser.
  ///
  /// In pt, this message translates to:
  /// **'Utilizador'**
  String get roleUser;

  /// No description provided for @accountDeleteSection.
  ///
  /// In pt, this message translates to:
  /// **'Apagar a conta'**
  String get accountDeleteSection;

  /// No description provided for @accountDeleteExplain.
  ///
  /// In pt, this message translates to:
  /// **'Apaga de vez a tua conta e os teus ficheiros pessoais, incluindo o Lixo, os favoritos, os links e as pastas que partilhaste. O que puseste no espaço partilhado fica, porque é de todos. Não dá para desfazer.'**
  String get accountDeleteExplain;

  /// No description provided for @accountDelete.
  ///
  /// In pt, this message translates to:
  /// **'Apagar conta'**
  String get accountDelete;

  /// No description provided for @accountTypePassword.
  ///
  /// In pt, this message translates to:
  /// **'Escreve a tua password'**
  String get accountTypePassword;

  /// No description provided for @accountDeleteConfirm.
  ///
  /// In pt, this message translates to:
  /// **'Apagar a conta de vez?'**
  String get accountDeleteConfirm;

  /// No description provided for @accountDeleteConfirmText.
  ///
  /// In pt, this message translates to:
  /// **'Para confirmar, escreve a tua password.'**
  String get accountDeleteConfirmText;

  /// No description provided for @quickAccessTitle.
  ///
  /// In pt, this message translates to:
  /// **'Acesso rápido'**
  String get quickAccessTitle;

  /// No description provided for @quickRecent.
  ///
  /// In pt, this message translates to:
  /// **'Recentes'**
  String get quickRecent;

  /// No description provided for @quickFavorites.
  ///
  /// In pt, this message translates to:
  /// **'Favoritos'**
  String get quickFavorites;

  /// No description provided for @quickNoFiles.
  ///
  /// In pt, this message translates to:
  /// **'Ainda não há ficheiros.'**
  String get quickNoFiles;

  /// No description provided for @quickNoFavorites.
  ///
  /// In pt, this message translates to:
  /// **'Ainda não tens favoritos. No menu de um ficheiro ou pasta, usa \"Adicionar aos favoritos\".'**
  String get quickNoFavorites;

  /// No description provided for @linkCopied.
  ///
  /// In pt, this message translates to:
  /// **'Link copiado'**
  String get linkCopied;

  /// No description provided for @linkRevokeTitle.
  ///
  /// In pt, this message translates to:
  /// **'Revogar link?'**
  String get linkRevokeTitle;

  /// No description provided for @linkRevoke.
  ///
  /// In pt, this message translates to:
  /// **'Revogar'**
  String get linkRevoke;

  /// No description provided for @linkRevoked.
  ///
  /// In pt, this message translates to:
  /// **'Link revogado'**
  String get linkRevoked;

  /// No description provided for @myLinksTitle.
  ///
  /// In pt, this message translates to:
  /// **'Os meus links'**
  String get myLinksTitle;

  /// No description provided for @linkCopy.
  ///
  /// In pt, this message translates to:
  /// **'Copiar link'**
  String get linkCopy;

  /// No description provided for @linkNoEnd.
  ///
  /// In pt, this message translates to:
  /// **'sem fim'**
  String get linkNoEnd;

  /// No description provided for @linkExpired.
  ///
  /// In pt, this message translates to:
  /// **'expirado'**
  String get linkExpired;

  /// No description provided for @linkWithPassword.
  ///
  /// In pt, this message translates to:
  /// **'com password'**
  String get linkWithPassword;

  /// No description provided for @linkRevokeText.
  ///
  /// In pt, this message translates to:
  /// **'Quem tiver o link de \"{name}\" deixa de conseguir abri-lo.'**
  String linkRevokeText(String name);

  /// No description provided for @linkExpiresOn.
  ///
  /// In pt, this message translates to:
  /// **'expira a {date}'**
  String linkExpiresOn(String date);

  /// No description provided for @myLinksEmpty.
  ///
  /// In pt, this message translates to:
  /// **'Ainda não criaste links. Num ficheiro ou pasta, usa \"Partilhar link\".'**
  String get myLinksEmpty;

  /// No description provided for @linkCreate.
  ///
  /// In pt, this message translates to:
  /// **'Criar link'**
  String get linkCreate;

  /// No description provided for @linkWhoCanSee.
  ///
  /// In pt, this message translates to:
  /// **'Quem tiver o link pode ver e descarregar, sem conta.'**
  String get linkWhoCanSee;

  /// No description provided for @linkValidity.
  ///
  /// In pt, this message translates to:
  /// **'Validade'**
  String get linkValidity;

  /// No description provided for @linkPasswordOptional.
  ///
  /// In pt, this message translates to:
  /// **'Password (opcional)'**
  String get linkPasswordOptional;

  /// No description provided for @linkPasswordHelp.
  ///
  /// In pt, this message translates to:
  /// **'Se definires, quem abre o link tem de a escrever.'**
  String get linkPasswordHelp;

  /// No description provided for @linkNeverExpires.
  ///
  /// In pt, this message translates to:
  /// **'Não expira.'**
  String get linkNeverExpires;

  /// No description provided for @linkProtected.
  ///
  /// In pt, this message translates to:
  /// **'Protegido por password.'**
  String get linkProtected;

  /// No description provided for @shareTitle.
  ///
  /// In pt, this message translates to:
  /// **'Partilhar \"{name}\"'**
  String shareTitle(String name);

  /// No description provided for @linkExpiresIn.
  ///
  /// In pt, this message translates to:
  /// **'Expira em {time}.'**
  String linkExpiresIn(String time);

  /// No description provided for @linkReachNote.
  ///
  /// In pt, this message translates to:
  /// **'Só funciona para quem consegue chegar ao servidor (hoje: pela Tailscale ou pela rede de casa). Podes revogá-lo em \"Os meus links\".'**
  String get linkReachNote;

  /// No description provided for @folderUp.
  ///
  /// In pt, this message translates to:
  /// **'Pasta acima'**
  String get folderUp;

  /// No description provided for @folderEmpty.
  ///
  /// In pt, this message translates to:
  /// **'Pasta vazia'**
  String get folderEmpty;

  /// No description provided for @linkNeedsPassword.
  ///
  /// In pt, this message translates to:
  /// **'Este link está protegido por password.'**
  String get linkNeedsPassword;

  /// No description provided for @linkOpen.
  ///
  /// In pt, this message translates to:
  /// **'Abrir'**
  String get linkOpen;

  /// No description provided for @shareUsername.
  ///
  /// In pt, this message translates to:
  /// **'Nome de utilizador'**
  String get shareUsername;

  /// No description provided for @shareAction.
  ///
  /// In pt, this message translates to:
  /// **'Partilhar'**
  String get shareAction;

  /// No description provided for @shareCanEdit.
  ///
  /// In pt, this message translates to:
  /// **'Pode editar'**
  String get shareCanEdit;

  /// No description provided for @shareCanEditHelp.
  ///
  /// In pt, this message translates to:
  /// **'Enviar, mudar o nome e apagar. Desligado: só ver e descarregar.'**
  String get shareCanEditHelp;

  /// No description provided for @shareWithAccess.
  ///
  /// In pt, this message translates to:
  /// **'Com acesso'**
  String get shareWithAccess;

  /// No description provided for @shareNobody.
  ///
  /// In pt, this message translates to:
  /// **'Ainda ninguém.'**
  String get shareNobody;

  /// No description provided for @shareViewOnly.
  ///
  /// In pt, this message translates to:
  /// **'Só ver'**
  String get shareViewOnly;

  /// No description provided for @shareRemoveAccess.
  ///
  /// In pt, this message translates to:
  /// **'Retirar acesso a {user}'**
  String shareRemoveAccess(String user);

  /// No description provided for @storageCloudQuota.
  ///
  /// In pt, this message translates to:
  /// **'Quota da cloud'**
  String get storageCloudQuota;

  /// No description provided for @storageTitle.
  ///
  /// In pt, this message translates to:
  /// **'Armazenamento'**
  String get storageTitle;

  /// No description provided for @refresh.
  ///
  /// In pt, this message translates to:
  /// **'Atualizar'**
  String get refresh;

  /// No description provided for @storageLocal.
  ///
  /// In pt, this message translates to:
  /// **'Local'**
  String get storageLocal;

  /// No description provided for @storageServerFolder.
  ///
  /// In pt, this message translates to:
  /// **'Pasta no servidor'**
  String get storageServerFolder;

  /// No description provided for @storageServerDisk.
  ///
  /// In pt, this message translates to:
  /// **'Disco do servidor'**
  String get storageServerDisk;

  /// No description provided for @storageOthers.
  ///
  /// In pt, this message translates to:
  /// **'Outros'**
  String get storageOthers;

  /// No description provided for @storageFree.
  ///
  /// In pt, this message translates to:
  /// **'Livre'**
  String get storageFree;

  /// No description provided for @storageTotal.
  ///
  /// In pt, this message translates to:
  /// **'Total'**
  String get storageTotal;

  /// No description provided for @storageEditCloudQuota.
  ///
  /// In pt, this message translates to:
  /// **'Alterar quota da cloud'**
  String get storageEditCloudQuota;

  /// No description provided for @storageFiles.
  ///
  /// In pt, this message translates to:
  /// **'Ficheiros'**
  String get storageFiles;

  /// No description provided for @storagePersonalSpaces.
  ///
  /// In pt, this message translates to:
  /// **'Espaços pessoais'**
  String get storagePersonalSpaces;

  /// No description provided for @storageSharedSpace.
  ///
  /// In pt, this message translates to:
  /// **'Espaço partilhado'**
  String get storageSharedSpace;

  /// No description provided for @storageUsers.
  ///
  /// In pt, this message translates to:
  /// **'Utilizadores'**
  String get storageUsers;

  /// No description provided for @storageMySpace.
  ///
  /// In pt, this message translates to:
  /// **'O meu espaço'**
  String get storageMySpace;

  /// No description provided for @storagePerUser.
  ///
  /// In pt, this message translates to:
  /// **'Por utilizador'**
  String get storagePerUser;

  /// No description provided for @storageUsed.
  ///
  /// In pt, this message translates to:
  /// **'Ocupado'**
  String get storageUsed;

  /// No description provided for @storageQuotaInvalid.
  ///
  /// In pt, this message translates to:
  /// **'Indica um valor em GB maior que 0'**
  String get storageQuotaInvalid;

  /// No description provided for @storageLimit.
  ///
  /// In pt, this message translates to:
  /// **'Limite'**
  String get storageLimit;

  /// No description provided for @storageNoLimit.
  ///
  /// In pt, this message translates to:
  /// **'Sem limite'**
  String get storageNoLimit;

  /// No description provided for @save.
  ///
  /// In pt, this message translates to:
  /// **'Guardar'**
  String get save;

  /// No description provided for @storageStatus.
  ///
  /// In pt, this message translates to:
  /// **'Estado'**
  String get storageStatus;

  /// No description provided for @storageAvailable.
  ///
  /// In pt, this message translates to:
  /// **'Disponível'**
  String get storageAvailable;

  /// No description provided for @storageUserQuota.
  ///
  /// In pt, this message translates to:
  /// **'Quota de {user}'**
  String storageUserQuota(String user);

  /// No description provided for @storageEditUserQuota.
  ///
  /// In pt, this message translates to:
  /// **'Alterar quota de {user}'**
  String storageEditUserQuota(String user);

  /// No description provided for @storageFileCount.
  ///
  /// In pt, this message translates to:
  /// **'{count} ficheiro(s)'**
  String storageFileCount(int count);

  /// No description provided for @storageUpdatedAt.
  ///
  /// In pt, this message translates to:
  /// **'Atualizado às {time}'**
  String storageUpdatedAt(String time);

  /// No description provided for @storageUsedNoLimit.
  ///
  /// In pt, this message translates to:
  /// **'{used} · sem limite'**
  String storageUsedNoLimit(String used);

  /// No description provided for @storageUsedOf.
  ///
  /// In pt, this message translates to:
  /// **'{used} de {total} ({percent}%)'**
  String storageUsedOf(String used, String total, int percent);

  /// No description provided for @trashDeleteForever.
  ///
  /// In pt, this message translates to:
  /// **'Apagar de vez'**
  String get trashDeleteForever;

  /// No description provided for @trashDeleteConfirm.
  ///
  /// In pt, this message translates to:
  /// **'Apagar de vez?'**
  String get trashDeleteConfirm;

  /// No description provided for @trashEmptyConfirm.
  ///
  /// In pt, this message translates to:
  /// **'Esvaziar o Lixo?'**
  String get trashEmptyConfirm;

  /// No description provided for @trashEmptyText.
  ///
  /// In pt, this message translates to:
  /// **'Todos os itens do Lixo serão apagados do servidor. Não é possível desfazer.'**
  String get trashEmptyText;

  /// No description provided for @trashEmptied.
  ///
  /// In pt, this message translates to:
  /// **'Lixo esvaziado'**
  String get trashEmptied;

  /// No description provided for @trashIsEmpty.
  ///
  /// In pt, this message translates to:
  /// **'O Lixo está vazio'**
  String get trashIsEmpty;

  /// No description provided for @trashRoot.
  ///
  /// In pt, this message translates to:
  /// **'raiz'**
  String get trashRoot;

  /// No description provided for @deselectAll.
  ///
  /// In pt, this message translates to:
  /// **'Desmarcar tudo'**
  String get deselectAll;

  /// No description provided for @selectAll.
  ///
  /// In pt, this message translates to:
  /// **'Selecionar tudo'**
  String get selectAll;

  /// No description provided for @trashRestore.
  ///
  /// In pt, this message translates to:
  /// **'Restaurar'**
  String get trashRestore;

  /// No description provided for @trashEmpty.
  ///
  /// In pt, this message translates to:
  /// **'Esvaziar o Lixo'**
  String get trashEmpty;

  /// No description provided for @trashAutoDeleteUnknown.
  ///
  /// In pt, this message translates to:
  /// **'Os itens são apagados de vez automaticamente passado algum tempo.'**
  String get trashAutoDeleteUnknown;

  /// No description provided for @trashRestored.
  ///
  /// In pt, this message translates to:
  /// **'{count} item(s) restaurado(s)'**
  String trashRestored(int count);

  /// No description provided for @trashDeleteText.
  ///
  /// In pt, this message translates to:
  /// **'{count} item(s) serão apagados do servidor. Não é possível desfazer.'**
  String trashDeleteText(int count);

  /// No description provided for @trashDeleted.
  ///
  /// In pt, this message translates to:
  /// **'{count} item(s) apagado(s) de vez'**
  String trashDeleted(int count);

  /// No description provided for @trashAutoDelete.
  ///
  /// In pt, this message translates to:
  /// **'Os itens são apagados de vez automaticamente {time} depois de irem para o Lixo.'**
  String trashAutoDelete(String time);

  /// No description provided for @trashItemDetails.
  ///
  /// In pt, this message translates to:
  /// **'{details} · estava em {where}\nApagado de vez dentro de {time}'**
  String trashItemDetails(String details, String where, String time);

  /// No description provided for @selectedCount.
  ///
  /// In pt, this message translates to:
  /// **'{count} selecionado(s)'**
  String selectedCount(int count);

  /// No description provided for @trashTitle.
  ///
  /// In pt, this message translates to:
  /// **'Lixo ({space})'**
  String trashTitle(String space);

  /// No description provided for @spacePersonalLower.
  ///
  /// In pt, this message translates to:
  /// **'pessoal'**
  String get spacePersonalLower;

  /// No description provided for @spaceSharedLower.
  ///
  /// In pt, this message translates to:
  /// **'partilhado'**
  String get spaceSharedLower;

  /// No description provided for @previous.
  ///
  /// In pt, this message translates to:
  /// **'Anterior'**
  String get previous;

  /// No description provided for @next.
  ///
  /// In pt, this message translates to:
  /// **'Seguinte'**
  String get next;

  /// No description provided for @viewerCantOpen.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível abrir este ficheiro'**
  String get viewerCantOpen;

  /// No description provided for @viewerCantOpenImage.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível abrir a imagem'**
  String get viewerCantOpenImage;

  /// No description provided for @viewerWatchVideo.
  ///
  /// In pt, this message translates to:
  /// **'Ver vídeo'**
  String get viewerWatchVideo;

  /// No description provided for @viewerPosition.
  ///
  /// In pt, this message translates to:
  /// **'{index} de {total}'**
  String viewerPosition(int index, int total);

  /// No description provided for @videoCantPlay.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível reproduzir o vídeo'**
  String get videoCantPlay;

  /// No description provided for @videoPause.
  ///
  /// In pt, this message translates to:
  /// **'Pausa'**
  String get videoPause;

  /// No description provided for @videoPlay.
  ///
  /// In pt, this message translates to:
  /// **'Reproduzir'**
  String get videoPlay;

  /// No description provided for @backupNoAccessSnack.
  ///
  /// In pt, this message translates to:
  /// **'Sem acesso às fotos, o backup não pode ser ligado.'**
  String get backupNoAccessSnack;

  /// No description provided for @settings.
  ///
  /// In pt, this message translates to:
  /// **'Definições'**
  String get settings;

  /// No description provided for @backupTitle.
  ///
  /// In pt, this message translates to:
  /// **'Backup de fotos'**
  String get backupTitle;

  /// No description provided for @backupIndicator.
  ///
  /// In pt, this message translates to:
  /// **'Backup de fotos: faltam {count}'**
  String backupIndicator(int count);

  /// No description provided for @backupAuto.
  ///
  /// In pt, this message translates to:
  /// **'Backup automático'**
  String get backupAuto;

  /// No description provided for @backupAppNoAccess.
  ///
  /// In pt, this message translates to:
  /// **'A app não tem acesso às fotos'**
  String get backupAppNoAccess;

  /// No description provided for @backupGrantAccess.
  ///
  /// In pt, this message translates to:
  /// **'Dar acesso'**
  String get backupGrantAccess;

  /// No description provided for @backupLimited.
  ///
  /// In pt, this message translates to:
  /// **'Acesso só a algumas fotos'**
  String get backupLimited;

  /// No description provided for @backupLimitedHelp.
  ///
  /// In pt, this message translates to:
  /// **'Só as fotos que escolheste ao dar acesso entram no backup.'**
  String get backupLimitedHelp;

  /// No description provided for @backupOptions.
  ///
  /// In pt, this message translates to:
  /// **'Opções'**
  String get backupOptions;

  /// No description provided for @backupIncludeVideos.
  ///
  /// In pt, this message translates to:
  /// **'Incluir vídeos'**
  String get backupIncludeVideos;

  /// No description provided for @backupMobileData.
  ///
  /// In pt, this message translates to:
  /// **'Usar dados móveis'**
  String get backupMobileData;

  /// No description provided for @backupMobileDataHelp.
  ///
  /// In pt, this message translates to:
  /// **'Desligado: só envia com Wi-Fi.'**
  String get backupMobileDataHelp;

  /// No description provided for @backupAlbums.
  ///
  /// In pt, this message translates to:
  /// **'Álbuns a copiar'**
  String get backupAlbums;

  /// No description provided for @backupNoAlbums.
  ///
  /// In pt, this message translates to:
  /// **'Nenhum álbum encontrado.'**
  String get backupNoAlbums;

  /// No description provided for @backupRunNow.
  ///
  /// In pt, this message translates to:
  /// **'Fazer backup agora'**
  String get backupRunNow;

  /// No description provided for @backupNoAccess.
  ///
  /// In pt, this message translates to:
  /// **'Sem acesso às fotos'**
  String get backupNoAccess;

  /// No description provided for @backupSessionExpired.
  ///
  /// In pt, this message translates to:
  /// **'Sessão expirada'**
  String get backupSessionExpired;

  /// No description provided for @backupStoppedError.
  ///
  /// In pt, this message translates to:
  /// **'O backup parou com um erro'**
  String get backupStoppedError;

  /// No description provided for @backupNeverRan.
  ///
  /// In pt, this message translates to:
  /// **'Ainda não correu'**
  String get backupNeverRan;

  /// No description provided for @backupAllCopied.
  ///
  /// In pt, this message translates to:
  /// **'Tudo copiado'**
  String get backupAllCopied;

  /// No description provided for @agoNow.
  ///
  /// In pt, this message translates to:
  /// **'agora mesmo'**
  String get agoNow;

  /// No description provided for @backupAutoHelp.
  ///
  /// In pt, this message translates to:
  /// **'Copia as fotos e vídeos do telemóvel para \"{folder}\", por ano e mês.'**
  String backupAutoHelp(String folder);

  /// No description provided for @backupBackgroundNote.
  ///
  /// In pt, this message translates to:
  /// **'Com a app fechada, o Android faz o backup mais ou menos de 30 em 30 minutos, quando há rede e bateria suficiente. Ao abrir a app, faz logo uma passagem. Se um envio ficar a meio, continua de onde parou.'**
  String get backupBackgroundNote;

  /// No description provided for @backupAlbumCount.
  ///
  /// In pt, this message translates to:
  /// **'{count} itens'**
  String backupAlbumCount(int count);

  /// No description provided for @backupCurrentProgress.
  ///
  /// In pt, this message translates to:
  /// **'{name} · {sent} de {size}'**
  String backupCurrentProgress(String name, String sent, String size);

  /// No description provided for @backupLastCheck.
  ///
  /// In pt, this message translates to:
  /// **'Última verificação: {when}'**
  String backupLastCheck(String when);

  /// No description provided for @backupNotCopied.
  ///
  /// In pt, this message translates to:
  /// **'Não copiados ({count}):'**
  String backupNotCopied(int count);

  /// No description provided for @backupCopying.
  ///
  /// In pt, this message translates to:
  /// **'A copiar {current} de {total}'**
  String backupCopying(int current, int total);

  /// No description provided for @backupWaitingWifi.
  ///
  /// In pt, this message translates to:
  /// **'À espera de Wi-Fi{pending}'**
  String backupWaitingWifi(String pending);

  /// No description provided for @backupNoServer.
  ///
  /// In pt, this message translates to:
  /// **'Sem ligação ao servidor{pending}'**
  String backupNoServer(String pending);

  /// No description provided for @backupRemaining.
  ///
  /// In pt, this message translates to:
  /// **'Faltam {count} — continua na próxima passagem'**
  String backupRemaining(int count);

  /// No description provided for @backupPending.
  ///
  /// In pt, this message translates to:
  /// **' ({count} por copiar)'**
  String backupPending(int count);

  /// No description provided for @agoMinutes.
  ///
  /// In pt, this message translates to:
  /// **'há {count} min'**
  String agoMinutes(int count);

  /// No description provided for @agoHours.
  ///
  /// In pt, this message translates to:
  /// **'há {count} h'**
  String agoHours(int count);

  /// No description provided for @agoDays.
  ///
  /// In pt, this message translates to:
  /// **'há {count} dia(s)'**
  String agoDays(int count);

  /// No description provided for @backupUnexpected.
  ///
  /// In pt, this message translates to:
  /// **'Erro inesperado: {error}'**
  String backupUnexpected(String error);

  /// No description provided for @backupOtherAccount.
  ///
  /// In pt, this message translates to:
  /// **'A app tem outra conta aberta. Liga o backup outra vez.'**
  String get backupOtherAccount;

  /// No description provided for @backupNoAccessDot.
  ///
  /// In pt, this message translates to:
  /// **'A app não tem acesso às fotos.'**
  String get backupNoAccessDot;

  /// No description provided for @backupGone.
  ///
  /// In pt, this message translates to:
  /// **'{name} (já não existe no telemóvel)'**
  String backupGone(String name);

  /// No description provided for @backupFileError.
  ///
  /// In pt, this message translates to:
  /// **'{name} ({error})'**
  String backupFileError(String name, String error);

  /// No description provided for @backupCantRead.
  ///
  /// In pt, this message translates to:
  /// **'{name} (não foi possível ler: {error})'**
  String backupCantRead(String name, String error);

  /// No description provided for @backupSessionExpiredLong.
  ///
  /// In pt, this message translates to:
  /// **'A sessão expirou. Entra outra vez na app.'**
  String get backupSessionExpiredLong;

  /// No description provided for @backupNoServerLong.
  ///
  /// In pt, this message translates to:
  /// **'Sem ligação ao servidor. Tenta outra vez mais tarde.'**
  String get backupNoServerLong;

  /// No description provided for @leaveFolderTitle.
  ///
  /// In pt, this message translates to:
  /// **'Sair da pasta?'**
  String get leaveFolderTitle;

  /// No description provided for @leave.
  ///
  /// In pt, this message translates to:
  /// **'Sair'**
  String get leave;

  /// No description provided for @uploadBusy.
  ///
  /// In pt, this message translates to:
  /// **'Já há um envio a decorrer. Espera que termine.'**
  String get uploadBusy;

  /// No description provided for @downloadZip.
  ///
  /// In pt, this message translates to:
  /// **'Descarregar em ZIP'**
  String get downloadZip;

  /// No description provided for @favoriteRemove.
  ///
  /// In pt, this message translates to:
  /// **'Remover dos favoritos'**
  String get favoriteRemove;

  /// No description provided for @favoriteAdd.
  ///
  /// In pt, this message translates to:
  /// **'Adicionar aos favoritos'**
  String get favoriteAdd;

  /// No description provided for @shareWithPeople.
  ///
  /// In pt, this message translates to:
  /// **'Partilhar com pessoas'**
  String get shareWithPeople;

  /// No description provided for @shareLink.
  ///
  /// In pt, this message translates to:
  /// **'Partilhar link'**
  String get shareLink;

  /// No description provided for @rename.
  ///
  /// In pt, this message translates to:
  /// **'Mudar o nome'**
  String get rename;

  /// No description provided for @copy.
  ///
  /// In pt, this message translates to:
  /// **'Copiar'**
  String get copy;

  /// No description provided for @cut.
  ///
  /// In pt, this message translates to:
  /// **'Cortar (mover)'**
  String get cut;

  /// No description provided for @select.
  ///
  /// In pt, this message translates to:
  /// **'Selecionar'**
  String get select;

  /// No description provided for @zipTooBig.
  ///
  /// In pt, this message translates to:
  /// **'ZIP demasiado grande para guardar no telemóvel (máx. 300 MB, por agora).'**
  String get zipTooBig;

  /// No description provided for @fileTooBig.
  ///
  /// In pt, this message translates to:
  /// **'Ficheiro demasiado grande para guardar no telemóvel (máx. 300 MB, por agora).'**
  String get fileTooBig;

  /// No description provided for @deleteConfirm.
  ///
  /// In pt, this message translates to:
  /// **'Apagar?'**
  String get deleteConfirm;

  /// No description provided for @deleteGoesToTrash.
  ///
  /// In pt, this message translates to:
  /// **'Vai para o Lixo, de onde o podes restaurar.'**
  String get deleteGoesToTrash;

  /// No description provided for @delete.
  ///
  /// In pt, this message translates to:
  /// **'Apagar'**
  String get delete;

  /// No description provided for @viewTrash.
  ///
  /// In pt, this message translates to:
  /// **'Ver Lixo'**
  String get viewTrash;

  /// No description provided for @uploading.
  ///
  /// In pt, this message translates to:
  /// **'A enviar'**
  String get uploading;

  /// No description provided for @downloading.
  ///
  /// In pt, this message translates to:
  /// **'A descarregar'**
  String get downloading;

  /// No description provided for @downloadZipShort.
  ///
  /// In pt, this message translates to:
  /// **'Descarregar (ZIP)'**
  String get downloadZipShort;

  /// No description provided for @deleteSelected.
  ///
  /// In pt, this message translates to:
  /// **'Apagar selecionados'**
  String get deleteSelected;

  /// No description provided for @sort.
  ///
  /// In pt, this message translates to:
  /// **'Ordenar'**
  String get sort;

  /// No description provided for @ascending.
  ///
  /// In pt, this message translates to:
  /// **'Crescente'**
  String get ascending;

  /// No description provided for @descending.
  ///
  /// In pt, this message translates to:
  /// **'Decrescente'**
  String get descending;

  /// No description provided for @view.
  ///
  /// In pt, this message translates to:
  /// **'Ver'**
  String get view;

  /// No description provided for @newFolder.
  ///
  /// In pt, this message translates to:
  /// **'Nova pasta'**
  String get newFolder;

  /// No description provided for @uploadFolder.
  ///
  /// In pt, this message translates to:
  /// **'Enviar pasta'**
  String get uploadFolder;

  /// No description provided for @search.
  ///
  /// In pt, this message translates to:
  /// **'Pesquisar'**
  String get search;

  /// No description provided for @recentAndFavorites.
  ///
  /// In pt, this message translates to:
  /// **'Recentes e favoritos'**
  String get recentAndFavorites;

  /// No description provided for @moreOptions.
  ///
  /// In pt, this message translates to:
  /// **'Mais opções'**
  String get moreOptions;

  /// No description provided for @navFiles.
  ///
  /// In pt, this message translates to:
  /// **'Ficheiros'**
  String get navFiles;

  /// No description provided for @navMore.
  ///
  /// In pt, this message translates to:
  /// **'Mais'**
  String get navMore;

  /// No description provided for @onboardingSkip.
  ///
  /// In pt, this message translates to:
  /// **'Saltar'**
  String get onboardingSkip;

  /// No description provided for @onboardingNext.
  ///
  /// In pt, this message translates to:
  /// **'Seguinte'**
  String get onboardingNext;

  /// No description provided for @onboardingStart.
  ///
  /// In pt, this message translates to:
  /// **'Começar'**
  String get onboardingStart;

  /// No description provided for @onboardingHelp.
  ///
  /// In pt, this message translates to:
  /// **'Como usar a Meu Cloud'**
  String get onboardingHelp;

  /// No description provided for @onboardingStep.
  ///
  /// In pt, this message translates to:
  /// **'Passo {current} de {total}'**
  String onboardingStep(int current, int total);

  /// No description provided for @onboardingWelcomeTitle.
  ///
  /// In pt, this message translates to:
  /// **'Bem-vindo à Meu Cloud'**
  String get onboardingWelcomeTitle;

  /// No description provided for @onboardingWelcomeBody.
  ///
  /// In pt, this message translates to:
  /// **'Os teus ficheiros ficam no teu servidor, em tua casa, e não na nuvem de outra empresa. Chegas-lhes daqui, do telemóvel ou do browser.'**
  String get onboardingWelcomeBody;

  /// No description provided for @onboardingFilesTitle.
  ///
  /// In pt, this message translates to:
  /// **'Enviar e organizar'**
  String get onboardingFilesTitle;

  /// No description provided for @onboardingFilesBody.
  ///
  /// In pt, this message translates to:
  /// **'Toca em «Enviar» para guardar ficheiros e cria pastas para os arrumar. Em cima escolhes o espaço: Pessoal (só teu), Partilhado (de todos na cloud) ou Comigo (o que partilharam contigo).'**
  String get onboardingFilesBody;

  /// No description provided for @onboardingPhotosTitle.
  ///
  /// In pt, this message translates to:
  /// **'As tuas fotos'**
  String get onboardingPhotosTitle;

  /// No description provided for @onboardingPhotosBody.
  ///
  /// In pt, this message translates to:
  /// **'No separador «Fotos» vês as tuas fotos e vídeos por data e num mapa, pelo sítio onde foram tiradas.'**
  String get onboardingPhotosBody;

  /// No description provided for @onboardingPhotosBackup.
  ///
  /// In pt, this message translates to:
  /// **'Neste telemóvel, as fotos novas podem ir sozinhas para a cloud: liga em Mais → Backup de fotos.'**
  String get onboardingPhotosBackup;

  /// No description provided for @onboardingShareTitle.
  ///
  /// In pt, this message translates to:
  /// **'Partilhar'**
  String get onboardingShareTitle;

  /// No description provided for @onboardingShareBody.
  ///
  /// In pt, this message translates to:
  /// **'No menu de um ficheiro ou pasta (toque longo ou ⋮): cria um link para quem não tem conta, com validade e password, pede ficheiros a alguém, ou partilha uma pasta com pessoas da cloud.'**
  String get onboardingShareBody;

  /// No description provided for @onboardingAdminTitle.
  ///
  /// In pt, this message translates to:
  /// **'Tu geres o servidor'**
  String get onboardingAdminTitle;

  /// No description provided for @onboardingAdminBody.
  ///
  /// In pt, this message translates to:
  /// **'Em Mais → Definições do servidor vês o espaço e a saúde dos discos, configuras o backup para fora de casa e o acesso pela internet. Tudo pela app.'**
  String get onboardingAdminBody;

  /// No description provided for @moreSharing.
  ///
  /// In pt, this message translates to:
  /// **'Partilha'**
  String get moreSharing;

  /// No description provided for @moreTools.
  ///
  /// In pt, this message translates to:
  /// **'Ferramentas'**
  String get moreTools;

  /// No description provided for @moreAccount.
  ///
  /// In pt, this message translates to:
  /// **'Conta'**
  String get moreAccount;

  /// No description provided for @trash.
  ///
  /// In pt, this message translates to:
  /// **'Lixo'**
  String get trash;

  /// No description provided for @searchMoreResults.
  ///
  /// In pt, this message translates to:
  /// **'Há mais resultados. Escreve mais palavras para afinar a pesquisa.'**
  String get searchMoreResults;

  /// No description provided for @cancelSelection.
  ///
  /// In pt, this message translates to:
  /// **'Cancelar seleção'**
  String get cancelSelection;

  /// No description provided for @closeSearch.
  ///
  /// In pt, this message translates to:
  /// **'Fechar pesquisa'**
  String get closeSearch;

  /// No description provided for @searchEverywhere.
  ///
  /// In pt, this message translates to:
  /// **'Pesquisar em todo o espaço'**
  String get searchEverywhere;

  /// No description provided for @clear.
  ///
  /// In pt, this message translates to:
  /// **'Limpar'**
  String get clear;

  /// No description provided for @spaceIncoming.
  ///
  /// In pt, this message translates to:
  /// **'Comigo'**
  String get spaceIncoming;

  /// No description provided for @upload.
  ///
  /// In pt, this message translates to:
  /// **'Enviar'**
  String get upload;

  /// No description provided for @noSharesWithMe.
  ///
  /// In pt, this message translates to:
  /// **'Ainda ninguém partilhou pastas contigo.'**
  String get noSharesWithMe;

  /// No description provided for @leaveFolder.
  ///
  /// In pt, this message translates to:
  /// **'Sair da pasta'**
  String get leaveFolder;

  /// No description provided for @searchHint.
  ///
  /// In pt, this message translates to:
  /// **'Escreve para pesquisar nesta pasta e nas subpastas'**
  String get searchHint;

  /// No description provided for @dropHint.
  ///
  /// In pt, this message translates to:
  /// **'Ficheiros e pastas (com as subpastas)'**
  String get dropHint;

  /// No description provided for @kindFolder.
  ///
  /// In pt, this message translates to:
  /// **'Pasta'**
  String get kindFolder;

  /// No description provided for @kindFile.
  ///
  /// In pt, this message translates to:
  /// **'Ficheiro'**
  String get kindFile;

  /// No description provided for @pasteHere.
  ///
  /// In pt, this message translates to:
  /// **'Colar aqui'**
  String get pasteHere;

  /// No description provided for @favorite.
  ///
  /// In pt, this message translates to:
  /// **'Favorito'**
  String get favorite;

  /// No description provided for @moreActions.
  ///
  /// In pt, this message translates to:
  /// **'Mais ações'**
  String get moreActions;

  /// No description provided for @newName.
  ///
  /// In pt, this message translates to:
  /// **'Novo nome'**
  String get newName;

  /// No description provided for @create.
  ///
  /// In pt, this message translates to:
  /// **'Criar'**
  String get create;

  /// No description provided for @favoriteRemoved.
  ///
  /// In pt, this message translates to:
  /// **'\"{name}\" saiu dos favoritos'**
  String favoriteRemoved(String name);

  /// No description provided for @favoriteAdded.
  ///
  /// In pt, this message translates to:
  /// **'\"{name}\" adicionado aos favoritos'**
  String favoriteAdded(String name);

  /// No description provided for @itemsMoved.
  ///
  /// In pt, this message translates to:
  /// **'{count} item(s) movido(s)'**
  String itemsMoved(int count);

  /// No description provided for @itemsCopied.
  ///
  /// In pt, this message translates to:
  /// **'{count} item(s) copiado(s)'**
  String itemsCopied(int count);

  /// No description provided for @leaveFolderText.
  ///
  /// In pt, this message translates to:
  /// **'Deixas de ver \"{name}\". {owner} pode voltar a partilhá-la.'**
  String leaveFolderText(String name, String owner);

  /// No description provided for @cantReadPicked.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível ler os ficheiros escolhidos: {error}'**
  String cantReadPicked(String error);

  /// No description provided for @cantReadFolder.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível ler a pasta: {error}'**
  String cantReadFolder(String error);

  /// No description provided for @cantReadDropped.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível ler o que foi largado: {error}'**
  String cantReadDropped(String error);

  /// No description provided for @cantUpload.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível enviar: {error}'**
  String cantUpload(String error);

  /// No description provided for @filesUploaded.
  ///
  /// In pt, this message translates to:
  /// **'{count} ficheiro(s) enviado(s)'**
  String filesUploaded(int count);

  /// No description provided for @emptyFoldersCreated.
  ///
  /// In pt, this message translates to:
  /// **'{count} pasta(s) vazia(s) criada(s)'**
  String emptyFoldersCreated(int count);

  /// No description provided for @andMore.
  ///
  /// In pt, this message translates to:
  /// **' e mais {count}'**
  String andMore(int count);

  /// No description provided for @uploadErrors.
  ///
  /// In pt, this message translates to:
  /// **'{count} com erro: \"{path}\" ({error}){more}'**
  String uploadErrors(int count, String path, String error, String more);

  /// No description provided for @downloadNamed.
  ///
  /// In pt, this message translates to:
  /// **'Descarregar \"{name}\"'**
  String downloadNamed(String name);

  /// No description provided for @deleteNamed.
  ///
  /// In pt, this message translates to:
  /// **'Apagar \"{name}\"'**
  String deleteNamed(String name);

  /// No description provided for @savedNamed.
  ///
  /// In pt, this message translates to:
  /// **'\"{name}\" guardado'**
  String savedNamed(String name);

  /// No description provided for @folderGoesToTrash.
  ///
  /// In pt, this message translates to:
  /// **'A pasta \"{name}\" vai para o Lixo.'**
  String folderGoesToTrash(String name);

  /// No description provided for @itemGoesToTrash.
  ///
  /// In pt, this message translates to:
  /// **'\"{name}\" vai para o Lixo.'**
  String itemGoesToTrash(String name);

  /// No description provided for @itemsGoToTrash.
  ///
  /// In pt, this message translates to:
  /// **'{count} itens vão para o Lixo.'**
  String itemsGoToTrash(int count);

  /// No description provided for @folderWillBeDeleted.
  ///
  /// In pt, this message translates to:
  /// **'A pasta \"{name}\" vai ser apagada de vez.'**
  String folderWillBeDeleted(String name);

  /// No description provided for @itemWillBeDeleted.
  ///
  /// In pt, this message translates to:
  /// **'\"{name}\" vai ser apagado de vez.'**
  String itemWillBeDeleted(String name);

  /// No description provided for @itemsWillBeDeleted.
  ///
  /// In pt, this message translates to:
  /// **'{count} itens vão ser apagados de vez.'**
  String itemsWillBeDeleted(int count);

  /// No description provided for @folderHasItems.
  ///
  /// In pt, this message translates to:
  /// **'A pasta \"{name}\" tem {count} item(s) dentro. Tudo o que tem dentro também vai para o Lixo.'**
  String folderHasItems(String name, int count);

  /// No description provided for @foldersHaveItems.
  ///
  /// In pt, this message translates to:
  /// **'{count} pastas têm conteúdo ({names}). Tudo o que têm dentro também vai para o Lixo.'**
  String foldersHaveItems(int count, String names);

  /// No description provided for @itemWentToTrash.
  ///
  /// In pt, this message translates to:
  /// **'\"{name}\" foi para o Lixo'**
  String itemWentToTrash(String name);

  /// No description provided for @itemsWentToTrash.
  ///
  /// In pt, this message translates to:
  /// **'{count} itens foram para o Lixo'**
  String itemsWentToTrash(int count);

  /// No description provided for @timeLeft.
  ///
  /// In pt, this message translates to:
  /// **'faltam {time}'**
  String timeLeft(String time);

  /// No description provided for @logout.
  ///
  /// In pt, this message translates to:
  /// **'Sair ({user})'**
  String logout(String user);

  /// No description provided for @searchIn.
  ///
  /// In pt, this message translates to:
  /// **'Pesquisar em \"{folder}\"'**
  String searchIn(String folder);

  /// No description provided for @sharedBy.
  ///
  /// In pt, this message translates to:
  /// **'De {owner} · {access}'**
  String sharedBy(String owner, String access);

  /// No description provided for @accessCanEdit.
  ///
  /// In pt, this message translates to:
  /// **'pode editar'**
  String get accessCanEdit;

  /// No description provided for @accessViewOnly.
  ///
  /// In pt, this message translates to:
  /// **'só ver'**
  String get accessViewOnly;

  /// No description provided for @noResults.
  ///
  /// In pt, this message translates to:
  /// **'Nenhum resultado para \"{query}\"'**
  String noResults(String query);

  /// No description provided for @dropToUpload.
  ///
  /// In pt, this message translates to:
  /// **'Larga para enviar para \"{target}\"'**
  String dropToUpload(String target);

  /// No description provided for @kindFileExt.
  ///
  /// In pt, this message translates to:
  /// **'Ficheiro {ext}'**
  String kindFileExt(String ext);

  /// No description provided for @itemCount.
  ///
  /// In pt, this message translates to:
  /// **'{count} item(s)'**
  String itemCount(int count);

  /// No description provided for @itemsToMove.
  ///
  /// In pt, this message translates to:
  /// **'{count} item(s) para mover'**
  String itemsToMove(int count);

  /// No description provided for @itemsToCopy.
  ///
  /// In pt, this message translates to:
  /// **'{count} item(s) para copiar'**
  String itemsToCopy(int count);

  /// No description provided for @inFolder.
  ///
  /// In pt, this message translates to:
  /// **'Em {folder} · {size}'**
  String inFolder(String folder, String size);

  /// No description provided for @setupTitle.
  ///
  /// In pt, this message translates to:
  /// **'Configurar o Meu Cloud'**
  String get setupTitle;

  /// No description provided for @setupStep.
  ///
  /// In pt, this message translates to:
  /// **'Passo {current} de {total}'**
  String setupStep(int current, int total);

  /// No description provided for @setupWelcome.
  ///
  /// In pt, this message translates to:
  /// **'Bem-vindo!'**
  String get setupWelcome;

  /// No description provided for @setupCodeExplain.
  ///
  /// In pt, this message translates to:
  /// **'Este servidor ainda não está configurado. Para provar que és tu quem manda nele, escreve o código do servidor. Aparece na janela do servidor ou, se o instalaste, está no ficheiro setup-code.txt (só administradores): Windows C:\\ProgramData\\MeuCloud\\config · Linux: sudo cat /etc/meu-cloud/setup-code.txt · macOS: sudo cat \"/Library/Application Support/MeuCloud/setup-code.txt\"'**
  String get setupCodeExplain;

  /// No description provided for @setupCode.
  ///
  /// In pt, this message translates to:
  /// **'Código do servidor'**
  String get setupCode;

  /// No description provided for @setupContinue.
  ///
  /// In pt, this message translates to:
  /// **'Continuar'**
  String get setupContinue;

  /// No description provided for @setupWhereTitle.
  ///
  /// In pt, this message translates to:
  /// **'Onde guardo os ficheiros?'**
  String get setupWhereTitle;

  /// No description provided for @setupWhereExplain.
  ///
  /// In pt, this message translates to:
  /// **'Escolhe o disco. Já deixei marcado o que me parece melhor: o maior disco que não é o do sistema.'**
  String get setupWhereExplain;

  /// No description provided for @setupOtherFolder.
  ///
  /// In pt, this message translates to:
  /// **'Outra pasta'**
  String get setupOtherFolder;

  /// No description provided for @setupOtherFolderHelp.
  ///
  /// In pt, this message translates to:
  /// **'Para quem quer escolher a pasta exata.'**
  String get setupOtherFolderHelp;

  /// No description provided for @setupFolderPath.
  ///
  /// In pt, this message translates to:
  /// **'Pasta'**
  String get setupFolderPath;

  /// No description provided for @setupFolderPathHint.
  ///
  /// In pt, this message translates to:
  /// **'ex.: D:\\MeuCloud ou /mnt/dados/MeuCloud'**
  String get setupFolderPathHint;

  /// No description provided for @setupPathRequired.
  ///
  /// In pt, this message translates to:
  /// **'Escreve a pasta onde guardar os ficheiros'**
  String get setupPathRequired;

  /// No description provided for @setupSystemDiskWarning.
  ///
  /// In pt, this message translates to:
  /// **'Este é o disco do sistema. Funciona, mas se ele avariar perdes o sistema e os ficheiros ao mesmo tempo. Se tiveres outro disco, é melhor usá-lo.'**
  String get setupSystemDiskWarning;

  /// No description provided for @setupNetworkDiskWarning.
  ///
  /// In pt, this message translates to:
  /// **'Este disco está na rede. Funciona, mas a cloud fica parada sempre que a rede ou esse aparelho falharem.'**
  String get setupNetworkDiskWarning;

  /// No description provided for @setupWillCreate.
  ///
  /// In pt, this message translates to:
  /// **'Os ficheiros vão ficar em {path}'**
  String setupWillCreate(String path);

  /// No description provided for @setupUseThis.
  ///
  /// In pt, this message translates to:
  /// **'Usar este disco'**
  String get setupUseThis;

  /// No description provided for @setupRecommended.
  ///
  /// In pt, this message translates to:
  /// **'Recomendado'**
  String get setupRecommended;

  /// No description provided for @setupSystemDisk.
  ///
  /// In pt, this message translates to:
  /// **'Sistema'**
  String get setupSystemDisk;

  /// No description provided for @setupNetworkDisk.
  ///
  /// In pt, this message translates to:
  /// **'Rede'**
  String get setupNetworkDisk;

  /// No description provided for @setupDiskFree.
  ///
  /// In pt, this message translates to:
  /// **'{free} livres de {total}'**
  String setupDiskFree(String free, String total);

  /// No description provided for @setupAdminTitle.
  ///
  /// In pt, this message translates to:
  /// **'A tua conta'**
  String get setupAdminTitle;

  /// No description provided for @setupAdminExplain.
  ///
  /// In pt, this message translates to:
  /// **'Vais ser o administrador: crias convites para a família e geres o armazenamento.'**
  String get setupAdminExplain;

  /// No description provided for @setupUsernameRule.
  ///
  /// In pt, this message translates to:
  /// **'Pelo menos 3 caracteres'**
  String get setupUsernameRule;

  /// No description provided for @setupEmailOptional.
  ///
  /// In pt, this message translates to:
  /// **'Email (opcional)'**
  String get setupEmailOptional;

  /// No description provided for @setupEmailHelp.
  ///
  /// In pt, this message translates to:
  /// **'Para recuperares a password se a esqueceres.'**
  String get setupEmailHelp;

  /// No description provided for @setupFinish.
  ///
  /// In pt, this message translates to:
  /// **'Criar conta e entrar'**
  String get setupFinish;

  /// No description provided for @migrationTitle.
  ///
  /// In pt, this message translates to:
  /// **'Mudar de disco'**
  String get migrationTitle;

  /// No description provided for @migrationOpen.
  ///
  /// In pt, this message translates to:
  /// **'Mudar de disco'**
  String get migrationOpen;

  /// No description provided for @migrationCurrent.
  ///
  /// In pt, this message translates to:
  /// **'A cloud está em {path}'**
  String migrationCurrent(String path);

  /// No description provided for @migrationExplain.
  ///
  /// In pt, this message translates to:
  /// **'Escolhe o disco novo. O servidor copia tudo, confirma que nada falta e só depois passa a usá-lo. O disco antigo fica intacto: apagas a cópia antiga quando quiseres.'**
  String get migrationExplain;

  /// No description provided for @migrationStart.
  ///
  /// In pt, this message translates to:
  /// **'Mudar para este disco'**
  String get migrationStart;

  /// No description provided for @migrationConfirmTitle.
  ///
  /// In pt, this message translates to:
  /// **'Mudar a cloud de disco?'**
  String get migrationConfirmTitle;

  /// No description provided for @migrationConfirmText.
  ///
  /// In pt, this message translates to:
  /// **'Vou copiar tudo para {path}. Enquanto copia, a cloud fica só de leitura (dá para ver e descarregar, mas não para enviar ou mudar nada).'**
  String migrationConfirmText(String path);

  /// No description provided for @migrationCopying.
  ///
  /// In pt, this message translates to:
  /// **'A copiar…'**
  String get migrationCopying;

  /// No description provided for @migrationVerifying.
  ///
  /// In pt, this message translates to:
  /// **'A confirmar que nada falta…'**
  String get migrationVerifying;

  /// No description provided for @migrationProgress.
  ///
  /// In pt, this message translates to:
  /// **'{copied} de {total} · {files} de {totalFiles} ficheiros'**
  String migrationProgress(
    String copied,
    String total,
    int files,
    int totalFiles,
  );

  /// No description provided for @migrationReadOnlyNote.
  ///
  /// In pt, this message translates to:
  /// **'Até acabar, a cloud está só de leitura.'**
  String get migrationReadOnlyNote;

  /// No description provided for @migrationFailed.
  ///
  /// In pt, this message translates to:
  /// **'A mudança falhou e a cloud ficou no disco antigo: {error}'**
  String migrationFailed(String error);

  /// No description provided for @migrationDone.
  ///
  /// In pt, this message translates to:
  /// **'Feito: a cloud está agora em {path}. A cópia antiga ficou em {old}; apaga-a quando quiseres.'**
  String migrationDone(String path, String old);

  /// No description provided for @migrationFixedByEnv.
  ///
  /// In pt, this message translates to:
  /// **'A cloud está em {path}, definida no STORAGE_DIR (ficheiro .env ou Docker). Para mudar de disco, muda-a lá ou tira o STORAGE_DIR para a gerires aqui.'**
  String migrationFixedByEnv(String path);

  /// No description provided for @diskFolderSubtitle.
  ///
  /// In pt, this message translates to:
  /// **'Disco do servidor · {access}'**
  String diskFolderSubtitle(String access);

  /// No description provided for @deleteOnDiskForever.
  ///
  /// In pt, this message translates to:
  /// **'Esta pasta está num disco do servidor: apagar é definitivo, não vai para o Lixo.'**
  String get deleteOnDiskForever;

  /// No description provided for @itemDeletedForever.
  ///
  /// In pt, this message translates to:
  /// **'\"{name}\" foi apagado de vez'**
  String itemDeletedForever(String name);

  /// No description provided for @itemsDeletedForever.
  ///
  /// In pt, this message translates to:
  /// **'{count} itens apagados de vez'**
  String itemsDeletedForever(int count);

  /// No description provided for @externalTitle.
  ///
  /// In pt, this message translates to:
  /// **'Pastas dos discos'**
  String get externalTitle;

  /// No description provided for @externalAdd.
  ///
  /// In pt, this message translates to:
  /// **'Juntar pasta'**
  String get externalAdd;

  /// No description provided for @externalAddConfirm.
  ///
  /// In pt, this message translates to:
  /// **'Juntar'**
  String get externalAddConfirm;

  /// No description provided for @externalExplain.
  ///
  /// In pt, this message translates to:
  /// **'Pastas que já existem nos discos do servidor (por exemplo, fotos antigas). Ficam onde estão: a cloud não as copia nem apaga. Escolhe quem as vê; aparecem no separador \"Comigo\".'**
  String get externalExplain;

  /// No description provided for @externalEmpty.
  ///
  /// In pt, this message translates to:
  /// **'Ainda não juntaste nenhuma pasta.'**
  String get externalEmpty;

  /// No description provided for @externalUnavailable.
  ///
  /// In pt, this message translates to:
  /// **'O disco desta pasta não está ligado.'**
  String get externalUnavailable;

  /// No description provided for @externalNobody.
  ///
  /// In pt, this message translates to:
  /// **'Ainda ninguém tem acesso'**
  String get externalNobody;

  /// No description provided for @externalPeople.
  ///
  /// In pt, this message translates to:
  /// **'{count} pessoa(s) com acesso'**
  String externalPeople(int count);

  /// No description provided for @externalPickDisk.
  ///
  /// In pt, this message translates to:
  /// **'Escolhe o disco'**
  String get externalPickDisk;

  /// No description provided for @externalUseThisFolder.
  ///
  /// In pt, this message translates to:
  /// **'Usar esta pasta'**
  String get externalUseThisFolder;

  /// No description provided for @externalNoSubfolders.
  ///
  /// In pt, this message translates to:
  /// **'Não há subpastas aqui.'**
  String get externalNoSubfolders;

  /// No description provided for @externalName.
  ///
  /// In pt, this message translates to:
  /// **'Nome na cloud'**
  String get externalName;

  /// No description provided for @externalEveryone.
  ///
  /// In pt, this message translates to:
  /// **'Todas as pessoas'**
  String get externalEveryone;

  /// No description provided for @externalEveryoneNone.
  ///
  /// In pt, this message translates to:
  /// **'Só quem eu escolher'**
  String get externalEveryoneNone;

  /// No description provided for @externalEveryoneView.
  ///
  /// In pt, this message translates to:
  /// **'Todos podem ver'**
  String get externalEveryoneView;

  /// No description provided for @externalEveryoneEdit.
  ///
  /// In pt, this message translates to:
  /// **'Todos podem editar'**
  String get externalEveryoneEdit;

  /// No description provided for @externalFilesStay.
  ///
  /// In pt, this message translates to:
  /// **'Os ficheiros não saem do sítio nem são copiados.'**
  String get externalFilesStay;

  /// No description provided for @externalPerPerson.
  ///
  /// In pt, this message translates to:
  /// **'Pessoa a pessoa'**
  String get externalPerPerson;

  /// No description provided for @externalNoAccess.
  ///
  /// In pt, this message translates to:
  /// **'Sem acesso'**
  String get externalNoAccess;

  /// No description provided for @externalRemove.
  ///
  /// In pt, this message translates to:
  /// **'Tirar da cloud'**
  String get externalRemove;

  /// No description provided for @externalRemoveTitle.
  ///
  /// In pt, this message translates to:
  /// **'Tirar a pasta da cloud?'**
  String get externalRemoveTitle;

  /// No description provided for @externalRemoveText.
  ///
  /// In pt, this message translates to:
  /// **'Deixa de aparecer na cloud. Os ficheiros em {path} ficam como estão.'**
  String externalRemoveText(String path);

  /// No description provided for @externalEditNote.
  ///
  /// In pt, this message translates to:
  /// **'Quem pode editar envia, cria pastas e muda nomes nesta pasta do disco. Apagar lá é definitivo (não vai para o Lixo).'**
  String get externalEditNote;

  /// No description provided for @analysisTitle.
  ///
  /// In pt, this message translates to:
  /// **'Análise de espaço'**
  String get analysisTitle;

  /// No description provided for @analysisOpen.
  ///
  /// In pt, this message translates to:
  /// **'Análise de espaço'**
  String get analysisOpen;

  /// No description provided for @analysisAgain.
  ///
  /// In pt, this message translates to:
  /// **'Analisar outra vez'**
  String get analysisAgain;

  /// No description provided for @analysisSummary.
  ///
  /// In pt, this message translates to:
  /// **'Resumo'**
  String get analysisSummary;

  /// No description provided for @analysisLargest.
  ///
  /// In pt, this message translates to:
  /// **'Maiores'**
  String get analysisLargest;

  /// No description provided for @analysisOldest.
  ///
  /// In pt, this message translates to:
  /// **'Mais antigos'**
  String get analysisOldest;

  /// No description provided for @analysisDuplicates.
  ///
  /// In pt, this message translates to:
  /// **'Duplicados'**
  String get analysisDuplicates;

  /// No description provided for @analysisScanning.
  ///
  /// In pt, this message translates to:
  /// **'A ver os ficheiros…'**
  String get analysisScanning;

  /// No description provided for @analysisHashing.
  ///
  /// In pt, this message translates to:
  /// **'A procurar ficheiros iguais…'**
  String get analysisHashing;

  /// No description provided for @analysisScanned.
  ///
  /// In pt, this message translates to:
  /// **'{count} ficheiros vistos'**
  String analysisScanned(int count);

  /// No description provided for @analysisFailed.
  ///
  /// In pt, this message translates to:
  /// **'A análise falhou: {error}'**
  String analysisFailed(String error);

  /// No description provided for @analysisTotal.
  ///
  /// In pt, this message translates to:
  /// **'{size} em {count} ficheiros'**
  String analysisTotal(String size, int count);

  /// No description provided for @analysisDuplicateSaving.
  ///
  /// In pt, this message translates to:
  /// **'Podes libertar {size} apagando cópias repetidas.'**
  String analysisDuplicateSaving(String size);

  /// No description provided for @analysisByKind.
  ///
  /// In pt, this message translates to:
  /// **'Por tipo'**
  String get analysisByKind;

  /// No description provided for @analysisFolders.
  ///
  /// In pt, this message translates to:
  /// **'O que ocupa mais'**
  String get analysisFolders;

  /// No description provided for @analysisFoldersIn.
  ///
  /// In pt, this message translates to:
  /// **'O que ocupa mais em {folder}'**
  String analysisFoldersIn(String folder);

  /// No description provided for @analysisNoSubfolders.
  ///
  /// In pt, this message translates to:
  /// **'Não há subpastas aqui.'**
  String get analysisNoSubfolders;

  /// No description provided for @analysisNoFiles.
  ///
  /// In pt, this message translates to:
  /// **'Não há ficheiros.'**
  String get analysisNoFiles;

  /// No description provided for @analysisNoDuplicates.
  ///
  /// In pt, this message translates to:
  /// **'Não há ficheiros repetidos. 🎉'**
  String get analysisNoDuplicates;

  /// No description provided for @analysisDuplicatesExplain.
  ///
  /// In pt, this message translates to:
  /// **'{groups} ficheiros têm cópias iguais (pelo conteúdo, não pelo nome). Apagar as cópias liberta {size}.'**
  String analysisDuplicatesExplain(int groups, String size);

  /// No description provided for @analysisKeepOldestAll.
  ///
  /// In pt, this message translates to:
  /// **'Manter só o mais antigo de cada ({count} cópias a apagar)'**
  String analysisKeepOldestAll(int count);

  /// No description provided for @analysisKeepOldest.
  ///
  /// In pt, this message translates to:
  /// **'Manter o mais antigo'**
  String get analysisKeepOldest;

  /// No description provided for @analysisGroupTitle.
  ///
  /// In pt, this message translates to:
  /// **'{count} cópias de {size}'**
  String analysisGroupTitle(int count, String size);

  /// No description provided for @analysisGroupSaving.
  ///
  /// In pt, this message translates to:
  /// **'Libertas {size}'**
  String analysisGroupSaving(String size);

  /// No description provided for @analysisOriginal.
  ///
  /// In pt, this message translates to:
  /// **'mais antigo · {date}'**
  String analysisOriginal(String date);

  /// No description provided for @analysisDeleteTitle.
  ///
  /// In pt, this message translates to:
  /// **'Apagar {count} ficheiro(s)?'**
  String analysisDeleteTitle(int count);

  /// No description provided for @kindImages.
  ///
  /// In pt, this message translates to:
  /// **'Fotos e imagens'**
  String get kindImages;

  /// No description provided for @kindVideos.
  ///
  /// In pt, this message translates to:
  /// **'Vídeos'**
  String get kindVideos;

  /// No description provided for @kindAudio.
  ///
  /// In pt, this message translates to:
  /// **'Música e áudio'**
  String get kindAudio;

  /// No description provided for @kindDocuments.
  ///
  /// In pt, this message translates to:
  /// **'Documentos'**
  String get kindDocuments;

  /// No description provided for @kindArchives.
  ///
  /// In pt, this message translates to:
  /// **'Arquivos (ZIP, ISO...)'**
  String get kindArchives;

  /// No description provided for @kindOther.
  ///
  /// In pt, this message translates to:
  /// **'Outros'**
  String get kindOther;

  /// No description provided for @versionsMenu.
  ///
  /// In pt, this message translates to:
  /// **'Versões'**
  String get versionsMenu;

  /// No description provided for @versionsTitle.
  ///
  /// In pt, this message translates to:
  /// **'Versões de \"{name}\"'**
  String versionsTitle(String name);

  /// No description provided for @versionsExplain.
  ///
  /// In pt, this message translates to:
  /// **'Quando substituis um ficheiro, a versão anterior fica guardada aqui (as últimas 10, durante 30 dias).'**
  String get versionsExplain;

  /// No description provided for @versionsEmpty.
  ///
  /// In pt, this message translates to:
  /// **'Ainda não há versões anteriores.'**
  String get versionsEmpty;

  /// No description provided for @versionsReplacedOn.
  ///
  /// In pt, this message translates to:
  /// **'Substituído a {date}'**
  String versionsReplacedOn(String date);

  /// No description provided for @versionsFileDate.
  ///
  /// In pt, this message translates to:
  /// **'ficheiro de {date}'**
  String versionsFileDate(String date);

  /// No description provided for @versionsRestore.
  ///
  /// In pt, this message translates to:
  /// **'Restaurar'**
  String get versionsRestore;

  /// No description provided for @versionsRestoreTitle.
  ///
  /// In pt, this message translates to:
  /// **'Restaurar esta versão?'**
  String get versionsRestoreTitle;

  /// No description provided for @versionsRestoreText.
  ///
  /// In pt, this message translates to:
  /// **'\"{name}\" volta a esta versão. O que está agora também fica guardado como versão.'**
  String versionsRestoreText(String name);

  /// No description provided for @versionsRestored.
  ///
  /// In pt, this message translates to:
  /// **'Versão restaurada'**
  String get versionsRestored;

  /// No description provided for @replaceTitle.
  ///
  /// In pt, this message translates to:
  /// **'Já existem ficheiros com estes nomes'**
  String get replaceTitle;

  /// No description provided for @replaceText.
  ///
  /// In pt, this message translates to:
  /// **'{count} ficheiro(s) já existe(m) aqui: {names}'**
  String replaceText(int count, String names);

  /// No description provided for @replaceReplace.
  ///
  /// In pt, this message translates to:
  /// **'Substituir (guarda a versão anterior)'**
  String get replaceReplace;

  /// No description provided for @replaceKeepBoth.
  ///
  /// In pt, this message translates to:
  /// **'Manter os dois'**
  String get replaceKeepBoth;

  /// No description provided for @requestMenu.
  ///
  /// In pt, this message translates to:
  /// **'Pedir ficheiros'**
  String get requestMenu;

  /// No description provided for @requestCreateTitle.
  ///
  /// In pt, this message translates to:
  /// **'Pedir ficheiros para \"{folder}\"'**
  String requestCreateTitle(String folder);

  /// No description provided for @requestExplain.
  ///
  /// In pt, this message translates to:
  /// **'Cria um link para outras pessoas (mesmo sem conta) te enviarem ficheiros para esta pasta. Não veem o que já lá está.'**
  String get requestExplain;

  /// No description provided for @requestTitleLabel.
  ///
  /// In pt, this message translates to:
  /// **'Título (ex.: Fotos do casamento)'**
  String get requestTitleLabel;

  /// No description provided for @requestTitleRequired.
  ///
  /// In pt, this message translates to:
  /// **'Escreve um título'**
  String get requestTitleRequired;

  /// No description provided for @requestCreate.
  ///
  /// In pt, this message translates to:
  /// **'Criar link'**
  String get requestCreate;

  /// No description provided for @requestCreatedNote.
  ///
  /// In pt, this message translates to:
  /// **'Envia este link a quem te vai mandar os ficheiros. Desativas o link em \"Os meus pedidos\".'**
  String get requestCreatedNote;

  /// No description provided for @myRequestsTitle.
  ///
  /// In pt, this message translates to:
  /// **'Os meus pedidos'**
  String get myRequestsTitle;

  /// No description provided for @myRequestsEmpty.
  ///
  /// In pt, this message translates to:
  /// **'Ainda não pediste ficheiros. No menu de uma pasta, usa \"Pedir ficheiros\".'**
  String get myRequestsEmpty;

  /// No description provided for @requestRevoke.
  ///
  /// In pt, this message translates to:
  /// **'Desativar'**
  String get requestRevoke;

  /// No description provided for @requestRevokeTitle.
  ///
  /// In pt, this message translates to:
  /// **'Desativar o pedido?'**
  String get requestRevokeTitle;

  /// No description provided for @requestRevokeText.
  ///
  /// In pt, this message translates to:
  /// **'O link de \"{title}\" deixa de funcionar. Os ficheiros já recebidos ficam.'**
  String requestRevokeText(String title);

  /// No description provided for @requestRevoked.
  ///
  /// In pt, this message translates to:
  /// **'Pedido desativado'**
  String get requestRevoked;

  /// No description provided for @requestNeedsPassword.
  ///
  /// In pt, this message translates to:
  /// **'Este pedido está protegido por password.'**
  String get requestNeedsPassword;

  /// No description provided for @requestFrom.
  ///
  /// In pt, this message translates to:
  /// **'Pedido por {owner}'**
  String requestFrom(String owner);

  /// No description provided for @requestPublicExplain.
  ///
  /// In pt, this message translates to:
  /// **'Escolhe os ficheiros a enviar. Não vês o que outras pessoas já enviaram.'**
  String get requestPublicExplain;

  /// No description provided for @requestYourName.
  ///
  /// In pt, this message translates to:
  /// **'O teu nome (opcional)'**
  String get requestYourName;

  /// No description provided for @requestChooseFiles.
  ///
  /// In pt, this message translates to:
  /// **'Escolher ficheiros e enviar'**
  String get requestChooseFiles;

  /// No description provided for @requestReceived.
  ///
  /// In pt, this message translates to:
  /// **'{count} ficheiro(s) recebido(s). Obrigado!'**
  String requestReceived(int count);

  /// No description provided for @photosTitle.
  ///
  /// In pt, this message translates to:
  /// **'Fotos'**
  String get photosTitle;

  /// No description provided for @photosTimeline.
  ///
  /// In pt, this message translates to:
  /// **'Cronologia'**
  String get photosTimeline;

  /// No description provided for @photosMap.
  ///
  /// In pt, this message translates to:
  /// **'Mapa'**
  String get photosMap;

  /// No description provided for @photosMapGroup.
  ///
  /// In pt, this message translates to:
  /// **'{count, plural, =1{1 foto neste local} other{{count} fotos neste local}}'**
  String photosMapGroup(num count);

  /// No description provided for @photosScanning.
  ///
  /// In pt, this message translates to:
  /// **'A procurar fotos novas… ({count} vistas)'**
  String photosScanning(int count);

  /// No description provided for @photosScanningEmpty.
  ///
  /// In pt, this message translates to:
  /// **'A procurar fotos…'**
  String get photosScanningEmpty;

  /// No description provided for @photosEmpty.
  ///
  /// In pt, this message translates to:
  /// **'Ainda não há fotos nem vídeos neste espaço.'**
  String get photosEmpty;

  /// No description provided for @photosNoPlaces.
  ///
  /// In pt, this message translates to:
  /// **'Nenhuma foto tem local. Só as fotos tiradas com a localização ligada na câmara aparecem no mapa.'**
  String get photosNoPlaces;

  /// No description provided for @photosMonth.
  ///
  /// In pt, this message translates to:
  /// **'{month} de {year}'**
  String photosMonth(String month, int year);

  /// No description provided for @monthJan.
  ///
  /// In pt, this message translates to:
  /// **'Janeiro'**
  String get monthJan;

  /// No description provided for @monthFeb.
  ///
  /// In pt, this message translates to:
  /// **'Fevereiro'**
  String get monthFeb;

  /// No description provided for @monthMar.
  ///
  /// In pt, this message translates to:
  /// **'Março'**
  String get monthMar;

  /// No description provided for @monthApr.
  ///
  /// In pt, this message translates to:
  /// **'Abril'**
  String get monthApr;

  /// No description provided for @monthMay.
  ///
  /// In pt, this message translates to:
  /// **'Maio'**
  String get monthMay;

  /// No description provided for @monthJun.
  ///
  /// In pt, this message translates to:
  /// **'Junho'**
  String get monthJun;

  /// No description provided for @monthJul.
  ///
  /// In pt, this message translates to:
  /// **'Julho'**
  String get monthJul;

  /// No description provided for @monthAug.
  ///
  /// In pt, this message translates to:
  /// **'Agosto'**
  String get monthAug;

  /// No description provided for @monthSep.
  ///
  /// In pt, this message translates to:
  /// **'Setembro'**
  String get monthSep;

  /// No description provided for @monthOct.
  ///
  /// In pt, this message translates to:
  /// **'Outubro'**
  String get monthOct;

  /// No description provided for @monthNov.
  ///
  /// In pt, this message translates to:
  /// **'Novembro'**
  String get monthNov;

  /// No description provided for @monthDec.
  ///
  /// In pt, this message translates to:
  /// **'Dezembro'**
  String get monthDec;

  /// No description provided for @contentResultsTitle.
  ///
  /// In pt, this message translates to:
  /// **'Dentro dos ficheiros'**
  String get contentResultsTitle;

  /// No description provided for @vaultTitle.
  ///
  /// In pt, this message translates to:
  /// **'Cofre'**
  String get vaultTitle;

  /// No description provided for @vaultCreateExplain.
  ///
  /// In pt, this message translates to:
  /// **'O cofre guarda ficheiros encriptados aqui na app, com uma password só para ele. O servidor recebe-os já baralhados: nem quem gere o servidor os consegue ler.'**
  String get vaultCreateExplain;

  /// No description provided for @vaultNoRecovery.
  ///
  /// In pt, this message translates to:
  /// **'Ao criar o cofre vais receber uma chave de recuperação. Guarda-a bem: sem a password e sem essa chave, ninguém consegue abrir os ficheiros, nem o servidor.'**
  String get vaultNoRecovery;

  /// No description provided for @vaultLockedExplain.
  ///
  /// In pt, this message translates to:
  /// **'O cofre está fechado. Escreve a password do cofre para o abrir.'**
  String get vaultLockedExplain;

  /// No description provided for @vaultPassword.
  ///
  /// In pt, this message translates to:
  /// **'Password do cofre'**
  String get vaultPassword;

  /// No description provided for @vaultCreate.
  ///
  /// In pt, this message translates to:
  /// **'Criar o cofre'**
  String get vaultCreate;

  /// No description provided for @vaultUnlock.
  ///
  /// In pt, this message translates to:
  /// **'Abrir'**
  String get vaultUnlock;

  /// No description provided for @vaultForgot.
  ///
  /// In pt, this message translates to:
  /// **'Esqueci a password do cofre'**
  String get vaultForgot;

  /// No description provided for @vaultWrongPassword.
  ///
  /// In pt, this message translates to:
  /// **'Password do cofre errada'**
  String get vaultWrongPassword;

  /// No description provided for @vaultBrokenFile.
  ///
  /// In pt, this message translates to:
  /// **'Este ficheiro do cofre está estragado ou foi alterado'**
  String get vaultBrokenFile;

  /// No description provided for @vaultLock.
  ///
  /// In pt, this message translates to:
  /// **'Fechar o cofre'**
  String get vaultLock;

  /// No description provided for @vaultAdd.
  ///
  /// In pt, this message translates to:
  /// **'Juntar ficheiros'**
  String get vaultAdd;

  /// No description provided for @vaultOpenExplain.
  ///
  /// In pt, this message translates to:
  /// **'Fecha-se sozinho quando sais deste ecrã.'**
  String get vaultOpenExplain;

  /// No description provided for @vaultEmpty.
  ///
  /// In pt, this message translates to:
  /// **'O cofre está vazio.'**
  String get vaultEmpty;

  /// No description provided for @vaultFileTooBig.
  ///
  /// In pt, this message translates to:
  /// **'\"{name}\" tem mais de 4 GB (o máximo no cofre)'**
  String vaultFileTooBig(String name);

  /// No description provided for @vaultDeleteTitle.
  ///
  /// In pt, this message translates to:
  /// **'Apagar \"{name}\" do cofre?'**
  String vaultDeleteTitle(String name);

  /// No description provided for @vaultDeleteText.
  ///
  /// In pt, this message translates to:
  /// **'É apagado de vez (o cofre não usa o Lixo).'**
  String get vaultDeleteText;

  /// No description provided for @vaultDestroyTitle.
  ///
  /// In pt, this message translates to:
  /// **'Apagar o cofre todo?'**
  String get vaultDestroyTitle;

  /// No description provided for @vaultDestroyText.
  ///
  /// In pt, this message translates to:
  /// **'Sem a password não há forma de recuperar os ficheiros. Isto apaga o cofre e tudo o que tem, e podes criar um novo.'**
  String get vaultDestroyText;

  /// No description provided for @vaultDestroy.
  ///
  /// In pt, this message translates to:
  /// **'Apagar o cofre'**
  String get vaultDestroy;

  /// No description provided for @networkTitle.
  ///
  /// In pt, this message translates to:
  /// **'Rede'**
  String get networkTitle;

  /// No description provided for @networkTraffic.
  ///
  /// In pt, this message translates to:
  /// **'Tráfego do servidor (tempo real)'**
  String get networkTraffic;

  /// No description provided for @networkUnavailable.
  ///
  /// In pt, this message translates to:
  /// **'Não é possível medir o tráfego neste servidor.'**
  String get networkUnavailable;

  /// No description provided for @networkWarmingUp.
  ///
  /// In pt, this message translates to:
  /// **'A começar a medir…'**
  String get networkWarmingUp;

  /// No description provided for @networkReceiving.
  ///
  /// In pt, this message translates to:
  /// **'A receber {speed}'**
  String networkReceiving(String speed);

  /// No description provided for @networkSending.
  ///
  /// In pt, this message translates to:
  /// **'A enviar {speed}'**
  String networkSending(String speed);

  /// No description provided for @networkAppTest.
  ///
  /// In pt, this message translates to:
  /// **'Velocidade entre esta app e o servidor'**
  String get networkAppTest;

  /// No description provided for @networkAppTestExplain.
  ///
  /// In pt, this message translates to:
  /// **'Descarrega e envia 10 MB de teste. É a velocidade que conta para os teus envios e downloads (pela Tailscale ou pela rede de casa).'**
  String get networkAppTestExplain;

  /// No description provided for @networkInternetTest.
  ///
  /// In pt, this message translates to:
  /// **'Internet do servidor'**
  String get networkInternetTest;

  /// No description provided for @networkInternetTestExplain.
  ///
  /// In pt, this message translates to:
  /// **'O servidor mede a ligação dele à internet nos servidores de teste da Cloudflare (envia só dados de teste).'**
  String get networkInternetTestExplain;

  /// No description provided for @networkRunTest.
  ///
  /// In pt, this message translates to:
  /// **'Testar'**
  String get networkRunTest;

  /// No description provided for @networkTesting.
  ///
  /// In pt, this message translates to:
  /// **'A testar…'**
  String get networkTesting;

  /// No description provided for @networkDownload.
  ///
  /// In pt, this message translates to:
  /// **'Descarga {mbps} Mbps'**
  String networkDownload(String mbps);

  /// No description provided for @networkUpload.
  ///
  /// In pt, this message translates to:
  /// **'Envio {mbps} Mbps'**
  String networkUpload(String mbps);

  /// No description provided for @networkLatency.
  ///
  /// In pt, this message translates to:
  /// **'Latência {ms} ms'**
  String networkLatency(int ms);

  /// No description provided for @healthTitle.
  ///
  /// In pt, this message translates to:
  /// **'Saúde dos discos'**
  String get healthTitle;

  /// No description provided for @healthCheckNow.
  ///
  /// In pt, this message translates to:
  /// **'Verificar agora'**
  String get healthCheckNow;

  /// No description provided for @healthAllGood.
  ///
  /// In pt, this message translates to:
  /// **'Está tudo bem'**
  String get healthAllGood;

  /// No description provided for @healthProblems.
  ///
  /// In pt, this message translates to:
  /// **'{count, plural, =1{1 problema} other{{count} problemas}}'**
  String healthProblems(int count);

  /// No description provided for @healthCheckedAt.
  ///
  /// In pt, this message translates to:
  /// **'Verificado em {when}'**
  String healthCheckedAt(String when);

  /// No description provided for @healthDisks.
  ///
  /// In pt, this message translates to:
  /// **'Discos'**
  String get healthDisks;

  /// No description provided for @healthNoSmart.
  ///
  /// In pt, this message translates to:
  /// **'Este servidor não consegue ler a saúde dos discos. No Linux ou no macOS instala o smartmontools (smartctl) e reinicia o servidor.'**
  String get healthNoSmart;

  /// No description provided for @healthNoDisks.
  ///
  /// In pt, this message translates to:
  /// **'Não foi encontrado nenhum disco.'**
  String get healthNoDisks;

  /// No description provided for @healthPools.
  ///
  /// In pt, this message translates to:
  /// **'Pools ZFS'**
  String get healthPools;

  /// No description provided for @healthPoolLine.
  ///
  /// In pt, this message translates to:
  /// **'{state} · {percent}% cheio'**
  String healthPoolLine(String state, int percent);

  /// No description provided for @healthSpace.
  ///
  /// In pt, this message translates to:
  /// **'Espaço'**
  String get healthSpace;

  /// No description provided for @healthStorageMissing.
  ///
  /// In pt, this message translates to:
  /// **'O disco do armazenamento não está disponível.'**
  String get healthStorageMissing;

  /// No description provided for @healthHistory.
  ///
  /// In pt, this message translates to:
  /// **'Problemas resolvidos'**
  String get healthHistory;

  /// No description provided for @healthEmailNote.
  ///
  /// In pt, this message translates to:
  /// **'O servidor verifica sozinho de tempos a tempos. Quando aparece um problema novo, manda email aos admins que tenham email na conta.'**
  String get healthEmailNote;

  /// No description provided for @healthResolvedAt.
  ///
  /// In pt, this message translates to:
  /// **'Resolvido em {when}'**
  String healthResolvedAt(String when);

  /// No description provided for @healthSince.
  ///
  /// In pt, this message translates to:
  /// **'Desde {when}'**
  String healthSince(String when);

  /// No description provided for @healthHours.
  ///
  /// In pt, this message translates to:
  /// **'{hours} h ligado'**
  String healthHours(int hours);

  /// No description provided for @healthWear.
  ///
  /// In pt, this message translates to:
  /// **'{percent}% gasto'**
  String healthWear(int percent);

  /// No description provided for @healthBadSectors.
  ///
  /// In pt, this message translates to:
  /// **'{count} setores estragados'**
  String healthBadSectors(int count);

  /// No description provided for @healthFreeOf.
  ///
  /// In pt, this message translates to:
  /// **'{free} livres de {total}'**
  String healthFreeOf(String free, String total);

  /// No description provided for @serverBackupTitle.
  ///
  /// In pt, this message translates to:
  /// **'Backup para fora'**
  String get serverBackupTitle;

  /// No description provided for @serverBackupAdd.
  ///
  /// In pt, this message translates to:
  /// **'Adicionar destino'**
  String get serverBackupAdd;

  /// No description provided for @serverBackupEmpty.
  ///
  /// In pt, this message translates to:
  /// **'Ainda não há destinos. Um backup fora de casa protege de incêndio, roubo ou avaria de todos os discos.'**
  String get serverBackupEmpty;

  /// No description provided for @serverBackupExplain.
  ///
  /// In pt, this message translates to:
  /// **'Entra tudo: os ficheiros de toda a gente, a base de dados, as versões, o cofre e as pastas dos discos. Vai encriptado com a password do backup antes de sair do servidor, e só se envia o que mudou.'**
  String get serverBackupExplain;

  /// No description provided for @serverBackupVerifying.
  ///
  /// In pt, this message translates to:
  /// **'A verificar o backup…'**
  String get serverBackupVerifying;

  /// No description provided for @serverBackupVerifyOk.
  ///
  /// In pt, this message translates to:
  /// **'O backup está bom'**
  String get serverBackupVerifyOk;

  /// No description provided for @serverBackupVerifyBad.
  ///
  /// In pt, this message translates to:
  /// **'O backup tem problemas'**
  String get serverBackupVerifyBad;

  /// No description provided for @serverBackupVerifyDetails.
  ///
  /// In pt, this message translates to:
  /// **'{chunks} blocos no último backup, {missing} em falta. {checked} descarregados e desencriptados ao acaso, {damaged} estragados.'**
  String serverBackupVerifyDetails(
    int chunks,
    int missing,
    int checked,
    int damaged,
  );

  /// No description provided for @serverBackupSchedule.
  ///
  /// In pt, this message translates to:
  /// **'Horário'**
  String get serverBackupSchedule;

  /// No description provided for @serverBackupManualOnly.
  ///
  /// In pt, this message translates to:
  /// **'Só à mão'**
  String get serverBackupManualOnly;

  /// No description provided for @serverBackupDailyAt.
  ///
  /// In pt, this message translates to:
  /// **'Todos os dias às {time}'**
  String serverBackupDailyAt(String time);

  /// No description provided for @serverBackupRemoveTitle.
  ///
  /// In pt, this message translates to:
  /// **'Remover \"{name}\"?'**
  String serverBackupRemoveTitle(String name);

  /// No description provided for @serverBackupRemoveBody.
  ///
  /// In pt, this message translates to:
  /// **'O servidor deixa de fazer backups para aqui. Os backups que já lá estão não são apagados: podes voltar a juntar o destino com a mesma password.'**
  String get serverBackupRemoveBody;

  /// No description provided for @serverBackupRemove.
  ///
  /// In pt, this message translates to:
  /// **'Remover'**
  String get serverBackupRemove;

  /// No description provided for @serverBackupPhaseConnecting.
  ///
  /// In pt, this message translates to:
  /// **'A ligar ao destino…'**
  String get serverBackupPhaseConnecting;

  /// No description provided for @serverBackupPhaseScanning.
  ///
  /// In pt, this message translates to:
  /// **'A ver o que mudou…'**
  String get serverBackupPhaseScanning;

  /// No description provided for @serverBackupPhaseUploading.
  ///
  /// In pt, this message translates to:
  /// **'A enviar os ficheiros…'**
  String get serverBackupPhaseUploading;

  /// No description provided for @serverBackupPhaseDatabase.
  ///
  /// In pt, this message translates to:
  /// **'A copiar a base de dados…'**
  String get serverBackupPhaseDatabase;

  /// No description provided for @serverBackupPhaseFinishing.
  ///
  /// In pt, this message translates to:
  /// **'A terminar…'**
  String get serverBackupPhaseFinishing;

  /// No description provided for @serverBackupPhaseRestoring.
  ///
  /// In pt, this message translates to:
  /// **'A restaurar…'**
  String get serverBackupPhaseRestoring;

  /// No description provided for @serverBackupRunningTo.
  ///
  /// In pt, this message translates to:
  /// **'Backup para {name}'**
  String serverBackupRunningTo(String name);

  /// No description provided for @serverBackupRestoringTo.
  ///
  /// In pt, this message translates to:
  /// **'A restaurar de {name}'**
  String serverBackupRestoringTo(String name);

  /// No description provided for @serverBackupProgress.
  ///
  /// In pt, this message translates to:
  /// **'{done} de {total} ficheiros · {bytesDone} de {bytesTotal}'**
  String serverBackupProgress(
    int done,
    int total,
    String bytesDone,
    String bytesTotal,
  );

  /// No description provided for @serverBackupUploaded.
  ///
  /// In pt, this message translates to:
  /// **'{bytes} enviados (o resto já lá estava)'**
  String serverBackupUploaded(String bytes);

  /// No description provided for @serverBackupFailed.
  ///
  /// In pt, this message translates to:
  /// **'O backup falhou'**
  String get serverBackupFailed;

  /// No description provided for @serverBackupRestoreFailed.
  ///
  /// In pt, this message translates to:
  /// **'O restauro falhou'**
  String get serverBackupRestoreFailed;

  /// No description provided for @serverBackupRestoreDone.
  ///
  /// In pt, this message translates to:
  /// **'Restauro terminado: {restored} ficheiros repostos, {unchanged} já estavam iguais, {renamed} guardados ao lado com \"(restaurado)\"'**
  String serverBackupRestoreDone(int restored, int unchanged, int renamed);

  /// No description provided for @serverBackupDone.
  ///
  /// In pt, this message translates to:
  /// **'Backup terminado'**
  String get serverBackupDone;

  /// No description provided for @serverBackupVerify.
  ///
  /// In pt, this message translates to:
  /// **'Verificar'**
  String get serverBackupVerify;

  /// No description provided for @serverBackupKit.
  ///
  /// In pt, this message translates to:
  /// **'Kit de recuperação'**
  String get serverBackupKit;

  /// No description provided for @serverBackupKitTitle.
  ///
  /// In pt, this message translates to:
  /// **'Kit de recuperação'**
  String get serverBackupKitTitle;

  /// No description provided for @serverBackupKitExplain.
  ///
  /// In pt, this message translates to:
  /// **'Um ficheiro com o destino e as chaves de acesso, e as instruções para restaurar tudo numa máquina nova se este servidor se perder. Guarda-o fora do servidor (gestor de passwords, pen USB noutra casa).\n\nNão leva a password do backup: guarda-a noutro sítio. Sem ela não se recupera nada.'**
  String get serverBackupKitExplain;

  /// No description provided for @serverBackupKitAccountPassword.
  ///
  /// In pt, this message translates to:
  /// **'Password da tua conta'**
  String get serverBackupKitAccountPassword;

  /// No description provided for @serverBackupKitDownload.
  ///
  /// In pt, this message translates to:
  /// **'Descarregar'**
  String get serverBackupKitDownload;

  /// No description provided for @serverBackupNever.
  ///
  /// In pt, this message translates to:
  /// **'Ainda não há nenhum backup'**
  String get serverBackupNever;

  /// No description provided for @serverBackupLast.
  ///
  /// In pt, this message translates to:
  /// **'Último: {when} · {files} ficheiros · {size}'**
  String serverBackupLast(String when, int files, String size);

  /// No description provided for @serverBackupCount.
  ///
  /// In pt, this message translates to:
  /// **'{count} backups guardados (máx. {keep})'**
  String serverBackupCount(int count, int keep);

  /// No description provided for @serverBackupLastError.
  ///
  /// In pt, this message translates to:
  /// **'Último erro: {error}'**
  String serverBackupLastError(String error);

  /// No description provided for @serverBackupRunNow.
  ///
  /// In pt, this message translates to:
  /// **'Fazer backup agora'**
  String get serverBackupRunNow;

  /// No description provided for @serverBackupSeeBackups.
  ///
  /// In pt, this message translates to:
  /// **'Ver e restaurar'**
  String get serverBackupSeeBackups;

  /// No description provided for @serverBackupRequired.
  ///
  /// In pt, this message translates to:
  /// **'Obrigatório'**
  String get serverBackupRequired;

  /// No description provided for @serverBackupConfirmSaved.
  ///
  /// In pt, this message translates to:
  /// **'Confirma que guardaste a password num sítio seguro.'**
  String get serverBackupConfirmSaved;

  /// No description provided for @serverBackupFoundExisting.
  ///
  /// In pt, this message translates to:
  /// **'Já havia um backup neste destino: {count} backups encontrados.'**
  String serverBackupFoundExisting(int count);

  /// No description provided for @serverBackupKindS3.
  ///
  /// In pt, this message translates to:
  /// **'Nuvem'**
  String get serverBackupKindS3;

  /// No description provided for @serverBackupKindFolder.
  ///
  /// In pt, this message translates to:
  /// **'Pasta/disco'**
  String get serverBackupKindFolder;

  /// No description provided for @serverBackupKindSftp.
  ///
  /// In pt, this message translates to:
  /// **'SFTP'**
  String get serverBackupKindSftp;

  /// No description provided for @serverBackupS3Help.
  ///
  /// In pt, this message translates to:
  /// **'Qualquer serviço compatível com S3: Backblaze B2, Cloudflare R2, Wasabi, AWS ou MinIO. Cria um bucket e uma chave só com acesso a ele. Endpoint vazio = AWS.'**
  String get serverBackupS3Help;

  /// No description provided for @serverBackupFolderHelp.
  ///
  /// In pt, this message translates to:
  /// **'Uma pasta no servidor: um disco USB ou uma pasta de rede montada (ex.: o NAS de um familiar). Não pode ser dentro do armazenamento do meu-cloud.'**
  String get serverBackupFolderHelp;

  /// No description provided for @serverBackupSftpHelp.
  ///
  /// In pt, this message translates to:
  /// **'Qualquer máquina com SSH (um Raspberry Pi em casa de alguém, um VPS). A chave do servidor fica fixada na primeira ligação.'**
  String get serverBackupSftpHelp;

  /// No description provided for @serverBackupName.
  ///
  /// In pt, this message translates to:
  /// **'Nome'**
  String get serverBackupName;

  /// No description provided for @serverBackupNameHint.
  ///
  /// In pt, this message translates to:
  /// **'Ex.: Backblaze, Disco USB, Casa dos pais'**
  String get serverBackupNameHint;

  /// No description provided for @serverBackupEndpoint.
  ///
  /// In pt, this message translates to:
  /// **'Endpoint'**
  String get serverBackupEndpoint;

  /// No description provided for @serverBackupRegion.
  ///
  /// In pt, this message translates to:
  /// **'Região'**
  String get serverBackupRegion;

  /// No description provided for @serverBackupBucket.
  ///
  /// In pt, this message translates to:
  /// **'Bucket'**
  String get serverBackupBucket;

  /// No description provided for @serverBackupPrefix.
  ///
  /// In pt, this message translates to:
  /// **'Pasta dentro do bucket'**
  String get serverBackupPrefix;

  /// No description provided for @serverBackupAccessKey.
  ///
  /// In pt, this message translates to:
  /// **'Access key ID'**
  String get serverBackupAccessKey;

  /// No description provided for @serverBackupSecretKey.
  ///
  /// In pt, this message translates to:
  /// **'Secret access key'**
  String get serverBackupSecretKey;

  /// No description provided for @serverBackupFolderPath.
  ///
  /// In pt, this message translates to:
  /// **'Pasta no servidor'**
  String get serverBackupFolderPath;

  /// No description provided for @serverBackupHost.
  ///
  /// In pt, this message translates to:
  /// **'Servidor'**
  String get serverBackupHost;

  /// No description provided for @serverBackupPort.
  ///
  /// In pt, this message translates to:
  /// **'Porta'**
  String get serverBackupPort;

  /// No description provided for @serverBackupUser.
  ///
  /// In pt, this message translates to:
  /// **'Utilizador'**
  String get serverBackupUser;

  /// No description provided for @serverBackupSftpPassword.
  ///
  /// In pt, this message translates to:
  /// **'Password SSH'**
  String get serverBackupSftpPassword;

  /// No description provided for @serverBackupPrivateKey.
  ///
  /// In pt, this message translates to:
  /// **'Ou chave privada SSH'**
  String get serverBackupPrivateKey;

  /// No description provided for @serverBackupRemotePath.
  ///
  /// In pt, this message translates to:
  /// **'Pasta no servidor SFTP'**
  String get serverBackupRemotePath;

  /// No description provided for @serverBackupPasswordTitle.
  ///
  /// In pt, this message translates to:
  /// **'Password do backup'**
  String get serverBackupPasswordTitle;

  /// No description provided for @serverBackupPasswordHelp.
  ///
  /// In pt, this message translates to:
  /// **'Tudo é encriptado com esta password antes de sair do servidor: quem tiver o destino não consegue ler nada. Se o servidor se perder, é preciso esta password para restaurar. Sem ela, o backup não serve para nada: guarda-a num gestor de passwords ou em papel, fora de casa.'**
  String get serverBackupPasswordHelp;

  /// No description provided for @serverBackupPassword.
  ///
  /// In pt, this message translates to:
  /// **'Password (mín. 10 caracteres)'**
  String get serverBackupPassword;

  /// No description provided for @serverBackupPasswordRepeat.
  ///
  /// In pt, this message translates to:
  /// **'Repetir a password'**
  String get serverBackupPasswordRepeat;

  /// No description provided for @serverBackupPasswordShort.
  ///
  /// In pt, this message translates to:
  /// **'Pelo menos 10 caracteres'**
  String get serverBackupPasswordShort;

  /// No description provided for @serverBackupPasswordMismatch.
  ///
  /// In pt, this message translates to:
  /// **'As passwords não coincidem'**
  String get serverBackupPasswordMismatch;

  /// No description provided for @serverBackupSavedPassword.
  ///
  /// In pt, this message translates to:
  /// **'Guardei a password num sítio seguro, fora deste servidor'**
  String get serverBackupSavedPassword;

  /// No description provided for @serverBackupConnecting.
  ///
  /// In pt, this message translates to:
  /// **'A ligar…'**
  String get serverBackupConnecting;

  /// No description provided for @serverBackupConnect.
  ///
  /// In pt, this message translates to:
  /// **'Ligar e guardar'**
  String get serverBackupConnect;

  /// No description provided for @serverBackupSnapshotLine.
  ///
  /// In pt, this message translates to:
  /// **'{files} ficheiros · {size}'**
  String serverBackupSnapshotLine(int files, String size);

  /// No description provided for @serverBackupRootCloud.
  ///
  /// In pt, this message translates to:
  /// **'meu-cloud'**
  String get serverBackupRootCloud;

  /// No description provided for @serverBackupRootExternal.
  ///
  /// In pt, this message translates to:
  /// **'Pastas dos discos'**
  String get serverBackupRootExternal;

  /// No description provided for @serverBackupRootDatabase.
  ///
  /// In pt, this message translates to:
  /// **'Base de dados'**
  String get serverBackupRootDatabase;

  /// No description provided for @serverBackupRootUsers.
  ///
  /// In pt, this message translates to:
  /// **'Contas (por número)'**
  String get serverBackupRootUsers;

  /// No description provided for @serverBackupRootShared.
  ///
  /// In pt, this message translates to:
  /// **'Partilhado'**
  String get serverBackupRootShared;

  /// No description provided for @serverBackupRootSystem.
  ///
  /// In pt, this message translates to:
  /// **'Sistema (versões, cofre, …)'**
  String get serverBackupRootSystem;

  /// No description provided for @serverBackupRestoreTitle.
  ///
  /// In pt, this message translates to:
  /// **'Restaurar \"{name}\"?'**
  String serverBackupRestoreTitle(String name);

  /// No description provided for @serverBackupRestoreBody.
  ///
  /// In pt, this message translates to:
  /// **'Os ficheiros voltam para onde estavam. Nada é apagado nem substituído: o que lá estiver igual fica, e o que estiver diferente fica como está, com a versão do backup ao lado com \"(restaurado)\" no nome.'**
  String get serverBackupRestoreBody;

  /// No description provided for @serverBackupRestore.
  ///
  /// In pt, this message translates to:
  /// **'Restaurar'**
  String get serverBackupRestore;

  /// No description provided for @serverBackupRestoreStarted.
  ///
  /// In pt, this message translates to:
  /// **'Restauro a decorrer…'**
  String get serverBackupRestoreStarted;

  /// No description provided for @serverBackupBrowseHelp.
  ///
  /// In pt, this message translates to:
  /// **'A base de dados só se restaura pela linha de comandos (servidor perdido): ver docs/backup.md.'**
  String get serverBackupBrowseHelp;

  /// No description provided for @accessTitle.
  ///
  /// In pt, this message translates to:
  /// **'Acesso de fora de casa'**
  String get accessTitle;

  /// No description provided for @accessRefresh.
  ///
  /// In pt, this message translates to:
  /// **'Atualizar'**
  String get accessRefresh;

  /// No description provided for @accessDomainNeedsBoth.
  ///
  /// In pt, this message translates to:
  /// **'Escreve o domínio e o email.'**
  String get accessDomainNeedsBoth;

  /// No description provided for @accessRemoveDomainTitle.
  ///
  /// In pt, this message translates to:
  /// **'Remover o domínio público?'**
  String get accessRemoveDomainTitle;

  /// No description provided for @accessRemoveDomainBody.
  ///
  /// In pt, this message translates to:
  /// **'O servidor deixa de responder por esse domínio e os links públicos voltam a usar o endereço da Tailscale (se estiver ligada).'**
  String get accessRemoveDomainBody;

  /// No description provided for @accessRemoveDomain.
  ///
  /// In pt, this message translates to:
  /// **'Remover domínio'**
  String get accessRemoveDomain;

  /// No description provided for @accessHttpsPort.
  ///
  /// In pt, this message translates to:
  /// **'Porta HTTPS'**
  String get accessHttpsPort;

  /// No description provided for @accessHttpsPortHelp.
  ///
  /// In pt, this message translates to:
  /// **'Normalmente 443. Usa outra só se a 443 estiver ocupada.'**
  String get accessHttpsPortHelp;

  /// No description provided for @accessHttpsOn.
  ///
  /// In pt, this message translates to:
  /// **'HTTPS ligado (porta {port})'**
  String accessHttpsOn(int port);

  /// No description provided for @accessHttpsOff.
  ///
  /// In pt, this message translates to:
  /// **'HTTPS desligado: liga a Tailscale ou um domínio abaixo'**
  String get accessHttpsOff;

  /// No description provided for @accessHttpsError.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível abrir a porta: {error}'**
  String accessHttpsError(String error);

  /// No description provided for @accessChangePort.
  ///
  /// In pt, this message translates to:
  /// **'Mudar porta'**
  String get accessChangePort;

  /// No description provided for @accessPublicUrl.
  ///
  /// In pt, this message translates to:
  /// **'Endereço dos links públicos'**
  String get accessPublicUrl;

  /// No description provided for @accessCopy.
  ///
  /// In pt, this message translates to:
  /// **'Copiar'**
  String get accessCopy;

  /// No description provided for @accessRequesting.
  ///
  /// In pt, this message translates to:
  /// **'A pedir o certificado…'**
  String get accessRequesting;

  /// No description provided for @accessCertError.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível obter o certificado: {error}'**
  String accessCertError(String error);

  /// No description provided for @accessCertValid.
  ///
  /// In pt, this message translates to:
  /// **'Certificado válido até {date} (renova-se sozinho)'**
  String accessCertValid(String date);

  /// No description provided for @accessTailscale.
  ///
  /// In pt, this message translates to:
  /// **'Tailscale'**
  String get accessTailscale;

  /// No description provided for @accessTailscaleExplain.
  ///
  /// In pt, this message translates to:
  /// **'Para ti e para a família: só quem está na tua rede Tailscale chega ao servidor. Nada fica aberto na internet.'**
  String get accessTailscaleExplain;

  /// No description provided for @accessTailscaleMissing.
  ///
  /// In pt, this message translates to:
  /// **'A Tailscale não está instalada neste servidor (tailscale.com/download).'**
  String get accessTailscaleMissing;

  /// No description provided for @accessTailscaleOff.
  ///
  /// In pt, this message translates to:
  /// **'A Tailscale está instalada mas desligada: abre-a e entra na tua conta.'**
  String get accessTailscaleOff;

  /// No description provided for @accessTailscaleNoHttps.
  ///
  /// In pt, this message translates to:
  /// **'Ligada, mas os certificados HTTPS estão desligados na tua rede Tailscale.'**
  String get accessTailscaleNoHttps;

  /// No description provided for @accessTailscaleReady.
  ///
  /// In pt, this message translates to:
  /// **'Pronta: https://{host}'**
  String accessTailscaleReady(String host);

  /// No description provided for @accessTailscaleHowTo.
  ///
  /// In pt, this message translates to:
  /// **'Para ligar: entra em login.tailscale.com → DNS → ativa \"MagicDNS\" e \"HTTPS Certificates\". Depois liga o interruptor acima.'**
  String get accessTailscaleHowTo;

  /// No description provided for @accessDomain.
  ///
  /// In pt, this message translates to:
  /// **'Domínio público'**
  String get accessDomain;

  /// No description provided for @accessDomainExplain.
  ///
  /// In pt, this message translates to:
  /// **'Para quem não tem Tailscale (ex.: abrir um link partilhado ou enviar-te ficheiros). Certificado Let\'s Encrypt grátis, pedido e renovado pelo servidor.'**
  String get accessDomainExplain;

  /// No description provided for @accessDomainSteps.
  ///
  /// In pt, this message translates to:
  /// **'Antes: 1) no teu fornecedor de domínio, cria um registo A do domínio para o IP público de casa; 2) no router, reencaminha as portas 80 e 443 (TCP) para este servidor.'**
  String get accessDomainSteps;

  /// No description provided for @accessDomainName.
  ///
  /// In pt, this message translates to:
  /// **'Domínio'**
  String get accessDomainName;

  /// No description provided for @accessDomainEmail.
  ///
  /// In pt, this message translates to:
  /// **'Email'**
  String get accessDomainEmail;

  /// No description provided for @accessDomainEmailHelp.
  ///
  /// In pt, this message translates to:
  /// **'A Let\'s Encrypt avisa por aqui se algo correr mal com o certificado.'**
  String get accessDomainEmailHelp;

  /// No description provided for @accessPublicOnly.
  ///
  /// In pt, this message translates to:
  /// **'Só links públicos e pedidos de ficheiros'**
  String get accessPublicOnly;

  /// No description provided for @accessPublicOnlyHelp.
  ///
  /// In pt, this message translates to:
  /// **'Pelo domínio não se entra na conta: só se abrem links partilhados e se enviam ficheiros pedidos. Para entrar, usa a Tailscale. É o mais seguro.'**
  String get accessPublicOnlyHelp;

  /// No description provided for @accessGetCertificate.
  ///
  /// In pt, this message translates to:
  /// **'Guardar e obter certificado'**
  String get accessGetCertificate;

  /// No description provided for @accessDomainNoDns.
  ///
  /// In pt, this message translates to:
  /// **'O domínio ainda não aponta para nenhum IP.'**
  String get accessDomainNoDns;

  /// No description provided for @accessDomainPointsTo.
  ///
  /// In pt, this message translates to:
  /// **'Aponta para {ips}'**
  String accessDomainPointsTo(String ips);

  /// No description provided for @accessPort80Error.
  ///
  /// In pt, this message translates to:
  /// **'A porta 80 não abriu (precisa dela para o certificado): {error}'**
  String accessPort80Error(String error);

  /// No description provided for @accessTryAgain.
  ///
  /// In pt, this message translates to:
  /// **'Tentar outra vez'**
  String get accessTryAgain;

  /// No description provided for @disksTitle.
  ///
  /// In pt, this message translates to:
  /// **'Discos e redundância'**
  String get disksTitle;

  /// No description provided for @disksRefresh.
  ///
  /// In pt, this message translates to:
  /// **'Atualizar'**
  String get disksRefresh;

  /// No description provided for @disksLayoutSingle.
  ///
  /// In pt, this message translates to:
  /// **'Um disco (sem redundância)'**
  String get disksLayoutSingle;

  /// No description provided for @disksLayoutMirror.
  ///
  /// In pt, this message translates to:
  /// **'Espelho'**
  String get disksLayoutMirror;

  /// No description provided for @disksLayoutParity.
  ///
  /// In pt, this message translates to:
  /// **'Paridade'**
  String get disksLayoutParity;

  /// No description provided for @disksLayoutParity2.
  ///
  /// In pt, this message translates to:
  /// **'Paridade dupla'**
  String get disksLayoutParity2;

  /// No description provided for @disksBlockedSystem.
  ///
  /// In pt, this message translates to:
  /// **'Disco do sistema: nunca se apaga.'**
  String get disksBlockedSystem;

  /// No description provided for @disksBlockedMounted.
  ///
  /// In pt, this message translates to:
  /// **'Em uso (montado): não se pode apagar.'**
  String get disksBlockedMounted;

  /// No description provided for @disksBlockedPool.
  ///
  /// In pt, this message translates to:
  /// **'Já faz parte de um conjunto de discos.'**
  String get disksBlockedPool;

  /// No description provided for @disksBlockedOther.
  ///
  /// In pt, this message translates to:
  /// **'Não se pode usar.'**
  String get disksBlockedOther;

  /// No description provided for @disksCreating.
  ///
  /// In pt, this message translates to:
  /// **'A criar o conjunto de discos…'**
  String get disksCreating;

  /// No description provided for @disksNotPrivileged.
  ///
  /// In pt, this message translates to:
  /// **'Para criar conjuntos, o servidor tem de correr como administrador (root no Linux e no macOS). O instalador do meu-cloud trata disso; à mão, arranca o servidor como administrador.'**
  String get disksNotPrivileged;

  /// No description provided for @disksMissingZfs.
  ///
  /// In pt, this message translates to:
  /// **'No Linux os conjuntos usam ZFS, que não está instalado. Ubuntu/Debian: sudo apt install zfsutils-linux'**
  String get disksMissingZfs;

  /// No description provided for @disksPools.
  ///
  /// In pt, this message translates to:
  /// **'Conjuntos existentes'**
  String get disksPools;

  /// No description provided for @disksPhysical.
  ///
  /// In pt, this message translates to:
  /// **'Discos físicos'**
  String get disksPhysical;

  /// No description provided for @disksChooseHelp.
  ///
  /// In pt, this message translates to:
  /// **'Escolhe os discos para um conjunto novo. O disco do sistema e os discos em uso estão bloqueados. Os discos com dados só se usam se confirmares, um a um, que podem ser apagados.'**
  String get disksChooseHelp;

  /// No description provided for @disksSerial.
  ///
  /// In pt, this message translates to:
  /// **'n.º série {serial}'**
  String disksSerial(String serial);

  /// No description provided for @disksHasData.
  ///
  /// In pt, this message translates to:
  /// **'Tem dados: {parts}'**
  String disksHasData(String parts);

  /// No description provided for @disksWipeConfirm.
  ///
  /// In pt, this message translates to:
  /// **'Sei que {disk} tem dados e quero apagá-los'**
  String disksWipeConfirm(String disk);

  /// No description provided for @disksNewSet.
  ///
  /// In pt, this message translates to:
  /// **'Conjunto novo com {count, plural, =1{1 disco} other{{count} discos}}'**
  String disksNewSet(int count);

  /// No description provided for @disksEstimate.
  ///
  /// In pt, this message translates to:
  /// **'Espaço útil: cerca de {size} · aguenta {count, plural, =0{nenhuma avaria} =1{a avaria de 1 disco} other{a avaria de {count} discos}}'**
  String disksEstimate(String size, int count);

  /// No description provided for @disksNoRedundancy.
  ///
  /// In pt, this message translates to:
  /// **'Sem redundância: se o disco avariar, perdes os ficheiros (o backup para fora é o que te salva).'**
  String get disksNoRedundancy;

  /// No description provided for @disksMixedSizes.
  ///
  /// In pt, this message translates to:
  /// **'Discos de tamanhos diferentes: cada um conta como o mais pequeno.'**
  String get disksMixedSizes;

  /// No description provided for @disksName.
  ///
  /// In pt, this message translates to:
  /// **'Nome do conjunto'**
  String get disksName;

  /// No description provided for @disksNameHelp.
  ///
  /// In pt, this message translates to:
  /// **'3 a 24 letras minúsculas e números'**
  String get disksNameHelp;

  /// No description provided for @disksMarkWipe.
  ///
  /// In pt, this message translates to:
  /// **'Há discos com dados por confirmar (acima).'**
  String get disksMarkWipe;

  /// No description provided for @disksReview.
  ///
  /// In pt, this message translates to:
  /// **'Rever o plano'**
  String get disksReview;

  /// No description provided for @disksJobRunning.
  ///
  /// In pt, this message translates to:
  /// **'A criar \"{name}\"…'**
  String disksJobRunning(String name);

  /// No description provided for @disksJobDone.
  ///
  /// In pt, this message translates to:
  /// **'\"{name}\" criado em {mount}'**
  String disksJobDone(String name, String mount);

  /// No description provided for @disksJobFailed.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível criar \"{name}\"'**
  String disksJobFailed(String name);

  /// No description provided for @disksUseForCloud.
  ///
  /// In pt, this message translates to:
  /// **'Usar para o meu-cloud'**
  String get disksUseForCloud;

  /// No description provided for @disksDismiss.
  ///
  /// In pt, this message translates to:
  /// **'Fechar'**
  String get disksDismiss;

  /// No description provided for @disksUseHelp.
  ///
  /// In pt, this message translates to:
  /// **'Passa o meu-cloud para o conjunto novo com a mudança de disco: copia tudo e o armazenamento atual fica intacto.'**
  String get disksUseHelp;

  /// No description provided for @disksPlanTitle.
  ///
  /// In pt, this message translates to:
  /// **'Plano'**
  String get disksPlanTitle;

  /// No description provided for @disksPlanWarning.
  ///
  /// In pt, this message translates to:
  /// **'{count, plural, =1{Este disco vai ser APAGADO.} other{Estes {count} discos vão ser APAGADOS.}} Tudo o que lá estiver perde-se.'**
  String disksPlanWarning(int count);

  /// No description provided for @disksWillLoseData.
  ///
  /// In pt, this message translates to:
  /// **'os dados que tem perdem-se'**
  String get disksWillLoseData;

  /// No description provided for @disksPlanSummary.
  ///
  /// In pt, this message translates to:
  /// **'Espaço útil: {size} · aguenta {count, plural, =0{nenhuma avaria} =1{a avaria de 1 disco} other{a avaria de {count} discos}}'**
  String disksPlanSummary(String size, int count);

  /// No description provided for @disksPlanMount.
  ///
  /// In pt, this message translates to:
  /// **'Fica em {mount}'**
  String disksPlanMount(String mount);

  /// No description provided for @disksPlanCommands.
  ///
  /// In pt, this message translates to:
  /// **'Comandos que vão correr'**
  String get disksPlanCommands;

  /// No description provided for @disksPlanContinue.
  ///
  /// In pt, this message translates to:
  /// **'Continuar (vai apagar)'**
  String get disksPlanContinue;

  /// No description provided for @disksConfirmTitle.
  ///
  /// In pt, this message translates to:
  /// **'Apagar os discos?'**
  String get disksConfirmTitle;

  /// No description provided for @disksConfirmBody.
  ///
  /// In pt, this message translates to:
  /// **'Não há volta atrás. Escreve o nome do conjunto ({name}) e a tua password.'**
  String disksConfirmBody(String name);

  /// No description provided for @disksConfirmName.
  ///
  /// In pt, this message translates to:
  /// **'Nome do conjunto'**
  String get disksConfirmName;

  /// No description provided for @disksConfirmPassword.
  ///
  /// In pt, this message translates to:
  /// **'A tua password'**
  String get disksConfirmPassword;

  /// No description provided for @disksConfirmErase.
  ///
  /// In pt, this message translates to:
  /// **'Apagar e criar'**
  String get disksConfirmErase;

  /// No description provided for @gameDiskTitle.
  ///
  /// In pt, this message translates to:
  /// **'Disco de jogos'**
  String get gameDiskTitle;

  /// No description provided for @gameDiskNew.
  ///
  /// In pt, this message translates to:
  /// **'Novo disco de jogos'**
  String get gameDiskNew;

  /// No description provided for @gameDiskExplain.
  ///
  /// In pt, this message translates to:
  /// **'Um disco no servidor que o teu PC vê como seu pela rede (iSCSI), para instalar jogos (Steam, Epic…). O jogo corre no PC; o servidor só guarda os ficheiros. Usa cabo de rede de 1 Gbps: por Wi-Fi fica lento.'**
  String get gameDiskExplain;

  /// No description provided for @gameDiskOnlyLinux.
  ///
  /// In pt, this message translates to:
  /// **'O disco de jogos precisa de um servidor Linux: o Windows 10/11 e o macOS não trazem servidor iSCSI (o PC dos jogos pode ser Windows normal).'**
  String get gameDiskOnlyLinux;

  /// No description provided for @gameDiskNeedsTargetcli.
  ///
  /// In pt, this message translates to:
  /// **'Falta instalar o servidor iSCSI no Linux: sudo apt install targetcli-fb'**
  String get gameDiskNeedsTargetcli;

  /// No description provided for @gameDiskEmpty.
  ///
  /// In pt, this message translates to:
  /// **'Ainda não há discos de jogos.'**
  String get gameDiskEmpty;

  /// No description provided for @gameDiskConnected.
  ///
  /// In pt, this message translates to:
  /// **'PC ligado agora'**
  String get gameDiskConnected;

  /// No description provided for @gameDiskNotConnected.
  ///
  /// In pt, this message translates to:
  /// **'sem PC ligado'**
  String get gameDiskNotConnected;

  /// No description provided for @gameDiskForPc.
  ///
  /// In pt, this message translates to:
  /// **'só para {pc}'**
  String gameDiskForPc(String pc);

  /// No description provided for @gameDiskDelete.
  ///
  /// In pt, this message translates to:
  /// **'Apagar'**
  String get gameDiskDelete;

  /// No description provided for @gameDiskDeleteFailed.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível apagar'**
  String get gameDiskDeleteFailed;

  /// No description provided for @gameDiskCaution.
  ///
  /// In pt, this message translates to:
  /// **'Um PC de cada vez: o mesmo disco ligado a dois PCs estraga os dados. Para dois PCs, cria um disco para cada um. Os jogos não entram no backup para fora (voltam a descarregar-se).'**
  String get gameDiskCaution;

  /// No description provided for @gameDiskSize.
  ///
  /// In pt, this message translates to:
  /// **'Tamanho (GB)'**
  String get gameDiskSize;

  /// No description provided for @gameDiskWhere.
  ///
  /// In pt, this message translates to:
  /// **'Onde fica'**
  String get gameDiskWhere;

  /// No description provided for @gameDiskInPool.
  ///
  /// In pt, this message translates to:
  /// **'Conjunto ZFS \"{pool}\" (recomendado)'**
  String gameDiskInPool(String pool);

  /// No description provided for @gameDiskInFolder.
  ///
  /// In pt, this message translates to:
  /// **'Num ficheiro numa pasta'**
  String get gameDiskInFolder;

  /// No description provided for @gameDiskFolder.
  ///
  /// In pt, this message translates to:
  /// **'Pasta'**
  String get gameDiskFolder;

  /// No description provided for @gameDiskPcName.
  ///
  /// In pt, this message translates to:
  /// **'Nome iSCSI do PC'**
  String get gameDiskPcName;

  /// No description provided for @gameDiskPcNameHelp.
  ///
  /// In pt, this message translates to:
  /// **'No Windows: procura \"Iniciador iSCSI\" no Iniciar → separador \"Configuração\" → \"Nome do iniciador\". Só esse PC se pode ligar.'**
  String get gameDiskPcNameHelp;

  /// No description provided for @gameDiskCreating.
  ///
  /// In pt, this message translates to:
  /// **'A criar…'**
  String get gameDiskCreating;

  /// No description provided for @gameDiskCreate.
  ///
  /// In pt, this message translates to:
  /// **'Criar'**
  String get gameDiskCreate;

  /// No description provided for @gameDiskReadyTitle.
  ///
  /// In pt, this message translates to:
  /// **'Disco criado: liga-o no PC'**
  String get gameDiskReadyTitle;

  /// No description provided for @gameDiskServerAddress.
  ///
  /// In pt, this message translates to:
  /// **'Endereço do servidor'**
  String get gameDiskServerAddress;

  /// No description provided for @gameDiskTarget.
  ///
  /// In pt, this message translates to:
  /// **'Destino'**
  String get gameDiskTarget;

  /// No description provided for @gameDiskChapName.
  ///
  /// In pt, this message translates to:
  /// **'Nome CHAP'**
  String get gameDiskChapName;

  /// No description provided for @gameDiskChapSecret.
  ///
  /// In pt, this message translates to:
  /// **'Segredo CHAP'**
  String get gameDiskChapSecret;

  /// No description provided for @gameDiskSecretOnce.
  ///
  /// In pt, this message translates to:
  /// **'Copia o segredo agora: é a única vez que aparece.'**
  String get gameDiskSecretOnce;

  /// No description provided for @gameDiskWindowsSteps.
  ///
  /// In pt, this message translates to:
  /// **'No PC (Iniciador iSCSI): 1) Destinos → escreve o endereço do servidor (o da rede de casa) → Ligação rápida → Concluído. 2) Escolhe o destino → Ligar → marca \"Adicionar aos destinos favoritos\" → Avançadas → \"Ativar início de sessão CHAP\" → Nome e Segredo de cima → OK → OK. 3) Gestão de Discos: inicializa o disco novo (GPT), cria uma partição NTFS e dá-lhe uma letra. 4) No Steam: Definições → Armazenamento → Adicionar disco.'**
  String get gameDiskWindowsSteps;

  /// No description provided for @gameDiskDeleteTitle.
  ///
  /// In pt, this message translates to:
  /// **'Apagar \"{name}\"?'**
  String gameDiskDeleteTitle(String name);

  /// No description provided for @gameDiskDeleteBody.
  ///
  /// In pt, this message translates to:
  /// **'Apaga o disco e TODOS os jogos que lá estão. Desliga-o primeiro no PC. Escreve o nome e a tua password.'**
  String get gameDiskDeleteBody;

  /// No description provided for @serverSettingsTitle.
  ///
  /// In pt, this message translates to:
  /// **'Definições do servidor'**
  String get serverSettingsTitle;

  /// No description provided for @serverSettingsStorage.
  ///
  /// In pt, this message translates to:
  /// **'Armazenamento'**
  String get serverSettingsStorage;

  /// No description provided for @serverSettingsProtection.
  ///
  /// In pt, this message translates to:
  /// **'Proteção dos ficheiros'**
  String get serverSettingsProtection;

  /// No description provided for @serverSettingsNetwork.
  ///
  /// In pt, this message translates to:
  /// **'Rede e acesso'**
  String get serverSettingsNetwork;

  /// No description provided for @serverSettingsDisksHelp.
  ///
  /// In pt, this message translates to:
  /// **'Escolher os discos e juntá-los (um disco, espelho ou paridade)'**
  String get serverSettingsDisksHelp;

  /// No description provided for @serverSettingsMoveHelp.
  ///
  /// In pt, this message translates to:
  /// **'Passar o meu-cloud para outro disco ou conjunto (copia e mantém o antigo)'**
  String get serverSettingsMoveHelp;

  /// No description provided for @serverSettingsExternalHelp.
  ///
  /// In pt, this message translates to:
  /// **'Partilhar pastas de discos que já têm ficheiros'**
  String get serverSettingsExternalHelp;

  /// No description provided for @serverSettingsGamesHelp.
  ///
  /// In pt, this message translates to:
  /// **'Um disco que o teu PC vê como seu, para instalar jogos (servidor Linux)'**
  String get serverSettingsGamesHelp;

  /// No description provided for @serverSettingsHealthHelp.
  ///
  /// In pt, this message translates to:
  /// **'Estado dos discos, espaço livre e alertas por email'**
  String get serverSettingsHealthHelp;

  /// No description provided for @serverSettingsBackupHelp.
  ///
  /// In pt, this message translates to:
  /// **'Cópia encriptada para a nuvem, outro disco ou SFTP'**
  String get serverSettingsBackupHelp;

  /// No description provided for @serverSettingsAccessHelp.
  ///
  /// In pt, this message translates to:
  /// **'Entrar de fora de casa com HTTPS (Tailscale ou domínio)'**
  String get serverSettingsAccessHelp;

  /// No description provided for @serverSettingsNetworkHelp.
  ///
  /// In pt, this message translates to:
  /// **'Tráfego em tempo real e testes de velocidade'**
  String get serverSettingsNetworkHelp;

  /// No description provided for @vaultRecoveryTitle.
  ///
  /// In pt, this message translates to:
  /// **'Chave de recuperação'**
  String get vaultRecoveryTitle;

  /// No description provided for @vaultRecoveryExplain.
  ///
  /// In pt, this message translates to:
  /// **'Se te esqueceres da password do cofre, esta chave abre-o. Guarda-a fora deste computador (num gestor de passwords ou em papel). É a única vez que aparece: nem o servidor a conhece.'**
  String get vaultRecoveryExplain;

  /// No description provided for @vaultRecoverySaved.
  ///
  /// In pt, this message translates to:
  /// **'Guardei a chave de recuperação'**
  String get vaultRecoverySaved;

  /// No description provided for @vaultRecoveryCopy.
  ///
  /// In pt, this message translates to:
  /// **'Copiar'**
  String get vaultRecoveryCopy;

  /// No description provided for @vaultRecoveryNew.
  ///
  /// In pt, this message translates to:
  /// **'Nova chave de recuperação'**
  String get vaultRecoveryNew;

  /// No description provided for @vaultRecoveryNewConfirm.
  ///
  /// In pt, this message translates to:
  /// **'A chave de recuperação anterior deixa de servir. Continuar?'**
  String get vaultRecoveryNewConfirm;

  /// No description provided for @vaultRecoveryMissing.
  ///
  /// In pt, this message translates to:
  /// **'Este cofre ainda não tem chave de recuperação: se te esqueceres da password, perdes tudo.'**
  String get vaultRecoveryMissing;

  /// No description provided for @vaultRecoveryCreate.
  ///
  /// In pt, this message translates to:
  /// **'Criar chave de recuperação'**
  String get vaultRecoveryCreate;

  /// No description provided for @vaultUseRecovery.
  ///
  /// In pt, this message translates to:
  /// **'Esqueci-me da password: usar a chave de recuperação'**
  String get vaultUseRecovery;

  /// No description provided for @vaultRecoverTitle.
  ///
  /// In pt, this message translates to:
  /// **'Recuperar o cofre'**
  String get vaultRecoverTitle;

  /// No description provided for @vaultRecoveryField.
  ///
  /// In pt, this message translates to:
  /// **'Chave de recuperação'**
  String get vaultRecoveryField;

  /// No description provided for @vaultNewPassword.
  ///
  /// In pt, this message translates to:
  /// **'Password nova do cofre'**
  String get vaultNewPassword;

  /// No description provided for @vaultRecoverAction.
  ///
  /// In pt, this message translates to:
  /// **'Recuperar'**
  String get vaultRecoverAction;

  /// No description provided for @vaultWrongRecovery.
  ///
  /// In pt, this message translates to:
  /// **'Essa chave de recuperação não abre este cofre.'**
  String get vaultWrongRecovery;

  /// No description provided for @vaultChangePassword.
  ///
  /// In pt, this message translates to:
  /// **'Mudar a password'**
  String get vaultChangePassword;

  /// No description provided for @vaultPasswordChanged.
  ///
  /// In pt, this message translates to:
  /// **'Password do cofre mudada.'**
  String get vaultPasswordChanged;

  /// No description provided for @vaultDestroyInstead.
  ///
  /// In pt, this message translates to:
  /// **'Não tenho a chave: apagar o cofre'**
  String get vaultDestroyInstead;

  /// No description provided for @disksPoolTitle.
  ///
  /// In pt, this message translates to:
  /// **'Conjunto \"{name}\"'**
  String disksPoolTitle(String name);

  /// No description provided for @disksPoolState.
  ///
  /// In pt, this message translates to:
  /// **'Estado: {state}'**
  String disksPoolState(String state);

  /// No description provided for @disksPoolMembers.
  ///
  /// In pt, this message translates to:
  /// **'Discos do conjunto'**
  String get disksPoolMembers;

  /// No description provided for @disksResilver.
  ///
  /// In pt, this message translates to:
  /// **'A reconstruir: {percent}% (faltam {eta})'**
  String disksResilver(String percent, String eta);

  /// No description provided for @disksResilverNoEta.
  ///
  /// In pt, this message translates to:
  /// **'A reconstruir: {percent}%'**
  String disksResilverNoEta(String percent);

  /// No description provided for @disksResilverHelp.
  ///
  /// In pt, this message translates to:
  /// **'Os ficheiros continuam acessíveis durante a reconstrução. Não desligues o servidor.'**
  String get disksResilverHelp;

  /// No description provided for @disksDegradedHelp.
  ///
  /// In pt, this message translates to:
  /// **'Um disco falhou: os ficheiros estão bem, mas o conjunto já não aguenta outra avaria. Liga um disco novo e carrega em \"Trocar\" no disco avariado.'**
  String get disksDegradedHelp;

  /// No description provided for @disksReplace.
  ///
  /// In pt, this message translates to:
  /// **'Trocar'**
  String get disksReplace;

  /// No description provided for @disksReplaceTitle.
  ///
  /// In pt, this message translates to:
  /// **'Trocar {disk}'**
  String disksReplaceTitle(String disk);

  /// No description provided for @disksReplaceChoose.
  ///
  /// In pt, this message translates to:
  /// **'Escolhe o disco novo (do mesmo tamanho ou maior):'**
  String get disksReplaceChoose;

  /// No description provided for @disksReplaceNoFree.
  ///
  /// In pt, this message translates to:
  /// **'Não há discos livres: liga um disco novo e atualiza.'**
  String get disksReplaceNoFree;

  /// No description provided for @disksReplaceStarted.
  ///
  /// In pt, this message translates to:
  /// **'Troca começada: a reconstrução aparece aqui.'**
  String get disksReplaceStarted;

  /// No description provided for @disksPoolOpen.
  ///
  /// In pt, this message translates to:
  /// **'Ver discos e trocar'**
  String get disksPoolOpen;

  /// No description provided for @vaultPreview.
  ///
  /// In pt, this message translates to:
  /// **'Ver'**
  String get vaultPreview;

  /// No description provided for @vaultPreviewTooBig.
  ///
  /// In pt, this message translates to:
  /// **'Este ficheiro é grande demais para ver aqui: descarrega-o.'**
  String get vaultPreviewTooBig;

  /// No description provided for @tryAgain.
  ///
  /// In pt, this message translates to:
  /// **'Tentar outra vez'**
  String get tryAgain;

  /// No description provided for @invitesTitle.
  ///
  /// In pt, this message translates to:
  /// **'Convites'**
  String get invitesTitle;

  /// No description provided for @invitesIntro.
  ///
  /// In pt, this message translates to:
  /// **'Para criar a conta de alguém da família, cria um convite e envia-lhe o código. Na app, a pessoa toca em \"Tenho um convite\" no ecrã de entrada.'**
  String get invitesIntro;

  /// No description provided for @invitesEmpty.
  ///
  /// In pt, this message translates to:
  /// **'Ainda não há convites.'**
  String get invitesEmpty;

  /// No description provided for @invitesNew.
  ///
  /// In pt, this message translates to:
  /// **'Novo convite'**
  String get invitesNew;

  /// No description provided for @invitesCreate.
  ///
  /// In pt, this message translates to:
  /// **'Criar'**
  String get invitesCreate;

  /// No description provided for @invitesValidity.
  ///
  /// In pt, this message translates to:
  /// **'Válido durante:'**
  String get invitesValidity;

  /// No description provided for @invitesDays.
  ///
  /// In pt, this message translates to:
  /// **'{count, plural, =1{1 dia} other{{count} dias}}'**
  String invitesDays(int count);

  /// No description provided for @invitesRole.
  ///
  /// In pt, this message translates to:
  /// **'A nova conta será:'**
  String get invitesRole;

  /// No description provided for @invitesAdminWarning.
  ///
  /// In pt, this message translates to:
  /// **'Um administrador pode gerir o servidor, os discos e as outras contas.'**
  String get invitesAdminWarning;

  /// No description provided for @invitesActive.
  ///
  /// In pt, this message translates to:
  /// **'Por usar · válido até {date}'**
  String invitesActive(String date);

  /// No description provided for @invitesUsed.
  ///
  /// In pt, this message translates to:
  /// **'Usado'**
  String get invitesUsed;

  /// No description provided for @invitesExpired.
  ///
  /// In pt, this message translates to:
  /// **'Expirado'**
  String get invitesExpired;

  /// No description provided for @invitesCreated.
  ///
  /// In pt, this message translates to:
  /// **'criado a {date}'**
  String invitesCreated(String date);

  /// No description provided for @invitesRevoke.
  ///
  /// In pt, this message translates to:
  /// **'Revogar'**
  String get invitesRevoke;

  /// No description provided for @invitesRevokeConfirm.
  ///
  /// In pt, this message translates to:
  /// **'Revogar este convite?'**
  String get invitesRevokeConfirm;

  /// No description provided for @invitesRevokeText.
  ///
  /// In pt, this message translates to:
  /// **'O código deixa de servir para criar conta.'**
  String get invitesRevokeText;

  /// No description provided for @invitesCodeTitle.
  ///
  /// In pt, this message translates to:
  /// **'Convite criado'**
  String get invitesCodeTitle;

  /// No description provided for @invitesCodeOnce.
  ///
  /// In pt, this message translates to:
  /// **'Copia ou partilha o código agora: por segurança, não volta a aparecer.'**
  String get invitesCodeOnce;

  /// No description provided for @invitesCopied.
  ///
  /// In pt, this message translates to:
  /// **'Código copiado'**
  String get invitesCopied;

  /// No description provided for @invitesShareText.
  ///
  /// In pt, this message translates to:
  /// **'Convite para o meu-cloud. Na app, toca em \"Tenho um convite\" e usa o código: {code}'**
  String invitesShareText(String code);

  /// No description provided for @loginHaveInvite.
  ///
  /// In pt, this message translates to:
  /// **'Tenho um convite'**
  String get loginHaveInvite;

  /// No description provided for @registerTitle.
  ///
  /// In pt, this message translates to:
  /// **'Criar conta'**
  String get registerTitle;

  /// No description provided for @registerIntro.
  ///
  /// In pt, this message translates to:
  /// **'Escreve o código do convite que recebeste e escolhe o teu nome de utilizador e password.'**
  String get registerIntro;

  /// No description provided for @registerCode.
  ///
  /// In pt, this message translates to:
  /// **'Código do convite'**
  String get registerCode;

  /// No description provided for @registerEmail.
  ///
  /// In pt, this message translates to:
  /// **'Email'**
  String get registerEmail;

  /// No description provided for @registerEmailHelp.
  ///
  /// In pt, this message translates to:
  /// **'Serve para recuperar a password.'**
  String get registerEmailHelp;

  /// No description provided for @registerEmailInvalid.
  ///
  /// In pt, this message translates to:
  /// **'Email inválido'**
  String get registerEmailInvalid;

  /// No description provided for @registerSubmit.
  ///
  /// In pt, this message translates to:
  /// **'Criar conta'**
  String get registerSubmit;

  /// No description provided for @accountChangePassword.
  ///
  /// In pt, this message translates to:
  /// **'Mudar password'**
  String get accountChangePassword;

  /// No description provided for @accountChangeEmail.
  ///
  /// In pt, this message translates to:
  /// **'Mudar email'**
  String get accountChangeEmail;

  /// No description provided for @accountCurrentPassword.
  ///
  /// In pt, this message translates to:
  /// **'Password atual'**
  String get accountCurrentPassword;

  /// No description provided for @accountNewEmail.
  ///
  /// In pt, this message translates to:
  /// **'Novo email'**
  String get accountNewEmail;

  /// No description provided for @accountPasswordChanged.
  ///
  /// In pt, this message translates to:
  /// **'Password mudada. As outras sessões foram terminadas.'**
  String get accountPasswordChanged;

  /// No description provided for @accountEmailChanged.
  ///
  /// In pt, this message translates to:
  /// **'Email mudado.'**
  String get accountEmailChanged;

  /// No description provided for @registerRepeat.
  ///
  /// In pt, this message translates to:
  /// **'Repetir password'**
  String get registerRepeat;

  /// No description provided for @updatesTitle.
  ///
  /// In pt, this message translates to:
  /// **'Atualizações'**
  String get updatesTitle;

  /// No description provided for @serverSettingsUpdatesHelp.
  ///
  /// In pt, this message translates to:
  /// **'Versão instalada e versões novas do servidor'**
  String get serverSettingsUpdatesHelp;

  /// No description provided for @updatesCheckNow.
  ///
  /// In pt, this message translates to:
  /// **'Procurar atualizações'**
  String get updatesCheckNow;

  /// No description provided for @updatesCurrent.
  ///
  /// In pt, this message translates to:
  /// **'Versão instalada: {version}'**
  String updatesCurrent(String version);

  /// No description provided for @updatesAvailable.
  ///
  /// In pt, this message translates to:
  /// **'Há uma versão nova: {version}'**
  String updatesAvailable(String version);

  /// No description provided for @updatesUpToDate.
  ///
  /// In pt, this message translates to:
  /// **'O servidor está atualizado'**
  String get updatesUpToDate;

  /// No description provided for @updatesInstalling.
  ///
  /// In pt, this message translates to:
  /// **'A instalar a atualização… O servidor reinicia sozinho dentro de 1 ou 2 minutos.'**
  String get updatesInstalling;

  /// No description provided for @updatesNeverChecked.
  ///
  /// In pt, this message translates to:
  /// **'Ainda não foi verificado'**
  String get updatesNeverChecked;

  /// No description provided for @updatesCheckedAt.
  ///
  /// In pt, this message translates to:
  /// **'Verificado em {when}'**
  String updatesCheckedAt(String when);

  /// No description provided for @updatesLastFailed.
  ///
  /// In pt, this message translates to:
  /// **'A última tentativa falhou. Tenta outra vez mais tarde.'**
  String get updatesLastFailed;

  /// No description provided for @updatesInstall.
  ///
  /// In pt, this message translates to:
  /// **'Atualizar agora'**
  String get updatesInstall;

  /// No description provided for @updatesInstallConfirmTitle.
  ///
  /// In pt, this message translates to:
  /// **'Atualizar para a versão {version}?'**
  String updatesInstallConfirmTitle(String version);

  /// No description provided for @updatesInstallConfirmBody.
  ///
  /// In pt, this message translates to:
  /// **'O servidor vai parar durante 1 ou 2 minutos enquanto instala, e quem estiver a usar a cloud perde a ligação até ele voltar. Os ficheiros e as definições não mudam.'**
  String get updatesInstallConfirmBody;

  /// No description provided for @updatesManual.
  ///
  /// In pt, this message translates to:
  /// **'Este servidor não foi instalado por um instalador oficial: descarrega a versão nova na página de instaladores e instala-a à mão.'**
  String get updatesManual;

  /// No description provided for @updatesNotes.
  ///
  /// In pt, this message translates to:
  /// **'Novidades'**
  String get updatesNotes;

  /// No description provided for @updatesAuto.
  ///
  /// In pt, this message translates to:
  /// **'Instalar sozinho de madrugada'**
  String get updatesAuto;

  /// No description provided for @updatesAutoHelp.
  ///
  /// In pt, this message translates to:
  /// **'Entre as 04:00 e as 05:00 (hora do servidor). Se estiver desligado, o servidor só avisa.'**
  String get updatesAutoHelp;

  /// No description provided for @updatesSignedNote.
  ///
  /// In pt, this message translates to:
  /// **'Só são instaladas versões assinadas pela chave oficial do Meu Cloud; uma versão sem assinatura válida é recusada.'**
  String get updatesSignedNote;

  /// No description provided for @legalLicense.
  ///
  /// In pt, this message translates to:
  /// **'Licença'**
  String get legalLicense;

  /// No description provided for @legalTerms.
  ///
  /// In pt, this message translates to:
  /// **'Termos e privacidade'**
  String get legalTerms;

  /// No description provided for @legalOpenSource.
  ///
  /// In pt, this message translates to:
  /// **'Licenças de código aberto'**
  String get legalOpenSource;

  /// No description provided for @legalLoadError.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível carregar o texto.'**
  String get legalLoadError;

  /// No description provided for @legalAcceptPrefix.
  ///
  /// In pt, this message translates to:
  /// **'Li e aceito '**
  String get legalAcceptPrefix;

  /// No description provided for @legalAnd.
  ///
  /// In pt, this message translates to:
  /// **' e '**
  String get legalAnd;

  /// No description provided for @legalMustAccept.
  ///
  /// In pt, this message translates to:
  /// **'Para continuar tens de aceitar.'**
  String get legalMustAccept;

  /// No description provided for @legalGateExplain.
  ///
  /// In pt, this message translates to:
  /// **'Os Termos de utilização e privacidade deste servidor são novos ou mudaram. Lê-os e aceita para continuar.'**
  String get legalGateExplain;

  /// No description provided for @legalRead.
  ///
  /// In pt, this message translates to:
  /// **'Ler os Termos'**
  String get legalRead;

  /// No description provided for @legalAccept.
  ///
  /// In pt, this message translates to:
  /// **'Aceito'**
  String get legalAccept;

  /// No description provided for @legalDecline.
  ///
  /// In pt, this message translates to:
  /// **'Não aceito (sair)'**
  String get legalDecline;

  /// No description provided for @accountLogoutOthers.
  ///
  /// In pt, this message translates to:
  /// **'Terminar sessão nos outros aparelhos'**
  String get accountLogoutOthers;

  /// No description provided for @accountLogoutOthersExplain.
  ///
  /// In pt, this message translates to:
  /// **'Para um telemóvel perdido ou um computador emprestado'**
  String get accountLogoutOthersExplain;

  /// No description provided for @accountLogoutOthersConfirm.
  ///
  /// In pt, this message translates to:
  /// **'Todos os outros aparelhos com esta conta vão ter de entrar outra vez. Este aparelho continua com sessão.'**
  String get accountLogoutOthersConfirm;

  /// No description provided for @accountLogoutOthersAction.
  ///
  /// In pt, this message translates to:
  /// **'Terminar'**
  String get accountLogoutOthersAction;

  /// No description provided for @accountLogoutOthersDone.
  ///
  /// In pt, this message translates to:
  /// **'Sessão terminada nos outros aparelhos'**
  String get accountLogoutOthersDone;

  /// No description provided for @accountExport.
  ///
  /// In pt, this message translates to:
  /// **'Exportar os meus dados'**
  String get accountExport;

  /// No description provided for @accountExportExplain.
  ///
  /// In pt, this message translates to:
  /// **'Um ZIP com a conta, os ficheiros pessoais, links, partilhas e o Cofre (encriptado)'**
  String get accountExportExplain;

  /// No description provided for @accountExportStarted.
  ///
  /// In pt, this message translates to:
  /// **'A exportação começou: o browser está a descarregar o ZIP.'**
  String get accountExportStarted;

  /// No description provided for @accountExportPreparing.
  ///
  /// In pt, this message translates to:
  /// **'A preparar a exportação… pode demorar.'**
  String get accountExportPreparing;

  /// No description provided for @accountExportTooBig.
  ///
  /// In pt, this message translates to:
  /// **'A exportação tem mais de 300 MB: usa o browser de um computador.'**
  String get accountExportTooBig;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'pt'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'pt':
      return AppLocalizationsPt();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
