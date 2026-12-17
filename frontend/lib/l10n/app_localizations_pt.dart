// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Portuguese (`pt`).
class AppLocalizationsPt extends AppLocalizations {
  AppLocalizationsPt([String locale = 'pt']) : super(locale);

  @override
  String get appTitle => 'Meu Cloud';

  @override
  String get cancel => 'Cancelar';

  @override
  String get discardTitle => 'Descartar o que escreveste?';

  @override
  String get discardBody =>
      'Se saíres agora, perdes o que preencheste neste formulário.';

  @override
  String get keepEditing => 'Continuar a editar';

  @override
  String get discard => 'Descartar';

  @override
  String get close => 'Fechar';

  @override
  String get ok => 'OK';

  @override
  String get password => 'Password';

  @override
  String get required => 'Obrigatório';

  @override
  String get loadError => 'Erro ao carregar';

  @override
  String get download => 'Descarregar';

  @override
  String get spacePersonal => 'Pessoal';

  @override
  String get spaceShared => 'Partilhado';

  @override
  String get decimalSeparator => ',';

  @override
  String durationDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count dias',
      one: '1 dia',
    );
    return '$_temp0';
  }

  @override
  String durationHours(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count horas',
      one: '1 hora',
    );
    return '$_temp0';
  }

  @override
  String get errorUnexpectedResponse => 'Resposta inesperada do servidor';

  @override
  String get errorUnknown => 'Erro desconhecido';

  @override
  String get errorUnexpected => 'Algo correu mal. Tenta outra vez.';

  @override
  String get errorNetwork =>
      'Não foi possível contactar o servidor. Verifica a tua ligação.';

  @override
  String get errorFileShorter =>
      'O ficheiro acabou antes do esperado (mudou entretanto?)';

  @override
  String errorReadFile(String name) {
    return 'Não foi possível ler \"$name\"';
  }

  @override
  String get errorReadFolder => 'Não foi possível ler o conteúdo de uma pasta';

  @override
  String get sortName => 'Nome';

  @override
  String get sortModified => 'Data de modificação';

  @override
  String get sortSize => 'Tamanho';

  @override
  String get sortType => 'Tipo';

  @override
  String get viewDetails => 'Detalhes';

  @override
  String get viewList => 'Lista';

  @override
  String get viewMediumIcons => 'Ícones médios';

  @override
  String get viewLargeIcons => 'Ícones grandes';

  @override
  String get linkNoExpiry => 'Sem fim';

  @override
  String get language => 'Língua';

  @override
  String get languageDevice => 'A do dispositivo';

  @override
  String get theme => 'Tema';

  @override
  String get themeDevice => 'O do dispositivo';

  @override
  String get themeLight => 'Claro';

  @override
  String get themeDark => 'Escuro';

  @override
  String get loginServerError => 'Não foi possível ligar ao servidor';

  @override
  String loginFailed(String error) {
    return 'Não foi possível iniciar sessão ($error)';
  }

  @override
  String get loginServer => 'Servidor';

  @override
  String get loginServerHint => 'ex.: 100.116.60.28:3000';

  @override
  String get loginServerInvalid => 'Endereço inválido';

  @override
  String get loginUsername => 'Utilizador';

  @override
  String get passwordHide => 'Esconder password';

  @override
  String get passwordShow => 'Mostrar password';

  @override
  String get loginSubmit => 'Entrar';

  @override
  String get loginForgot => 'Esqueci-me da password';

  @override
  String get forgotTitle => 'Recuperar password';

  @override
  String get forgotCodeSent =>
      'Se a conta existir e tiver email, enviámos um código de 6 dígitos. Escreve-o abaixo com a nova password.';

  @override
  String get forgotIntro =>
      'Indica o teu nome de utilizador ou email. Vamos enviar um código para o email da conta.';

  @override
  String get forgotLogin => 'Utilizador ou email';

  @override
  String get forgotCode => 'Código (6 dígitos)';

  @override
  String get forgotCodeInvalid => 'O código tem 6 dígitos';

  @override
  String get forgotNewPassword => 'Nova password';

  @override
  String get passwordMinLength => 'Pelo menos 8 caracteres';

  @override
  String get forgotRepeat => 'Repetir nova password';

  @override
  String get forgotMismatch => 'As passwords não coincidem';

  @override
  String get forgotSave => 'Guardar nova password';

  @override
  String get forgotSend => 'Enviar código';

  @override
  String get forgotResend => 'Não recebi — enviar outro código';

  @override
  String get accountTitle => 'A minha conta';

  @override
  String get roleAdmin => 'Administrador';

  @override
  String get roleUser => 'Utilizador';

  @override
  String get accountDeleteSection => 'Apagar a conta';

  @override
  String get accountDeleteExplain =>
      'Apaga de vez a tua conta e os teus ficheiros pessoais, incluindo o Lixo, os favoritos, os links e as pastas que partilhaste. O que puseste no espaço partilhado fica, porque é de todos. Não dá para desfazer.';

  @override
  String get accountDelete => 'Apagar conta';

  @override
  String get accountTypePassword => 'Escreve a tua password';

  @override
  String get accountDeleteConfirm => 'Apagar a conta de vez?';

  @override
  String get accountDeleteConfirmText =>
      'Para confirmar, escreve a tua password.';

  @override
  String get quickAccessTitle => 'Acesso rápido';

  @override
  String get quickRecent => 'Recentes';

  @override
  String get quickFavorites => 'Favoritos';

  @override
  String get quickNoFiles => 'Ainda não há ficheiros.';

  @override
  String get quickNoFavorites =>
      'Ainda não tens favoritos. No menu de um ficheiro ou pasta, usa \"Adicionar aos favoritos\".';

  @override
  String get linkCopied => 'Link copiado';

  @override
  String get linkRevokeTitle => 'Revogar link?';

  @override
  String get linkRevoke => 'Revogar';

  @override
  String get linkRevoked => 'Link revogado';

  @override
  String get myLinksTitle => 'Os meus links';

  @override
  String get linkCopy => 'Copiar link';

  @override
  String get linkNoEnd => 'sem fim';

  @override
  String get linkExpired => 'expirado';

  @override
  String get linkWithPassword => 'com password';

  @override
  String linkRevokeText(String name) {
    return 'Quem tiver o link de \"$name\" deixa de conseguir abri-lo.';
  }

  @override
  String linkExpiresOn(String date) {
    return 'expira a $date';
  }

  @override
  String get myLinksEmpty =>
      'Ainda não criaste links. Num ficheiro ou pasta, usa \"Partilhar link\".';

  @override
  String get linkCreate => 'Criar link';

  @override
  String get linkWhoCanSee =>
      'Quem tiver o link pode ver e descarregar, sem conta.';

  @override
  String get linkValidity => 'Validade';

  @override
  String get linkPasswordOptional => 'Password (opcional)';

  @override
  String get linkPasswordHelp =>
      'Se definires, quem abre o link tem de a escrever.';

  @override
  String get linkNeverExpires => 'Não expira.';

  @override
  String get linkProtected => 'Protegido por password.';

  @override
  String shareTitle(String name) {
    return 'Partilhar \"$name\"';
  }

  @override
  String linkExpiresIn(String time) {
    return 'Expira em $time.';
  }

  @override
  String get linkReachNote =>
      'Só funciona para quem consegue chegar ao servidor (hoje: pela Tailscale ou pela rede de casa). Podes revogá-lo em \"Os meus links\".';

  @override
  String get folderUp => 'Pasta acima';

  @override
  String get folderEmpty => 'Pasta vazia';

  @override
  String get linkNeedsPassword => 'Este link está protegido por password.';

  @override
  String get linkOpen => 'Abrir';

  @override
  String get shareUsername => 'Nome de utilizador';

  @override
  String get shareAction => 'Partilhar';

  @override
  String get shareCanEdit => 'Pode editar';

  @override
  String get shareCanEditHelp =>
      'Enviar, mudar o nome e apagar. Desligado: só ver e descarregar.';

  @override
  String get shareWithAccess => 'Com acesso';

  @override
  String get shareNobody => 'Ainda ninguém.';

  @override
  String get shareViewOnly => 'Só ver';

  @override
  String shareRemoveAccess(String user) {
    return 'Retirar acesso a $user';
  }

  @override
  String get storageCloudQuota => 'Quota da cloud';

  @override
  String get storageTitle => 'Armazenamento';

  @override
  String get refresh => 'Atualizar';

  @override
  String get storageLocal => 'Local';

  @override
  String get storageServerFolder => 'Pasta no servidor';

  @override
  String get storageServerDisk => 'Disco do servidor';

  @override
  String get storageOthers => 'Outros';

  @override
  String get storageFree => 'Livre';

  @override
  String get storageTotal => 'Total';

  @override
  String get storageEditCloudQuota => 'Alterar quota da cloud';

  @override
  String get storageFiles => 'Ficheiros';

  @override
  String get storagePersonalSpaces => 'Espaços pessoais';

  @override
  String get storageSharedSpace => 'Espaço partilhado';

  @override
  String get storageUsers => 'Utilizadores';

  @override
  String get storageMySpace => 'O meu espaço';

  @override
  String get storagePerUser => 'Por utilizador';

  @override
  String get storageUsed => 'Ocupado';

  @override
  String get storageQuotaInvalid => 'Indica um valor em GB maior que 0';

  @override
  String get storageLimit => 'Limite';

  @override
  String get storageNoLimit => 'Sem limite';

  @override
  String get save => 'Guardar';

  @override
  String get storageStatus => 'Estado';

  @override
  String get storageAvailable => 'Disponível';

  @override
  String storageUserQuota(String user) {
    return 'Quota de $user';
  }

  @override
  String storageEditUserQuota(String user) {
    return 'Alterar quota de $user';
  }

  @override
  String storageFileCount(int count) {
    return '$count ficheiro(s)';
  }

  @override
  String storageUpdatedAt(String time) {
    return 'Atualizado às $time';
  }

  @override
  String storageUsedNoLimit(String used) {
    return '$used · sem limite';
  }

  @override
  String storageUsedOf(String used, String total, int percent) {
    return '$used de $total ($percent%)';
  }

  @override
  String get trashDeleteForever => 'Apagar de vez';

  @override
  String get trashDeleteConfirm => 'Apagar de vez?';

  @override
  String get trashEmptyConfirm => 'Esvaziar o Lixo?';

  @override
  String get trashEmptyText =>
      'Todos os itens do Lixo serão apagados do servidor. Não é possível desfazer.';

  @override
  String get trashEmptied => 'Lixo esvaziado';

  @override
  String get trashIsEmpty => 'O Lixo está vazio';

  @override
  String get trashRoot => 'raiz';

  @override
  String get deselectAll => 'Desmarcar tudo';

  @override
  String get selectAll => 'Selecionar tudo';

  @override
  String get trashRestore => 'Restaurar';

  @override
  String get trashEmpty => 'Esvaziar o Lixo';

  @override
  String get trashAutoDeleteUnknown =>
      'Os itens são apagados de vez automaticamente passado algum tempo.';

  @override
  String trashRestored(int count) {
    return '$count item(s) restaurado(s)';
  }

  @override
  String trashDeleteText(int count) {
    return '$count item(s) serão apagados do servidor. Não é possível desfazer.';
  }

  @override
  String trashDeleted(int count) {
    return '$count item(s) apagado(s) de vez';
  }

  @override
  String trashAutoDelete(String time) {
    return 'Os itens são apagados de vez automaticamente $time depois de irem para o Lixo.';
  }

  @override
  String trashItemDetails(String details, String where, String time) {
    return '$details · estava em $where\nApagado de vez dentro de $time';
  }

  @override
  String selectedCount(int count) {
    return '$count selecionado(s)';
  }

  @override
  String trashTitle(String space) {
    return 'Lixo ($space)';
  }

  @override
  String get spacePersonalLower => 'pessoal';

  @override
  String get spaceSharedLower => 'partilhado';

  @override
  String get previous => 'Anterior';

  @override
  String get next => 'Seguinte';

  @override
  String get viewerCantOpen => 'Não foi possível abrir este ficheiro';

  @override
  String get viewerCantOpenImage => 'Não foi possível abrir a imagem';

  @override
  String get viewerWatchVideo => 'Ver vídeo';

  @override
  String viewerPosition(int index, int total) {
    return '$index de $total';
  }

  @override
  String get videoCantPlay => 'Não foi possível reproduzir o vídeo';

  @override
  String get videoPause => 'Pausa';

  @override
  String get videoPlay => 'Reproduzir';

  @override
  String get backupNoAccessSnack =>
      'Sem acesso às fotos, o backup não pode ser ligado.';

  @override
  String get settings => 'Definições';

  @override
  String get backupTitle => 'Backup de fotos';

  @override
  String backupIndicator(int count) {
    return 'Backup de fotos: faltam $count';
  }

  @override
  String get backupAuto => 'Backup automático';

  @override
  String get backupAppNoAccess => 'A app não tem acesso às fotos';

  @override
  String get backupGrantAccess => 'Dar acesso';

  @override
  String get backupLimited => 'Acesso só a algumas fotos';

  @override
  String get backupLimitedHelp =>
      'Só as fotos que escolheste ao dar acesso entram no backup.';

  @override
  String get backupOptions => 'Opções';

  @override
  String get backupIncludeVideos => 'Incluir vídeos';

  @override
  String get backupMobileData => 'Usar dados móveis';

  @override
  String get backupMobileDataHelp => 'Desligado: só envia com Wi-Fi.';

  @override
  String get backupAlbums => 'Álbuns a copiar';

  @override
  String get backupNoAlbums => 'Nenhum álbum encontrado.';

  @override
  String get backupRunNow => 'Fazer backup agora';

  @override
  String get backupNoAccess => 'Sem acesso às fotos';

  @override
  String get backupSessionExpired => 'Sessão expirada';

  @override
  String get backupStoppedError => 'O backup parou com um erro';

  @override
  String get backupNeverRan => 'Ainda não correu';

  @override
  String get backupAllCopied => 'Tudo copiado';

  @override
  String get agoNow => 'agora mesmo';

  @override
  String backupAutoHelp(String folder) {
    return 'Copia as fotos e vídeos do telemóvel para \"$folder\", por ano e mês.';
  }

  @override
  String get backupBackgroundNote =>
      'Com a app fechada, o Android faz o backup mais ou menos de 30 em 30 minutos, quando há rede e bateria suficiente. Ao abrir a app, faz logo uma passagem. Se um envio ficar a meio, continua de onde parou.';

  @override
  String backupAlbumCount(int count) {
    return '$count itens';
  }

  @override
  String backupCurrentProgress(String name, String sent, String size) {
    return '$name · $sent de $size';
  }

  @override
  String backupLastCheck(String when) {
    return 'Última verificação: $when';
  }

  @override
  String backupNotCopied(int count) {
    return 'Não copiados ($count):';
  }

  @override
  String backupCopying(int current, int total) {
    return 'A copiar $current de $total';
  }

  @override
  String backupWaitingWifi(String pending) {
    return 'À espera de Wi-Fi$pending';
  }

  @override
  String backupNoServer(String pending) {
    return 'Sem ligação ao servidor$pending';
  }

  @override
  String backupRemaining(int count) {
    return 'Faltam $count — continua na próxima passagem';
  }

  @override
  String backupPending(int count) {
    return ' ($count por copiar)';
  }

  @override
  String agoMinutes(int count) {
    return 'há $count min';
  }

  @override
  String agoHours(int count) {
    return 'há $count h';
  }

  @override
  String agoDays(int count) {
    return 'há $count dia(s)';
  }

  @override
  String backupUnexpected(String error) {
    return 'Erro inesperado: $error';
  }

  @override
  String get backupOtherAccount =>
      'A app tem outra conta aberta. Liga o backup outra vez.';

  @override
  String get backupNoAccessDot => 'A app não tem acesso às fotos.';

  @override
  String backupGone(String name) {
    return '$name (já não existe no telemóvel)';
  }

  @override
  String backupFileError(String name, String error) {
    return '$name ($error)';
  }

  @override
  String backupCantRead(String name, String error) {
    return '$name (não foi possível ler: $error)';
  }

  @override
  String get backupSessionExpiredLong =>
      'A sessão expirou. Entra outra vez na app.';

  @override
  String get backupNoServerLong =>
      'Sem ligação ao servidor. Tenta outra vez mais tarde.';

  @override
  String get leaveFolderTitle => 'Sair da pasta?';

  @override
  String get leave => 'Sair';

  @override
  String get uploadBusy => 'Já há um envio a decorrer. Espera que termine.';

  @override
  String get downloadZip => 'Descarregar em ZIP';

  @override
  String get favoriteRemove => 'Remover dos favoritos';

  @override
  String get favoriteAdd => 'Adicionar aos favoritos';

  @override
  String get shareWithPeople => 'Partilhar com pessoas';

  @override
  String get shareLink => 'Partilhar link';

  @override
  String get rename => 'Mudar o nome';

  @override
  String get copy => 'Copiar';

  @override
  String get cut => 'Cortar (mover)';

  @override
  String get select => 'Selecionar';

  @override
  String get zipTooBig =>
      'ZIP demasiado grande para guardar no telemóvel (máx. 300 MB, por agora).';

  @override
  String get fileTooBig =>
      'Ficheiro demasiado grande para guardar no telemóvel (máx. 300 MB, por agora).';

  @override
  String get deleteConfirm => 'Apagar?';

  @override
  String get deleteGoesToTrash => 'Vai para o Lixo, de onde o podes restaurar.';

  @override
  String get delete => 'Apagar';

  @override
  String get viewTrash => 'Ver Lixo';

  @override
  String get uploading => 'A enviar';

  @override
  String get downloading => 'A descarregar';

  @override
  String get downloadZipShort => 'Descarregar (ZIP)';

  @override
  String get deleteSelected => 'Apagar selecionados';

  @override
  String get sort => 'Ordenar';

  @override
  String get ascending => 'Crescente';

  @override
  String get descending => 'Decrescente';

  @override
  String get view => 'Ver';

  @override
  String get newFolder => 'Nova pasta';

  @override
  String get uploadFolder => 'Enviar pasta';

  @override
  String get search => 'Pesquisar';

  @override
  String get recentAndFavorites => 'Recentes e favoritos';

  @override
  String get moreOptions => 'Mais opções';

  @override
  String get navFiles => 'Ficheiros';

  @override
  String get navMore => 'Mais';

  @override
  String get onboardingSkip => 'Saltar';

  @override
  String get onboardingNext => 'Seguinte';

  @override
  String get onboardingStart => 'Começar';

  @override
  String get onboardingHelp => 'Como usar a Meu Cloud';

  @override
  String onboardingStep(int current, int total) {
    return 'Passo $current de $total';
  }

  @override
  String get onboardingWelcomeTitle => 'Bem-vindo à Meu Cloud';

  @override
  String get onboardingWelcomeBody =>
      'Os teus ficheiros ficam no teu servidor, em tua casa, e não na nuvem de outra empresa. Chegas-lhes daqui, do telemóvel ou do browser.';

  @override
  String get onboardingFilesTitle => 'Enviar e organizar';

  @override
  String get onboardingFilesBody =>
      'Toca em «Enviar» para guardar ficheiros e cria pastas para os arrumar. Em cima escolhes o espaço: Pessoal (só teu), Partilhado (de todos na cloud) ou Comigo (o que partilharam contigo).';

  @override
  String get onboardingPhotosTitle => 'As tuas fotos';

  @override
  String get onboardingPhotosBody =>
      'No separador «Fotos» vês as tuas fotos e vídeos por data e num mapa, pelo sítio onde foram tiradas.';

  @override
  String get onboardingPhotosBackup =>
      'Neste telemóvel, as fotos novas podem ir sozinhas para a cloud: liga em Mais → Backup de fotos.';

  @override
  String get onboardingShareTitle => 'Partilhar';

  @override
  String get onboardingShareBody =>
      'No menu de um ficheiro ou pasta (toque longo ou ⋮): cria um link para quem não tem conta, com validade e password, pede ficheiros a alguém, ou partilha uma pasta com pessoas da cloud.';

  @override
  String get onboardingAdminTitle => 'Tu geres o servidor';

  @override
  String get onboardingAdminBody =>
      'Em Mais → Definições do servidor vês o espaço e a saúde dos discos, configuras o backup para fora de casa e o acesso pela internet. Tudo pela app.';

  @override
  String get moreSharing => 'Partilha';

  @override
  String get moreTools => 'Ferramentas';

  @override
  String get moreAccount => 'Conta';

  @override
  String get trash => 'Lixo';

  @override
  String get searchMoreResults =>
      'Há mais resultados. Escreve mais palavras para afinar a pesquisa.';

  @override
  String get cancelSelection => 'Cancelar seleção';

  @override
  String get closeSearch => 'Fechar pesquisa';

  @override
  String get searchEverywhere => 'Pesquisar em todo o espaço';

  @override
  String get clear => 'Limpar';

  @override
  String get spaceIncoming => 'Comigo';

  @override
  String get upload => 'Enviar';

  @override
  String get noSharesWithMe => 'Ainda ninguém partilhou pastas contigo.';

  @override
  String get leaveFolder => 'Sair da pasta';

  @override
  String get searchHint => 'Escreve para pesquisar nesta pasta e nas subpastas';

  @override
  String get dropHint => 'Ficheiros e pastas (com as subpastas)';

  @override
  String get kindFolder => 'Pasta';

  @override
  String get kindFile => 'Ficheiro';

  @override
  String get pasteHere => 'Colar aqui';

  @override
  String get favorite => 'Favorito';

  @override
  String get moreActions => 'Mais ações';

  @override
  String get newName => 'Novo nome';

  @override
  String get create => 'Criar';

  @override
  String favoriteRemoved(String name) {
    return '\"$name\" saiu dos favoritos';
  }

  @override
  String favoriteAdded(String name) {
    return '\"$name\" adicionado aos favoritos';
  }

  @override
  String itemsMoved(int count) {
    return '$count item(s) movido(s)';
  }

  @override
  String itemsCopied(int count) {
    return '$count item(s) copiado(s)';
  }

  @override
  String leaveFolderText(String name, String owner) {
    return 'Deixas de ver \"$name\". $owner pode voltar a partilhá-la.';
  }

  @override
  String cantReadPicked(String error) {
    return 'Não foi possível ler os ficheiros escolhidos: $error';
  }

  @override
  String cantReadFolder(String error) {
    return 'Não foi possível ler a pasta: $error';
  }

  @override
  String cantReadDropped(String error) {
    return 'Não foi possível ler o que foi largado: $error';
  }

  @override
  String cantUpload(String error) {
    return 'Não foi possível enviar: $error';
  }

  @override
  String filesUploaded(int count) {
    return '$count ficheiro(s) enviado(s)';
  }

  @override
  String emptyFoldersCreated(int count) {
    return '$count pasta(s) vazia(s) criada(s)';
  }

  @override
  String andMore(int count) {
    return ' e mais $count';
  }

  @override
  String uploadErrors(int count, String path, String error, String more) {
    return '$count com erro: \"$path\" ($error)$more';
  }

  @override
  String downloadNamed(String name) {
    return 'Descarregar \"$name\"';
  }

  @override
  String deleteNamed(String name) {
    return 'Apagar \"$name\"';
  }

  @override
  String savedNamed(String name) {
    return '\"$name\" guardado';
  }

  @override
  String folderGoesToTrash(String name) {
    return 'A pasta \"$name\" vai para o Lixo.';
  }

  @override
  String itemGoesToTrash(String name) {
    return '\"$name\" vai para o Lixo.';
  }

  @override
  String itemsGoToTrash(int count) {
    return '$count itens vão para o Lixo.';
  }

  @override
  String folderWillBeDeleted(String name) {
    return 'A pasta \"$name\" vai ser apagada de vez.';
  }

  @override
  String itemWillBeDeleted(String name) {
    return '\"$name\" vai ser apagado de vez.';
  }

  @override
  String itemsWillBeDeleted(int count) {
    return '$count itens vão ser apagados de vez.';
  }

  @override
  String folderHasItems(String name, int count) {
    return 'A pasta \"$name\" tem $count item(s) dentro. Tudo o que tem dentro também vai para o Lixo.';
  }

  @override
  String foldersHaveItems(int count, String names) {
    return '$count pastas têm conteúdo ($names). Tudo o que têm dentro também vai para o Lixo.';
  }

  @override
  String itemWentToTrash(String name) {
    return '\"$name\" foi para o Lixo';
  }

  @override
  String itemsWentToTrash(int count) {
    return '$count itens foram para o Lixo';
  }

  @override
  String timeLeft(String time) {
    return 'faltam $time';
  }

  @override
  String logout(String user) {
    return 'Sair ($user)';
  }

  @override
  String searchIn(String folder) {
    return 'Pesquisar em \"$folder\"';
  }

  @override
  String sharedBy(String owner, String access) {
    return 'De $owner · $access';
  }

  @override
  String get accessCanEdit => 'pode editar';

  @override
  String get accessViewOnly => 'só ver';

  @override
  String noResults(String query) {
    return 'Nenhum resultado para \"$query\"';
  }

  @override
  String dropToUpload(String target) {
    return 'Larga para enviar para \"$target\"';
  }

  @override
  String kindFileExt(String ext) {
    return 'Ficheiro $ext';
  }

  @override
  String itemCount(int count) {
    return '$count item(s)';
  }

  @override
  String itemsToMove(int count) {
    return '$count item(s) para mover';
  }

  @override
  String itemsToCopy(int count) {
    return '$count item(s) para copiar';
  }

  @override
  String inFolder(String folder, String size) {
    return 'Em $folder · $size';
  }

  @override
  String get setupTitle => 'Configurar o Meu Cloud';

  @override
  String setupStep(int current, int total) {
    return 'Passo $current de $total';
  }

  @override
  String get setupWelcome => 'Bem-vindo!';

  @override
  String get setupCodeExplain =>
      'Este servidor ainda não está configurado. Para provar que és tu quem manda nele, escreve o código do servidor. Aparece na janela do servidor ou, se o instalaste, está no ficheiro setup-code.txt (só administradores): Windows C:\\ProgramData\\MeuCloud\\config · Linux: sudo cat /etc/meu-cloud/setup-code.txt · macOS: sudo cat \"/Library/Application Support/MeuCloud/setup-code.txt\"';

  @override
  String get setupCode => 'Código do servidor';

  @override
  String get setupContinue => 'Continuar';

  @override
  String get setupWhereTitle => 'Onde guardo os ficheiros?';

  @override
  String get setupWhereExplain =>
      'Escolhe o disco. Já deixei marcado o que me parece melhor: o maior disco que não é o do sistema.';

  @override
  String get setupOtherFolder => 'Outra pasta';

  @override
  String get setupOtherFolderHelp => 'Para quem quer escolher a pasta exata.';

  @override
  String get setupFolderPath => 'Pasta';

  @override
  String get setupFolderPathHint => 'ex.: D:\\MeuCloud ou /mnt/dados/MeuCloud';

  @override
  String get setupPathRequired => 'Escreve a pasta onde guardar os ficheiros';

  @override
  String get setupSystemDiskWarning =>
      'Este é o disco do sistema. Funciona, mas se ele avariar perdes o sistema e os ficheiros ao mesmo tempo. Se tiveres outro disco, é melhor usá-lo.';

  @override
  String get setupNetworkDiskWarning =>
      'Este disco está na rede. Funciona, mas a cloud fica parada sempre que a rede ou esse aparelho falharem.';

  @override
  String setupWillCreate(String path) {
    return 'Os ficheiros vão ficar em $path';
  }

  @override
  String get setupUseThis => 'Usar este disco';

  @override
  String get setupRecommended => 'Recomendado';

  @override
  String get setupSystemDisk => 'Sistema';

  @override
  String get setupNetworkDisk => 'Rede';

  @override
  String setupDiskFree(String free, String total) {
    return '$free livres de $total';
  }

  @override
  String get setupAdminTitle => 'A tua conta';

  @override
  String get setupAdminExplain =>
      'Vais ser o administrador: crias convites para a família e geres o armazenamento.';

  @override
  String get setupUsernameRule => 'Pelo menos 3 caracteres';

  @override
  String get setupEmailOptional => 'Email (opcional)';

  @override
  String get setupEmailHelp => 'Para recuperares a password se a esqueceres.';

  @override
  String get setupFinish => 'Criar conta e entrar';

  @override
  String get migrationTitle => 'Mudar de disco';

  @override
  String get migrationOpen => 'Mudar de disco';

  @override
  String migrationCurrent(String path) {
    return 'A cloud está em $path';
  }

  @override
  String get migrationExplain =>
      'Escolhe o disco novo. O servidor copia tudo, confirma que nada falta e só depois passa a usá-lo. O disco antigo fica intacto: apagas a cópia antiga quando quiseres.';

  @override
  String get migrationStart => 'Mudar para este disco';

  @override
  String get migrationConfirmTitle => 'Mudar a cloud de disco?';

  @override
  String migrationConfirmText(String path) {
    return 'Vou copiar tudo para $path. Enquanto copia, a cloud fica só de leitura (dá para ver e descarregar, mas não para enviar ou mudar nada).';
  }

  @override
  String get migrationCopying => 'A copiar…';

  @override
  String get migrationVerifying => 'A confirmar que nada falta…';

  @override
  String migrationProgress(
    String copied,
    String total,
    int files,
    int totalFiles,
  ) {
    return '$copied de $total · $files de $totalFiles ficheiros';
  }

  @override
  String get migrationReadOnlyNote => 'Até acabar, a cloud está só de leitura.';

  @override
  String migrationFailed(String error) {
    return 'A mudança falhou e a cloud ficou no disco antigo: $error';
  }

  @override
  String migrationDone(String path, String old) {
    return 'Feito: a cloud está agora em $path. A cópia antiga ficou em $old; apaga-a quando quiseres.';
  }

  @override
  String migrationFixedByEnv(String path) {
    return 'A cloud está em $path, definida no STORAGE_DIR (ficheiro .env ou Docker). Para mudar de disco, muda-a lá ou tira o STORAGE_DIR para a gerires aqui.';
  }

  @override
  String diskFolderSubtitle(String access) {
    return 'Disco do servidor · $access';
  }

  @override
  String get deleteOnDiskForever =>
      'Esta pasta está num disco do servidor: apagar é definitivo, não vai para o Lixo.';

  @override
  String itemDeletedForever(String name) {
    return '\"$name\" foi apagado de vez';
  }

  @override
  String itemsDeletedForever(int count) {
    return '$count itens apagados de vez';
  }

  @override
  String get externalTitle => 'Pastas dos discos';

  @override
  String get externalAdd => 'Juntar pasta';

  @override
  String get externalAddConfirm => 'Juntar';

  @override
  String get externalExplain =>
      'Pastas que já existem nos discos do servidor (por exemplo, fotos antigas). Ficam onde estão: a cloud não as copia nem apaga. Escolhe quem as vê; aparecem no separador \"Comigo\".';

  @override
  String get externalEmpty => 'Ainda não juntaste nenhuma pasta.';

  @override
  String get externalUnavailable => 'O disco desta pasta não está ligado.';

  @override
  String get externalNobody => 'Ainda ninguém tem acesso';

  @override
  String externalPeople(int count) {
    return '$count pessoa(s) com acesso';
  }

  @override
  String get externalPickDisk => 'Escolhe o disco';

  @override
  String get externalUseThisFolder => 'Usar esta pasta';

  @override
  String get externalNoSubfolders => 'Não há subpastas aqui.';

  @override
  String get externalName => 'Nome na cloud';

  @override
  String get externalEveryone => 'Todas as pessoas';

  @override
  String get externalEveryoneNone => 'Só quem eu escolher';

  @override
  String get externalEveryoneView => 'Todos podem ver';

  @override
  String get externalEveryoneEdit => 'Todos podem editar';

  @override
  String get externalFilesStay =>
      'Os ficheiros não saem do sítio nem são copiados.';

  @override
  String get externalPerPerson => 'Pessoa a pessoa';

  @override
  String get externalNoAccess => 'Sem acesso';

  @override
  String get externalRemove => 'Tirar da cloud';

  @override
  String get externalRemoveTitle => 'Tirar a pasta da cloud?';

  @override
  String externalRemoveText(String path) {
    return 'Deixa de aparecer na cloud. Os ficheiros em $path ficam como estão.';
  }

  @override
  String get externalEditNote =>
      'Quem pode editar envia, cria pastas e muda nomes nesta pasta do disco. Apagar lá é definitivo (não vai para o Lixo).';

  @override
  String get analysisTitle => 'Análise de espaço';

  @override
  String get analysisOpen => 'Análise de espaço';

  @override
  String get analysisAgain => 'Analisar outra vez';

  @override
  String get analysisSummary => 'Resumo';

  @override
  String get analysisLargest => 'Maiores';

  @override
  String get analysisOldest => 'Mais antigos';

  @override
  String get analysisDuplicates => 'Duplicados';

  @override
  String get analysisScanning => 'A ver os ficheiros…';

  @override
  String get analysisHashing => 'A procurar ficheiros iguais…';

  @override
  String analysisScanned(int count) {
    return '$count ficheiros vistos';
  }

  @override
  String analysisFailed(String error) {
    return 'A análise falhou: $error';
  }

  @override
  String analysisTotal(String size, int count) {
    return '$size em $count ficheiros';
  }

  @override
  String analysisDuplicateSaving(String size) {
    return 'Podes libertar $size apagando cópias repetidas.';
  }

  @override
  String get analysisByKind => 'Por tipo';

  @override
  String get analysisFolders => 'O que ocupa mais';

  @override
  String analysisFoldersIn(String folder) {
    return 'O que ocupa mais em $folder';
  }

  @override
  String get analysisNoSubfolders => 'Não há subpastas aqui.';

  @override
  String get analysisNoFiles => 'Não há ficheiros.';

  @override
  String get analysisNoDuplicates => 'Não há ficheiros repetidos. 🎉';

  @override
  String analysisDuplicatesExplain(int groups, String size) {
    return '$groups ficheiros têm cópias iguais (pelo conteúdo, não pelo nome). Apagar as cópias liberta $size.';
  }

  @override
  String analysisKeepOldestAll(int count) {
    return 'Manter só o mais antigo de cada ($count cópias a apagar)';
  }

  @override
  String get analysisKeepOldest => 'Manter o mais antigo';

  @override
  String analysisGroupTitle(int count, String size) {
    return '$count cópias de $size';
  }

  @override
  String analysisGroupSaving(String size) {
    return 'Libertas $size';
  }

  @override
  String analysisOriginal(String date) {
    return 'mais antigo · $date';
  }

  @override
  String analysisDeleteTitle(int count) {
    return 'Apagar $count ficheiro(s)?';
  }

  @override
  String get kindImages => 'Fotos e imagens';

  @override
  String get kindVideos => 'Vídeos';

  @override
  String get kindAudio => 'Música e áudio';

  @override
  String get kindDocuments => 'Documentos';

  @override
  String get kindArchives => 'Arquivos (ZIP, ISO...)';

  @override
  String get kindOther => 'Outros';

  @override
  String get versionsMenu => 'Versões';

  @override
  String versionsTitle(String name) {
    return 'Versões de \"$name\"';
  }

  @override
  String get versionsExplain =>
      'Quando substituis um ficheiro, a versão anterior fica guardada aqui (as últimas 10, durante 30 dias).';

  @override
  String get versionsEmpty => 'Ainda não há versões anteriores.';

  @override
  String versionsReplacedOn(String date) {
    return 'Substituído a $date';
  }

  @override
  String versionsFileDate(String date) {
    return 'ficheiro de $date';
  }

  @override
  String get versionsRestore => 'Restaurar';

  @override
  String get versionsRestoreTitle => 'Restaurar esta versão?';

  @override
  String versionsRestoreText(String name) {
    return '\"$name\" volta a esta versão. O que está agora também fica guardado como versão.';
  }

  @override
  String get versionsRestored => 'Versão restaurada';

  @override
  String get replaceTitle => 'Já existem ficheiros com estes nomes';

  @override
  String replaceText(int count, String names) {
    return '$count ficheiro(s) já existe(m) aqui: $names';
  }

  @override
  String get replaceReplace => 'Substituir (guarda a versão anterior)';

  @override
  String get replaceKeepBoth => 'Manter os dois';

  @override
  String get requestMenu => 'Pedir ficheiros';

  @override
  String requestCreateTitle(String folder) {
    return 'Pedir ficheiros para \"$folder\"';
  }

  @override
  String get requestExplain =>
      'Cria um link para outras pessoas (mesmo sem conta) te enviarem ficheiros para esta pasta. Não veem o que já lá está.';

  @override
  String get requestTitleLabel => 'Título (ex.: Fotos do casamento)';

  @override
  String get requestTitleRequired => 'Escreve um título';

  @override
  String get requestCreate => 'Criar link';

  @override
  String get requestCreatedNote =>
      'Envia este link a quem te vai mandar os ficheiros. Desativas o link em \"Os meus pedidos\".';

  @override
  String get myRequestsTitle => 'Os meus pedidos';

  @override
  String get myRequestsEmpty =>
      'Ainda não pediste ficheiros. No menu de uma pasta, usa \"Pedir ficheiros\".';

  @override
  String get requestRevoke => 'Desativar';

  @override
  String get requestRevokeTitle => 'Desativar o pedido?';

  @override
  String requestRevokeText(String title) {
    return 'O link de \"$title\" deixa de funcionar. Os ficheiros já recebidos ficam.';
  }

  @override
  String get requestRevoked => 'Pedido desativado';

  @override
  String get requestNeedsPassword => 'Este pedido está protegido por password.';

  @override
  String requestFrom(String owner) {
    return 'Pedido por $owner';
  }

  @override
  String get requestPublicExplain =>
      'Escolhe os ficheiros a enviar. Não vês o que outras pessoas já enviaram.';

  @override
  String get requestYourName => 'O teu nome (opcional)';

  @override
  String get requestChooseFiles => 'Escolher ficheiros e enviar';

  @override
  String requestReceived(int count) {
    return '$count ficheiro(s) recebido(s). Obrigado!';
  }

  @override
  String get photosTitle => 'Fotos';

  @override
  String get photosTimeline => 'Cronologia';

  @override
  String get photosMap => 'Mapa';

  @override
  String photosMapGroup(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count fotos neste local',
      one: '1 foto neste local',
    );
    return '$_temp0';
  }

  @override
  String photosScanning(int count) {
    return 'A procurar fotos novas… ($count vistas)';
  }

  @override
  String get photosScanningEmpty => 'A procurar fotos…';

  @override
  String get photosEmpty => 'Ainda não há fotos nem vídeos neste espaço.';

  @override
  String get photosNoPlaces =>
      'Nenhuma foto tem local. Só as fotos tiradas com a localização ligada na câmara aparecem no mapa.';

  @override
  String photosMonth(String month, int year) {
    return '$month de $year';
  }

  @override
  String get monthJan => 'Janeiro';

  @override
  String get monthFeb => 'Fevereiro';

  @override
  String get monthMar => 'Março';

  @override
  String get monthApr => 'Abril';

  @override
  String get monthMay => 'Maio';

  @override
  String get monthJun => 'Junho';

  @override
  String get monthJul => 'Julho';

  @override
  String get monthAug => 'Agosto';

  @override
  String get monthSep => 'Setembro';

  @override
  String get monthOct => 'Outubro';

  @override
  String get monthNov => 'Novembro';

  @override
  String get monthDec => 'Dezembro';

  @override
  String get contentResultsTitle => 'Dentro dos ficheiros';

  @override
  String get vaultTitle => 'Cofre';

  @override
  String get vaultCreateExplain =>
      'O cofre guarda ficheiros encriptados aqui na app, com uma password só para ele. O servidor recebe-os já baralhados: nem quem gere o servidor os consegue ler.';

  @override
  String get vaultNoRecovery =>
      'Ao criar o cofre vais receber uma chave de recuperação. Guarda-a bem: sem a password e sem essa chave, ninguém consegue abrir os ficheiros, nem o servidor.';

  @override
  String get vaultLockedExplain =>
      'O cofre está fechado. Escreve a password do cofre para o abrir.';

  @override
  String get vaultPassword => 'Password do cofre';

  @override
  String get vaultCreate => 'Criar o cofre';

  @override
  String get vaultUnlock => 'Abrir';

  @override
  String get vaultForgot => 'Esqueci a password do cofre';

  @override
  String get vaultWrongPassword => 'Password do cofre errada';

  @override
  String get vaultBrokenFile =>
      'Este ficheiro do cofre está estragado ou foi alterado';

  @override
  String get vaultLock => 'Fechar o cofre';

  @override
  String get vaultAdd => 'Juntar ficheiros';

  @override
  String get vaultOpenExplain => 'Fecha-se sozinho quando sais deste ecrã.';

  @override
  String get vaultEmpty => 'O cofre está vazio.';

  @override
  String vaultFileTooBig(String name) {
    return '\"$name\" tem mais de 4 GB (o máximo no cofre)';
  }

  @override
  String vaultDeleteTitle(String name) {
    return 'Apagar \"$name\" do cofre?';
  }

  @override
  String get vaultDeleteText => 'É apagado de vez (o cofre não usa o Lixo).';

  @override
  String get vaultDestroyTitle => 'Apagar o cofre todo?';

  @override
  String get vaultDestroyText =>
      'Sem a password não há forma de recuperar os ficheiros. Isto apaga o cofre e tudo o que tem, e podes criar um novo.';

  @override
  String get vaultDestroy => 'Apagar o cofre';

  @override
  String get networkTitle => 'Rede';

  @override
  String get networkTraffic => 'Tráfego do servidor (tempo real)';

  @override
  String get networkUnavailable =>
      'Não é possível medir o tráfego neste servidor.';

  @override
  String get networkWarmingUp => 'A começar a medir…';

  @override
  String networkReceiving(String speed) {
    return 'A receber $speed';
  }

  @override
  String networkSending(String speed) {
    return 'A enviar $speed';
  }

  @override
  String get networkAppTest => 'Velocidade entre esta app e o servidor';

  @override
  String get networkAppTestExplain =>
      'Descarrega e envia 10 MB de teste. É a velocidade que conta para os teus envios e downloads (pela Tailscale ou pela rede de casa).';

  @override
  String get networkInternetTest => 'Internet do servidor';

  @override
  String get networkInternetTestExplain =>
      'O servidor mede a ligação dele à internet nos servidores de teste da Cloudflare (envia só dados de teste).';

  @override
  String get networkRunTest => 'Testar';

  @override
  String get networkTesting => 'A testar…';

  @override
  String networkDownload(String mbps) {
    return 'Descarga $mbps Mbps';
  }

  @override
  String networkUpload(String mbps) {
    return 'Envio $mbps Mbps';
  }

  @override
  String networkLatency(int ms) {
    return 'Latência $ms ms';
  }

  @override
  String get healthTitle => 'Saúde dos discos';

  @override
  String get healthCheckNow => 'Verificar agora';

  @override
  String get healthAllGood => 'Está tudo bem';

  @override
  String healthProblems(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count problemas',
      one: '1 problema',
    );
    return '$_temp0';
  }

  @override
  String healthCheckedAt(String when) {
    return 'Verificado em $when';
  }

  @override
  String get healthDisks => 'Discos';

  @override
  String get healthNoSmart =>
      'Este servidor não consegue ler a saúde dos discos. No Linux ou no macOS instala o smartmontools (smartctl) e reinicia o servidor.';

  @override
  String get healthNoDisks => 'Não foi encontrado nenhum disco.';

  @override
  String get healthPools => 'Pools ZFS';

  @override
  String healthPoolLine(String state, int percent) {
    return '$state · $percent% cheio';
  }

  @override
  String get healthSpace => 'Espaço';

  @override
  String get healthStorageMissing =>
      'O disco do armazenamento não está disponível.';

  @override
  String get healthHistory => 'Problemas resolvidos';

  @override
  String get healthEmailNote =>
      'O servidor verifica sozinho de tempos a tempos. Quando aparece um problema novo, manda email aos admins que tenham email na conta.';

  @override
  String healthResolvedAt(String when) {
    return 'Resolvido em $when';
  }

  @override
  String healthSince(String when) {
    return 'Desde $when';
  }

  @override
  String healthHours(int hours) {
    return '$hours h ligado';
  }

  @override
  String healthWear(int percent) {
    return '$percent% gasto';
  }

  @override
  String healthBadSectors(int count) {
    return '$count setores estragados';
  }

  @override
  String healthFreeOf(String free, String total) {
    return '$free livres de $total';
  }

  @override
  String get serverBackupTitle => 'Backup para fora';

  @override
  String get serverBackupAdd => 'Adicionar destino';

  @override
  String get serverBackupEmpty =>
      'Ainda não há destinos. Um backup fora de casa protege de incêndio, roubo ou avaria de todos os discos.';

  @override
  String get serverBackupExplain =>
      'Entra tudo: os ficheiros de toda a gente, a base de dados, as versões, o cofre e as pastas dos discos. Vai encriptado com a password do backup antes de sair do servidor, e só se envia o que mudou.';

  @override
  String get serverBackupVerifying => 'A verificar o backup…';

  @override
  String get serverBackupVerifyOk => 'O backup está bom';

  @override
  String get serverBackupVerifyBad => 'O backup tem problemas';

  @override
  String serverBackupVerifyDetails(
    int chunks,
    int missing,
    int checked,
    int damaged,
  ) {
    return '$chunks blocos no último backup, $missing em falta. $checked descarregados e desencriptados ao acaso, $damaged estragados.';
  }

  @override
  String get serverBackupSchedule => 'Horário';

  @override
  String get serverBackupManualOnly => 'Só à mão';

  @override
  String serverBackupDailyAt(String time) {
    return 'Todos os dias às $time';
  }

  @override
  String serverBackupRemoveTitle(String name) {
    return 'Remover \"$name\"?';
  }

  @override
  String get serverBackupRemoveBody =>
      'O servidor deixa de fazer backups para aqui. Os backups que já lá estão não são apagados: podes voltar a juntar o destino com a mesma password.';

  @override
  String get serverBackupRemove => 'Remover';

  @override
  String get serverBackupPhaseConnecting => 'A ligar ao destino…';

  @override
  String get serverBackupPhaseScanning => 'A ver o que mudou…';

  @override
  String get serverBackupPhaseUploading => 'A enviar os ficheiros…';

  @override
  String get serverBackupPhaseDatabase => 'A copiar a base de dados…';

  @override
  String get serverBackupPhaseFinishing => 'A terminar…';

  @override
  String get serverBackupPhaseRestoring => 'A restaurar…';

  @override
  String serverBackupRunningTo(String name) {
    return 'Backup para $name';
  }

  @override
  String serverBackupRestoringTo(String name) {
    return 'A restaurar de $name';
  }

  @override
  String serverBackupProgress(
    int done,
    int total,
    String bytesDone,
    String bytesTotal,
  ) {
    return '$done de $total ficheiros · $bytesDone de $bytesTotal';
  }

  @override
  String serverBackupUploaded(String bytes) {
    return '$bytes enviados (o resto já lá estava)';
  }

  @override
  String get serverBackupFailed => 'O backup falhou';

  @override
  String get serverBackupRestoreFailed => 'O restauro falhou';

  @override
  String serverBackupRestoreDone(int restored, int unchanged, int renamed) {
    return 'Restauro terminado: $restored ficheiros repostos, $unchanged já estavam iguais, $renamed guardados ao lado com \"(restaurado)\"';
  }

  @override
  String get serverBackupDone => 'Backup terminado';

  @override
  String get serverBackupVerify => 'Verificar';

  @override
  String get serverBackupKit => 'Kit de recuperação';

  @override
  String get serverBackupKitTitle => 'Kit de recuperação';

  @override
  String get serverBackupKitExplain =>
      'Um ficheiro com o destino e as chaves de acesso, e as instruções para restaurar tudo numa máquina nova se este servidor se perder. Guarda-o fora do servidor (gestor de passwords, pen USB noutra casa).\n\nNão leva a password do backup: guarda-a noutro sítio. Sem ela não se recupera nada.';

  @override
  String get serverBackupKitAccountPassword => 'Password da tua conta';

  @override
  String get serverBackupKitDownload => 'Descarregar';

  @override
  String get serverBackupNever => 'Ainda não há nenhum backup';

  @override
  String serverBackupLast(String when, int files, String size) {
    return 'Último: $when · $files ficheiros · $size';
  }

  @override
  String serverBackupCount(int count, int keep) {
    return '$count backups guardados (máx. $keep)';
  }

  @override
  String serverBackupLastError(String error) {
    return 'Último erro: $error';
  }

  @override
  String get serverBackupRunNow => 'Fazer backup agora';

  @override
  String get serverBackupSeeBackups => 'Ver e restaurar';

  @override
  String get serverBackupRequired => 'Obrigatório';

  @override
  String get serverBackupConfirmSaved =>
      'Confirma que guardaste a password num sítio seguro.';

  @override
  String serverBackupFoundExisting(int count) {
    return 'Já havia um backup neste destino: $count backups encontrados.';
  }

  @override
  String get serverBackupKindS3 => 'Nuvem';

  @override
  String get serverBackupKindFolder => 'Pasta/disco';

  @override
  String get serverBackupKindSftp => 'SFTP';

  @override
  String get serverBackupS3Help =>
      'Qualquer serviço compatível com S3: Backblaze B2, Cloudflare R2, Wasabi, AWS ou MinIO. Cria um bucket e uma chave só com acesso a ele. Endpoint vazio = AWS.';

  @override
  String get serverBackupFolderHelp =>
      'Uma pasta no servidor: um disco USB ou uma pasta de rede montada (ex.: o NAS de um familiar). Não pode ser dentro do armazenamento do meu-cloud.';

  @override
  String get serverBackupSftpHelp =>
      'Qualquer máquina com SSH (um Raspberry Pi em casa de alguém, um VPS). A chave do servidor fica fixada na primeira ligação.';

  @override
  String get serverBackupName => 'Nome';

  @override
  String get serverBackupNameHint => 'Ex.: Backblaze, Disco USB, Casa dos pais';

  @override
  String get serverBackupEndpoint => 'Endpoint';

  @override
  String get serverBackupRegion => 'Região';

  @override
  String get serverBackupBucket => 'Bucket';

  @override
  String get serverBackupPrefix => 'Pasta dentro do bucket';

  @override
  String get serverBackupAccessKey => 'Access key ID';

  @override
  String get serverBackupSecretKey => 'Secret access key';

  @override
  String get serverBackupFolderPath => 'Pasta no servidor';

  @override
  String get serverBackupHost => 'Servidor';

  @override
  String get serverBackupPort => 'Porta';

  @override
  String get serverBackupUser => 'Utilizador';

  @override
  String get serverBackupSftpPassword => 'Password SSH';

  @override
  String get serverBackupPrivateKey => 'Ou chave privada SSH';

  @override
  String get serverBackupRemotePath => 'Pasta no servidor SFTP';

  @override
  String get serverBackupPasswordTitle => 'Password do backup';

  @override
  String get serverBackupPasswordHelp =>
      'Tudo é encriptado com esta password antes de sair do servidor: quem tiver o destino não consegue ler nada. Se o servidor se perder, é preciso esta password para restaurar. Sem ela, o backup não serve para nada: guarda-a num gestor de passwords ou em papel, fora de casa.';

  @override
  String get serverBackupPassword => 'Password (mín. 10 caracteres)';

  @override
  String get serverBackupPasswordRepeat => 'Repetir a password';

  @override
  String get serverBackupPasswordShort => 'Pelo menos 10 caracteres';

  @override
  String get serverBackupPasswordMismatch => 'As passwords não coincidem';

  @override
  String get serverBackupSavedPassword =>
      'Guardei a password num sítio seguro, fora deste servidor';

  @override
  String get serverBackupConnecting => 'A ligar…';

  @override
  String get serverBackupConnect => 'Ligar e guardar';

  @override
  String serverBackupSnapshotLine(int files, String size) {
    return '$files ficheiros · $size';
  }

  @override
  String get serverBackupRootCloud => 'meu-cloud';

  @override
  String get serverBackupRootExternal => 'Pastas dos discos';

  @override
  String get serverBackupRootDatabase => 'Base de dados';

  @override
  String get serverBackupRootUsers => 'Contas (por número)';

  @override
  String get serverBackupRootShared => 'Partilhado';

  @override
  String get serverBackupRootSystem => 'Sistema (versões, cofre, …)';

  @override
  String serverBackupRestoreTitle(String name) {
    return 'Restaurar \"$name\"?';
  }

  @override
  String get serverBackupRestoreBody =>
      'Os ficheiros voltam para onde estavam. Nada é apagado nem substituído: o que lá estiver igual fica, e o que estiver diferente fica como está, com a versão do backup ao lado com \"(restaurado)\" no nome.';

  @override
  String get serverBackupRestore => 'Restaurar';

  @override
  String get serverBackupRestoreStarted => 'Restauro a decorrer…';

  @override
  String get serverBackupBrowseHelp =>
      'A base de dados só se restaura pela linha de comandos (servidor perdido): ver docs/backup.md.';

  @override
  String get accessTitle => 'Acesso de fora de casa';

  @override
  String get accessRefresh => 'Atualizar';

  @override
  String get accessDomainNeedsBoth => 'Escreve o domínio e o email.';

  @override
  String get accessRemoveDomainTitle => 'Remover o domínio público?';

  @override
  String get accessRemoveDomainBody =>
      'O servidor deixa de responder por esse domínio e os links públicos voltam a usar o endereço da Tailscale (se estiver ligada).';

  @override
  String get accessRemoveDomain => 'Remover domínio';

  @override
  String get accessHttpsPort => 'Porta HTTPS';

  @override
  String get accessHttpsPortHelp =>
      'Normalmente 443. Usa outra só se a 443 estiver ocupada.';

  @override
  String accessHttpsOn(int port) {
    return 'HTTPS ligado (porta $port)';
  }

  @override
  String get accessHttpsOff =>
      'HTTPS desligado: liga a Tailscale ou um domínio abaixo';

  @override
  String accessHttpsError(String error) {
    return 'Não foi possível abrir a porta: $error';
  }

  @override
  String get accessChangePort => 'Mudar porta';

  @override
  String get accessPublicUrl => 'Endereço dos links públicos';

  @override
  String get accessCopy => 'Copiar';

  @override
  String get accessRequesting => 'A pedir o certificado…';

  @override
  String accessCertError(String error) {
    return 'Não foi possível obter o certificado: $error';
  }

  @override
  String accessCertValid(String date) {
    return 'Certificado válido até $date (renova-se sozinho)';
  }

  @override
  String get accessTailscale => 'Tailscale';

  @override
  String get accessTailscaleExplain =>
      'Para ti e para a família: só quem está na tua rede Tailscale chega ao servidor. Nada fica aberto na internet.';

  @override
  String get accessTailscaleMissing =>
      'A Tailscale não está instalada neste servidor (tailscale.com/download).';

  @override
  String get accessTailscaleOff =>
      'A Tailscale está instalada mas desligada: abre-a e entra na tua conta.';

  @override
  String get accessTailscaleNoHttps =>
      'Ligada, mas os certificados HTTPS estão desligados na tua rede Tailscale.';

  @override
  String accessTailscaleReady(String host) {
    return 'Pronta: https://$host';
  }

  @override
  String get accessTailscaleHowTo =>
      'Para ligar: entra em login.tailscale.com → DNS → ativa \"MagicDNS\" e \"HTTPS Certificates\". Depois liga o interruptor acima.';

  @override
  String get accessDomain => 'Domínio público';

  @override
  String get accessDomainExplain =>
      'Para quem não tem Tailscale (ex.: abrir um link partilhado ou enviar-te ficheiros). Certificado Let\'s Encrypt grátis, pedido e renovado pelo servidor.';

  @override
  String get accessDomainSteps =>
      'Antes: 1) no teu fornecedor de domínio, cria um registo A do domínio para o IP público de casa; 2) no router, reencaminha as portas 80 e 443 (TCP) para este servidor.';

  @override
  String get accessDomainName => 'Domínio';

  @override
  String get accessDomainEmail => 'Email';

  @override
  String get accessDomainEmailHelp =>
      'A Let\'s Encrypt avisa por aqui se algo correr mal com o certificado.';

  @override
  String get accessPublicOnly => 'Só links públicos e pedidos de ficheiros';

  @override
  String get accessPublicOnlyHelp =>
      'Pelo domínio não se entra na conta: só se abrem links partilhados e se enviam ficheiros pedidos. Para entrar, usa a Tailscale. É o mais seguro.';

  @override
  String get accessGetCertificate => 'Guardar e obter certificado';

  @override
  String get accessDomainNoDns => 'O domínio ainda não aponta para nenhum IP.';

  @override
  String accessDomainPointsTo(String ips) {
    return 'Aponta para $ips';
  }

  @override
  String accessPort80Error(String error) {
    return 'A porta 80 não abriu (precisa dela para o certificado): $error';
  }

  @override
  String get accessTryAgain => 'Tentar outra vez';

  @override
  String get disksTitle => 'Discos e redundância';

  @override
  String get disksRefresh => 'Atualizar';

  @override
  String get disksLayoutSingle => 'Um disco (sem redundância)';

  @override
  String get disksLayoutMirror => 'Espelho';

  @override
  String get disksLayoutParity => 'Paridade';

  @override
  String get disksLayoutParity2 => 'Paridade dupla';

  @override
  String get disksBlockedSystem => 'Disco do sistema: nunca se apaga.';

  @override
  String get disksBlockedMounted => 'Em uso (montado): não se pode apagar.';

  @override
  String get disksBlockedPool => 'Já faz parte de um conjunto de discos.';

  @override
  String get disksBlockedOther => 'Não se pode usar.';

  @override
  String get disksCreating => 'A criar o conjunto de discos…';

  @override
  String get disksNotPrivileged =>
      'Para criar conjuntos, o servidor tem de correr como administrador (root no Linux e no macOS). O instalador do meu-cloud trata disso; à mão, arranca o servidor como administrador.';

  @override
  String get disksMissingZfs =>
      'No Linux os conjuntos usam ZFS, que não está instalado. Ubuntu/Debian: sudo apt install zfsutils-linux';

  @override
  String get disksPools => 'Conjuntos existentes';

  @override
  String get disksPhysical => 'Discos físicos';

  @override
  String get disksChooseHelp =>
      'Escolhe os discos para um conjunto novo. O disco do sistema e os discos em uso estão bloqueados. Os discos com dados só se usam se confirmares, um a um, que podem ser apagados.';

  @override
  String disksSerial(String serial) {
    return 'n.º série $serial';
  }

  @override
  String disksHasData(String parts) {
    return 'Tem dados: $parts';
  }

  @override
  String disksWipeConfirm(String disk) {
    return 'Sei que $disk tem dados e quero apagá-los';
  }

  @override
  String disksNewSet(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count discos',
      one: '1 disco',
    );
    return 'Conjunto novo com $_temp0';
  }

  @override
  String disksEstimate(String size, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'a avaria de $count discos',
      one: 'a avaria de 1 disco',
      zero: 'nenhuma avaria',
    );
    return 'Espaço útil: cerca de $size · aguenta $_temp0';
  }

  @override
  String get disksNoRedundancy =>
      'Sem redundância: se o disco avariar, perdes os ficheiros (o backup para fora é o que te salva).';

  @override
  String get disksMixedSizes =>
      'Discos de tamanhos diferentes: cada um conta como o mais pequeno.';

  @override
  String get disksName => 'Nome do conjunto';

  @override
  String get disksNameHelp => '3 a 24 letras minúsculas e números';

  @override
  String get disksMarkWipe => 'Há discos com dados por confirmar (acima).';

  @override
  String get disksReview => 'Rever o plano';

  @override
  String disksJobRunning(String name) {
    return 'A criar \"$name\"…';
  }

  @override
  String disksJobDone(String name, String mount) {
    return '\"$name\" criado em $mount';
  }

  @override
  String disksJobFailed(String name) {
    return 'Não foi possível criar \"$name\"';
  }

  @override
  String get disksUseForCloud => 'Usar para o meu-cloud';

  @override
  String get disksDismiss => 'Fechar';

  @override
  String get disksUseHelp =>
      'Passa o meu-cloud para o conjunto novo com a mudança de disco: copia tudo e o armazenamento atual fica intacto.';

  @override
  String get disksPlanTitle => 'Plano';

  @override
  String disksPlanWarning(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Estes $count discos vão ser APAGADOS.',
      one: 'Este disco vai ser APAGADO.',
    );
    return '$_temp0 Tudo o que lá estiver perde-se.';
  }

  @override
  String get disksWillLoseData => 'os dados que tem perdem-se';

  @override
  String disksPlanSummary(String size, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'a avaria de $count discos',
      one: 'a avaria de 1 disco',
      zero: 'nenhuma avaria',
    );
    return 'Espaço útil: $size · aguenta $_temp0';
  }

  @override
  String disksPlanMount(String mount) {
    return 'Fica em $mount';
  }

  @override
  String get disksPlanCommands => 'Comandos que vão correr';

  @override
  String get disksPlanContinue => 'Continuar (vai apagar)';

  @override
  String get disksConfirmTitle => 'Apagar os discos?';

  @override
  String disksConfirmBody(String name) {
    return 'Não há volta atrás. Escreve o nome do conjunto ($name) e a tua password.';
  }

  @override
  String get disksConfirmName => 'Nome do conjunto';

  @override
  String get disksConfirmPassword => 'A tua password';

  @override
  String get disksConfirmErase => 'Apagar e criar';

  @override
  String get gameDiskTitle => 'Disco de jogos';

  @override
  String get gameDiskNew => 'Novo disco de jogos';

  @override
  String get gameDiskExplain =>
      'Um disco no servidor que o teu PC vê como seu pela rede (iSCSI), para instalar jogos (Steam, Epic…). O jogo corre no PC; o servidor só guarda os ficheiros. Usa cabo de rede de 1 Gbps: por Wi-Fi fica lento.';

  @override
  String get gameDiskOnlyLinux =>
      'O disco de jogos precisa de um servidor Linux: o Windows 10/11 e o macOS não trazem servidor iSCSI (o PC dos jogos pode ser Windows normal).';

  @override
  String get gameDiskNeedsTargetcli =>
      'Falta instalar o servidor iSCSI no Linux: sudo apt install targetcli-fb';

  @override
  String get gameDiskEmpty => 'Ainda não há discos de jogos.';

  @override
  String get gameDiskConnected => 'PC ligado agora';

  @override
  String get gameDiskNotConnected => 'sem PC ligado';

  @override
  String gameDiskForPc(String pc) {
    return 'só para $pc';
  }

  @override
  String get gameDiskDelete => 'Apagar';

  @override
  String get gameDiskDeleteFailed => 'Não foi possível apagar';

  @override
  String get gameDiskCaution =>
      'Um PC de cada vez: o mesmo disco ligado a dois PCs estraga os dados. Para dois PCs, cria um disco para cada um. Os jogos não entram no backup para fora (voltam a descarregar-se).';

  @override
  String get gameDiskSize => 'Tamanho (GB)';

  @override
  String get gameDiskWhere => 'Onde fica';

  @override
  String gameDiskInPool(String pool) {
    return 'Conjunto ZFS \"$pool\" (recomendado)';
  }

  @override
  String get gameDiskInFolder => 'Num ficheiro numa pasta';

  @override
  String get gameDiskFolder => 'Pasta';

  @override
  String get gameDiskPcName => 'Nome iSCSI do PC';

  @override
  String get gameDiskPcNameHelp =>
      'No Windows: procura \"Iniciador iSCSI\" no Iniciar → separador \"Configuração\" → \"Nome do iniciador\". Só esse PC se pode ligar.';

  @override
  String get gameDiskCreating => 'A criar…';

  @override
  String get gameDiskCreate => 'Criar';

  @override
  String get gameDiskReadyTitle => 'Disco criado: liga-o no PC';

  @override
  String get gameDiskServerAddress => 'Endereço do servidor';

  @override
  String get gameDiskTarget => 'Destino';

  @override
  String get gameDiskChapName => 'Nome CHAP';

  @override
  String get gameDiskChapSecret => 'Segredo CHAP';

  @override
  String get gameDiskSecretOnce =>
      'Copia o segredo agora: é a única vez que aparece.';

  @override
  String get gameDiskWindowsSteps =>
      'No PC (Iniciador iSCSI): 1) Destinos → escreve o endereço do servidor (o da rede de casa) → Ligação rápida → Concluído. 2) Escolhe o destino → Ligar → marca \"Adicionar aos destinos favoritos\" → Avançadas → \"Ativar início de sessão CHAP\" → Nome e Segredo de cima → OK → OK. 3) Gestão de Discos: inicializa o disco novo (GPT), cria uma partição NTFS e dá-lhe uma letra. 4) No Steam: Definições → Armazenamento → Adicionar disco.';

  @override
  String gameDiskDeleteTitle(String name) {
    return 'Apagar \"$name\"?';
  }

  @override
  String get gameDiskDeleteBody =>
      'Apaga o disco e TODOS os jogos que lá estão. Desliga-o primeiro no PC. Escreve o nome e a tua password.';

  @override
  String get serverSettingsTitle => 'Definições do servidor';

  @override
  String get serverSettingsStorage => 'Armazenamento';

  @override
  String get serverSettingsProtection => 'Proteção dos ficheiros';

  @override
  String get serverSettingsNetwork => 'Rede e acesso';

  @override
  String get serverSettingsDisksHelp =>
      'Escolher os discos e juntá-los (um disco, espelho ou paridade)';

  @override
  String get serverSettingsMoveHelp =>
      'Passar o meu-cloud para outro disco ou conjunto (copia e mantém o antigo)';

  @override
  String get serverSettingsExternalHelp =>
      'Partilhar pastas de discos que já têm ficheiros';

  @override
  String get serverSettingsGamesHelp =>
      'Um disco que o teu PC vê como seu, para instalar jogos (servidor Linux)';

  @override
  String get serverSettingsHealthHelp =>
      'Estado dos discos, espaço livre e alertas por email';

  @override
  String get serverSettingsBackupHelp =>
      'Cópia encriptada para a nuvem, outro disco ou SFTP';

  @override
  String get serverSettingsAccessHelp =>
      'Entrar de fora de casa com HTTPS (Tailscale ou domínio)';

  @override
  String get serverSettingsNetworkHelp =>
      'Tráfego em tempo real e testes de velocidade';

  @override
  String get vaultRecoveryTitle => 'Chave de recuperação';

  @override
  String get vaultRecoveryExplain =>
      'Se te esqueceres da password do cofre, esta chave abre-o. Guarda-a fora deste computador (num gestor de passwords ou em papel). É a única vez que aparece: nem o servidor a conhece.';

  @override
  String get vaultRecoverySaved => 'Guardei a chave de recuperação';

  @override
  String get vaultRecoveryCopy => 'Copiar';

  @override
  String get vaultRecoveryNew => 'Nova chave de recuperação';

  @override
  String get vaultRecoveryNewConfirm =>
      'A chave de recuperação anterior deixa de servir. Continuar?';

  @override
  String get vaultRecoveryMissing =>
      'Este cofre ainda não tem chave de recuperação: se te esqueceres da password, perdes tudo.';

  @override
  String get vaultRecoveryCreate => 'Criar chave de recuperação';

  @override
  String get vaultUseRecovery =>
      'Esqueci-me da password: usar a chave de recuperação';

  @override
  String get vaultRecoverTitle => 'Recuperar o cofre';

  @override
  String get vaultRecoveryField => 'Chave de recuperação';

  @override
  String get vaultNewPassword => 'Password nova do cofre';

  @override
  String get vaultRecoverAction => 'Recuperar';

  @override
  String get vaultWrongRecovery =>
      'Essa chave de recuperação não abre este cofre.';

  @override
  String get vaultChangePassword => 'Mudar a password';

  @override
  String get vaultPasswordChanged => 'Password do cofre mudada.';

  @override
  String get vaultDestroyInstead => 'Não tenho a chave: apagar o cofre';

  @override
  String disksPoolTitle(String name) {
    return 'Conjunto \"$name\"';
  }

  @override
  String disksPoolState(String state) {
    return 'Estado: $state';
  }

  @override
  String get disksPoolMembers => 'Discos do conjunto';

  @override
  String disksResilver(String percent, String eta) {
    return 'A reconstruir: $percent% (faltam $eta)';
  }

  @override
  String disksResilverNoEta(String percent) {
    return 'A reconstruir: $percent%';
  }

  @override
  String get disksResilverHelp =>
      'Os ficheiros continuam acessíveis durante a reconstrução. Não desligues o servidor.';

  @override
  String get disksDegradedHelp =>
      'Um disco falhou: os ficheiros estão bem, mas o conjunto já não aguenta outra avaria. Liga um disco novo e carrega em \"Trocar\" no disco avariado.';

  @override
  String get disksReplace => 'Trocar';

  @override
  String disksReplaceTitle(String disk) {
    return 'Trocar $disk';
  }

  @override
  String get disksReplaceChoose =>
      'Escolhe o disco novo (do mesmo tamanho ou maior):';

  @override
  String get disksReplaceNoFree =>
      'Não há discos livres: liga um disco novo e atualiza.';

  @override
  String get disksReplaceStarted =>
      'Troca começada: a reconstrução aparece aqui.';

  @override
  String get disksPoolOpen => 'Ver discos e trocar';

  @override
  String get vaultPreview => 'Ver';

  @override
  String get vaultPreviewTooBig =>
      'Este ficheiro é grande demais para ver aqui: descarrega-o.';

  @override
  String get tryAgain => 'Tentar outra vez';

  @override
  String get invitesTitle => 'Convites';

  @override
  String get invitesIntro =>
      'Para criar a conta de alguém da família, cria um convite e envia-lhe o código. Na app, a pessoa toca em \"Tenho um convite\" no ecrã de entrada.';

  @override
  String get invitesEmpty => 'Ainda não há convites.';

  @override
  String get invitesNew => 'Novo convite';

  @override
  String get invitesCreate => 'Criar';

  @override
  String get invitesValidity => 'Válido durante:';

  @override
  String invitesDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count dias',
      one: '1 dia',
    );
    return '$_temp0';
  }

  @override
  String get invitesRole => 'A nova conta será:';

  @override
  String get invitesAdminWarning =>
      'Um administrador pode gerir o servidor, os discos e as outras contas.';

  @override
  String invitesActive(String date) {
    return 'Por usar · válido até $date';
  }

  @override
  String get invitesUsed => 'Usado';

  @override
  String get invitesExpired => 'Expirado';

  @override
  String invitesCreated(String date) {
    return 'criado a $date';
  }

  @override
  String get invitesRevoke => 'Revogar';

  @override
  String get invitesRevokeConfirm => 'Revogar este convite?';

  @override
  String get invitesRevokeText => 'O código deixa de servir para criar conta.';

  @override
  String get invitesCodeTitle => 'Convite criado';

  @override
  String get invitesCodeOnce =>
      'Copia ou partilha o código agora: por segurança, não volta a aparecer.';

  @override
  String get invitesCopied => 'Código copiado';

  @override
  String invitesShareText(String code) {
    return 'Convite para o meu-cloud. Na app, toca em \"Tenho um convite\" e usa o código: $code';
  }

  @override
  String get loginHaveInvite => 'Tenho um convite';

  @override
  String get registerTitle => 'Criar conta';

  @override
  String get registerIntro =>
      'Escreve o código do convite que recebeste e escolhe o teu nome de utilizador e password.';

  @override
  String get registerCode => 'Código do convite';

  @override
  String get registerEmail => 'Email';

  @override
  String get registerEmailHelp => 'Serve para recuperar a password.';

  @override
  String get registerEmailInvalid => 'Email inválido';

  @override
  String get registerSubmit => 'Criar conta';

  @override
  String get accountChangePassword => 'Mudar password';

  @override
  String get accountChangeEmail => 'Mudar email';

  @override
  String get accountCurrentPassword => 'Password atual';

  @override
  String get accountNewEmail => 'Novo email';

  @override
  String get accountPasswordChanged =>
      'Password mudada. As outras sessões foram terminadas.';

  @override
  String get accountEmailChanged => 'Email mudado.';

  @override
  String get registerRepeat => 'Repetir password';

  @override
  String get updatesTitle => 'Atualizações';

  @override
  String get serverSettingsUpdatesHelp =>
      'Versão instalada e versões novas do servidor';

  @override
  String get updatesCheckNow => 'Procurar atualizações';

  @override
  String updatesCurrent(String version) {
    return 'Versão instalada: $version';
  }

  @override
  String updatesAvailable(String version) {
    return 'Há uma versão nova: $version';
  }

  @override
  String get updatesUpToDate => 'O servidor está atualizado';

  @override
  String get updatesInstalling =>
      'A instalar a atualização… O servidor reinicia sozinho dentro de 1 ou 2 minutos.';

  @override
  String get updatesNeverChecked => 'Ainda não foi verificado';

  @override
  String updatesCheckedAt(String when) {
    return 'Verificado em $when';
  }

  @override
  String get updatesLastFailed =>
      'A última tentativa falhou. Tenta outra vez mais tarde.';

  @override
  String get updatesInstall => 'Atualizar agora';

  @override
  String updatesInstallConfirmTitle(String version) {
    return 'Atualizar para a versão $version?';
  }

  @override
  String get updatesInstallConfirmBody =>
      'O servidor vai parar durante 1 ou 2 minutos enquanto instala, e quem estiver a usar a cloud perde a ligação até ele voltar. Os ficheiros e as definições não mudam.';

  @override
  String get updatesManual =>
      'Este servidor não foi instalado por um instalador oficial: descarrega a versão nova na página de instaladores e instala-a à mão.';

  @override
  String get updatesNotes => 'Novidades';

  @override
  String get updatesAuto => 'Instalar sozinho de madrugada';

  @override
  String get updatesAutoHelp =>
      'Entre as 04:00 e as 05:00 (hora do servidor). Se estiver desligado, o servidor só avisa.';

  @override
  String get updatesSignedNote =>
      'Só são instaladas versões assinadas pela chave oficial do Meu Cloud; uma versão sem assinatura válida é recusada.';

  @override
  String get legalLicense => 'Licença';

  @override
  String get legalTerms => 'Termos e privacidade';

  @override
  String get legalOpenSource => 'Licenças de código aberto';

  @override
  String get legalLoadError => 'Não foi possível carregar o texto.';

  @override
  String get legalAcceptPrefix => 'Li e aceito ';

  @override
  String get legalAnd => ' e ';

  @override
  String get legalMustAccept => 'Para continuar tens de aceitar.';

  @override
  String get legalGateExplain =>
      'Os Termos de utilização e privacidade deste servidor são novos ou mudaram. Lê-os e aceita para continuar.';

  @override
  String get legalRead => 'Ler os Termos';

  @override
  String get legalAccept => 'Aceito';

  @override
  String get legalDecline => 'Não aceito (sair)';

  @override
  String get accountLogoutOthers => 'Terminar sessão nos outros aparelhos';

  @override
  String get accountLogoutOthersExplain =>
      'Para um telemóvel perdido ou um computador emprestado';

  @override
  String get accountLogoutOthersConfirm =>
      'Todos os outros aparelhos com esta conta vão ter de entrar outra vez. Este aparelho continua com sessão.';

  @override
  String get accountLogoutOthersAction => 'Terminar';

  @override
  String get accountLogoutOthersDone => 'Sessão terminada nos outros aparelhos';

  @override
  String get accountExport => 'Exportar os meus dados';

  @override
  String get accountExportExplain =>
      'Um ZIP com a conta, os ficheiros pessoais, links, partilhas e o Cofre (encriptado)';

  @override
  String get accountExportStarted =>
      'A exportação começou: o browser está a descarregar o ZIP.';

  @override
  String get accountExportPreparing => 'A preparar a exportação… pode demorar.';

  @override
  String get accountExportTooBig =>
      'A exportação tem mais de 300 MB: usa o browser de um computador.';
}
