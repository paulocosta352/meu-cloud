import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:photo_manager/photo_manager.dart';

/// Access to the phone photos the user granted to the app.
enum MediaAccess { granted, limited, denied }

/// A gallery album (on Android, a folder: Camera, Screenshots, WhatsApp...).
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

  /// The album of photos taken with the camera (selected by default).
  final bool isCamera;
}

/// Bytes of a photo or video, read in chunks (a multi-GB video is never held
/// entirely in memory).
class MediaFile {
  const MediaFile({required this.size, required this.openRead});

  final int size;
  final Stream<List<int>> Function(int start, int end) openRead;
}

/// A photo or video from the gallery.
class MediaAsset {
  const MediaAsset({
    required this.id,
    required this.name,
    required this.createdAt,
    required this.open,
    this.isVideo = false,
  });

  /// Stable id in the gallery (this is how we know what has been copied).
  final String id;

  /// File name (e.g. IMG_20261125_101500.jpg).
  final String name;
  final DateTime createdAt;
  final bool isVideo;

  /// Opens the original file, or `null` if it no longer exists (e.g. deleted meanwhile).
  final Future<MediaFile?> Function() open;
}

/// The phone gallery. Interface so tests can use a fake gallery.
abstract class MediaLibrary {
  /// Current access; with [request], asks the user for it (Android prompt).
  Future<MediaAccess> access({bool request = false});

  Future<List<MediaAlbum>> albums();

  /// Photos (and videos, if [includeVideos]) from albums [albumIds], newest
  /// to oldest.
  Future<List<MediaAsset>> assets(
    List<String> albumIds, {
    required bool includeVideos,
  });

  /// Opens the app settings on Android (to grant access after having denied it).
  Future<void> openSettings();
}

/// The real gallery, using the photo_manager plugin (Android MediaStore).
class PhotoManagerLibrary implements MediaLibrary {
  // mediaLocation: also requests ACCESS_MEDIA_LOCATION. Without it, Android (10+) strips
  // the GPS location from photos it reads — and the copy wouldn't match the original.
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
    // Camera first, then the largest.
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

/// Current network type.
enum NetworkKind {
  none,

  /// Mobile data (or another network that may be billed per MB).
  mobile,

  /// Wi-Fi or cable.
  unmetered,
}

/// Current network. Interface for tests.
abstract class NetworkInfo {
  Future<NetworkKind> current();
}

class ConnectivityNetworkInfo implements NetworkInfo {
  @override
  Future<NetworkKind> current() async {
    final results = await Connectivity().checkConnectivity();
    // With a VPN (e.g. Tailscale), the list includes the VPN AND the underlying network.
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
