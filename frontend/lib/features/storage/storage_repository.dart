import '../../core/api/api_client.dart';
import 'storage_status.dart';

/// Estado do armazenamento e quotas.
class StorageRepository {
  StorageRepository(this._api);

  final ApiClient _api;

  /// Com [refresh], o servidor recalcula o espaço de raiz em vez de usar a cache.
  Future<StorageStatus> status({bool refresh = false}) async =>
      StorageStatus.fromJson(
        await _api.get('/storage', query: {if (refresh) 'refresh': 'true'}),
      );

  /// Quota da cloud inteira (admin). `null` = sem limite.
  Future<void> setCloudQuota(int? bytes) async {
    await _api.put('/admin/storage/quota', data: {'quotaBytes': bytes});
  }

  /// Quota do espaço pessoal de um utilizador (admin). `null` = sem limite.
  Future<void> setUserQuota(int userId, int? bytes) async {
    await _api.put('/users/$userId/quota', data: {'quotaBytes': bytes});
  }
}
