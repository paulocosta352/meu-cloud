import '../../core/api/api_client.dart';
import 'storage_status.dart';

/// Consulta o estado do armazenamento do servidor.
class StorageRepository {
  StorageRepository(this._api);

  final ApiClient _api;

  Future<StorageStatus> status() async =>
      StorageStatus.fromJson(await _api.get('/storage'));
}
