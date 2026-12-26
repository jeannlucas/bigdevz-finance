import 'package:bigdevz_finance/core/api_client.dart';
import 'package:bigdevz_finance/features/integrations/data/pluggy_models.dart';

class PluggyRepository {
  PluggyRepository(this._api);

  final ApiClient _api;

  Future<PluggyStatusResponse> fetchStatus() async {
    final json = await _api.get('/pluggy/status');
    return PluggyStatusResponse.fromJson(json);
  }

  Future<void> storeConnection({
    required String clientId,
    required String clientSecret,
    String label = 'Meu Pluggy',
  }) async {
    await _api.post('/pluggy/connection', {
      'label': label,
      'client_id': clientId,
      'client_secret': clientSecret,
    });
  }

  Future<void> revokeConnection() async {
    await _api.delete('/pluggy/connection');
  }

  Future<({PluggyItemSummary item, List<PluggyDiscoveredAccount> accounts})>
  registerItem(String pluggyItemId) async {
    final json = await _api.post('/pluggy/items', {
      'pluggy_item_id': pluggyItemId,
    });

    final item = PluggyItemSummary.fromJson(
      json['item'] as Map<String, dynamic>,
    );
    final accounts = (json['discovered_accounts'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .map(PluggyDiscoveredAccount.fromJson)
        .toList();

    return (item: item, accounts: accounts);
  }

  Future<void> linkAccounts(
    int itemId,
    List<Map<String, dynamic>> links,
  ) async {
    await _api.post('/pluggy/items/$itemId/links', {'links': links});
  }

  Future<PluggySyncLogSummary> syncItem(int itemId) async {
    final json = await _api.post('/pluggy/items/$itemId/sync', {});
    return PluggySyncLogSummary.fromJson(
      json['sync_log'] as Map<String, dynamic>,
    );
  }

  Future<({Map<String, int> summary, List<PluggyImportedTxItem> items})>
  fetchInbox(int spaceId, {String? status}) async {
    final query = status != null ? '?status=$status' : '';
    final json = await _api.get('/spaces/$spaceId/pluggy/inbox$query');

    final rawSummary = json['summary'] as Map<String, dynamic>? ?? {};
    final summary = {
      'pending_count': (rawSummary['pending_count'] as num?)?.toInt() ?? 0,
      'review_count': (rawSummary['review_count'] as num?)?.toInt() ?? 0,
      'reconciled_count':
          (rawSummary['reconciled_count'] as num?)?.toInt() ?? 0,
    };

    final items = (json['data'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .map(PluggyImportedTxItem.fromJson)
        .toList();

    return (summary: summary, items: items);
  }

  Future<void> reconcileTransaction(
    int spaceId,
    int txId, {
    required String action,
    int? accountMovementId,
  }) async {
    await _api.post('/spaces/$spaceId/pluggy/inbox/$txId/reconcile', {
      'action': action,
      'account_movement_id': ?accountMovementId,
    });
  }

  Future<void> ignoreTransaction(int spaceId, int txId) async {
    await _api.post('/spaces/$spaceId/pluggy/inbox/$txId/ignore', {});
  }
}
