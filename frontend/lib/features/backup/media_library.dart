import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:photo_manager/photo_manager.dart';

/// Acesso às fotos do telemóvel que o utilizador deu à app.
enum MediaAccess { granted, limited, denied }

/// Um álbum da galeria (no Android, uma pasta: Câmara, Screenshots, WhatsApp...).
class MediaAlbum {
  const MediaAlbum({
    required this.id,
    required this.name,
    required this.count,
    this.isCamera = false,
  });

  final String id;
  final String name;
  final int count;

  /// O álbum das fotos tiradas com a câmara (escolhido por defeito).
  final bool isCamera;
}

/// Bytes de uma foto ou vídeo, lidos por bocados (um vídeo de vários GB nunca fica
/// todo em memória).
class MediaFile {
  const MediaFile({required this.size, required this.openRead});

  final int size;
  final Stream<List<int>> Function(int start, int end) openRead;
}

/// Uma foto ou vídeo da galeria.
class MediaAsset {
  const MediaAsset({
    required this.id,
    required this.name,
    required this.createdAt,
    required this.open,
    this.isVideo = false,
  });

  /// Id estável na galeria (é assim que se sabe o que já foi copiado).
  final String id;

  /// Nome do ficheiro (ex.: IMG_20261125_101500.jpg).
  final String name;
  final DateTime createdAt;
  final bool isVideo;

  /// Abre o ficheiro original, ou `null` se já não existir (ex.: apagado entretanto).
  final Future<MediaFile?> Function() open;
}

/// A galeria do telemóvel. Interface para os testes usarem uma galeria falsa.
abstract class MediaLibrary {
  /// Acesso atual; com [request], pede-o ao utilizador (janela do Android).
  Future<MediaAccess> access({bool request = false});

  Future<List<MediaAlbum>> albums();

  /// Fotos (e vídeos, se [includeVideos]) dos álbuns [albumIds], das mais recentes
  /// para as mais antigas.
  Future<List<MediaAsset>> assets(
    List<String> albumIds, {
    required bool includeVideos,
  });

  /// Abre as definições da app no Android (para dar acesso depois de o ter recusado).
  Future<void> openSettings();
}

/// A galeria real, com o plugin photo_manager (MediaStore do Android).
class PhotoManagerLibrary implements MediaLibrary {
  // mediaLocation: pede também ACCESS_MEDIA_LOCATION. Sem ela, o Android (10+) tira
  // a localização GPS das fotos lidas — e a cópia não seria igual ao original.
  static const _option = PermissionRequestOption(
    androidPermission: AndroidPermission(
      type: RequestType.common,
      mediaLocation: true,
    ),
  );

  static const _pageSize = 200;

  @override
  Future<MediaAccess> access({bool request = false}) async {
    final state = request
        ? await PhotoManager.requestPermissionExtend(requestOption: _option)
        : await PhotoManager.getPermissionState(requestOption: _option);
    return switch (state) {
      PermissionState.authorized => MediaAccess.granted,
      PermissionState.limited => MediaAccess.limited,
      _ => MediaAccess.denied,
    };
  }

  @override
  Future<List<MediaAlbum>> albums() async {
    final paths = await PhotoManager.getAssetPathList(hasAll: false);
    final albums = [
      for (final p in paths)
        MediaAlbum(
          id: p.id,
          name: p.name,
          count: await p.assetCountAsync,
          isCamera: p.name.toLowerCase() == 'camera',
        ),
    ];
    // Câmara primeiro, depois os maiores.
    albums.sort((a, b) {
      if (a.isCamera != b.isCamera) return a.isCamera ? -1 : 1;
      return b.count.compareTo(a.count);
    });
    return albums;
  }

  @override
  Future<List<MediaAsset>> assets(
    List<String> albumIds, {
    required bool includeVideos,
  }) async {
    final paths = await PhotoManager.getAssetPathList(
      hasAll: false,
      type: includeVideos ? RequestType.common : RequestType.image,
      filterOption: FilterOptionGroup(
        orders: [const OrderOption(type: OrderOptionType.createDate)],
      ),
    );
    final wanted = albumIds.toSet();
    final result = <MediaAsset>[];
    for (final path in paths.where((p) => wanted.contains(p.id))) {
      for (var page = 0; ; page++) {
        final list = await path.getAssetListPaged(page: page, size: _pageSize);
        for (final e in list) {
          result.add(
            MediaAsset(
              id: e.id,
              name: e.title ?? await e.titleAsync,
              createdAt: e.createDateTime,
              isVideo: e.type == AssetType.video,
              open: () => _open(e),
            ),
          );
        }
        if (list.length < _pageSize) break;
      }
    }
    result.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return result;
  }

  static Future<MediaFile?> _open(AssetEntity asset) async {
    final File? file = await asset.originFile;
    if (file == null || !await file.exists()) return null;
    return MediaFile(size: await file.length(), openRead: file.openRead);
  }

  @override
  Future<void> openSettings() => PhotoManager.openSetting();
}

/// Tipo de rede atual.
enum NetworkKind {
  none,

  /// Dados móveis (ou outra rede que pode ser paga ao MB).
  mobile,

  /// Wi-Fi ou cabo.
  unmetered,
}

/// Rede atual. Interface para os testes.
abstract class NetworkInfo {
  Future<NetworkKind> current();
}

class ConnectivityNetworkInfo implements NetworkInfo {
  @override
  Future<NetworkKind> current() async {
    final results = await Connectivity().checkConnectivity();
    // Com uma VPN (ex.: Tailscale), a lista traz a VPN E a rede por baixo.
    if (results.contains(ConnectivityResult.wifi) ||
        results.contains(ConnectivityResult.ethernet)) {
      return NetworkKind.unmetered;
    }
    if (results.every((r) => r == ConnectivityResult.none)) {
      return NetworkKind.none;
    }
    return NetworkKind.mobile;
  }
}
