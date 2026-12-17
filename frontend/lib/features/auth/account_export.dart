import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_client.dart';
import '../../core/errors/friendly_error.dart';
import '../../core/platform/browser_download.dart';
import '../../l10n/l10n.dart';

/// No telemóvel o "Guardar como" recebe os bytes em memória: acima disto, pede-se o
/// browser de um computador (lá não há limite).
const _maxSaveBytes = 300 * 1024 * 1024;

/// "Exportar os meus dados" (portabilidade, RGPD): um ZIP com a conta, os links, as
/// partilhas, os favoritos, os pedidos, os ficheiros pessoais e o Cofre (encriptado).
Future<void> exportAccount(BuildContext context, ApiClient api) async {
  final l = context.l10n;
  final messenger = ScaffoldMessenger.of(context);
  final name = 'meu-cloud-export.zip';
  try {
    if (kIsWeb) {
      final data = await api.post('/auth/export-link');
      final access = data['access'] as String;
      startBrowserDownload(
        api.uri('/auth/export', query: {'access': access}),
        name,
      );
      messenger.showSnackBar(SnackBar(content: Text(l.accountExportStarted)));
      return;
    }
    // Pergunta primeiro o tamanho: sem isto, uma conta com dezenas de GB enchia o
    // telemóvel (e gastava os dados móveis) só para no fim dizer que é grande demais.
    final info = await api.post('/auth/export-link');
    final estimated = (info['estimatedBytes'] as num?)?.toInt() ?? 0;
    if (estimated > _maxSaveBytes) {
      messenger.showSnackBar(SnackBar(content: Text(l.accountExportTooBig)));
      return;
    }
    messenger.showSnackBar(SnackBar(content: Text(l.accountExportPreparing)));
    final tempDir = await Directory.systemTemp.createTemp('meu-cloud-');
    try {
      final file = File('${tempDir.path}/$name');
      await api.download('/auth/export', savePath: file.path);
      if (await file.length() > _maxSaveBytes) {
        messenger.showSnackBar(SnackBar(content: Text(l.accountExportTooBig)));
        return;
      }
      await FilePicker.saveFile(
        fileName: name,
        bytes: await file.readAsBytes(),
        mimeType: 'application/zip',
      );
    } finally {
      await tempDir.delete(recursive: true).catchError((_) => tempDir);
    }
  } catch (e, s) {
    messenger.showSnackBar(SnackBar(content: Text(friendlyError(e, s))));
  }
}
