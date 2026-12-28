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

  /// [filter] vai direto na consulta: `to_check=1`, `cards=1` ou `status=...`.
  Future<PluggyInbox> fetchInbox(
    int spaceId, {
    String filter = 'to_check=1',
    int limit = 50,
    int? accountId,
  }) async {
    final json = await _api.get(
      '/spaces/$spaceId/pluggy/inbox?$filter&per_page=$limit'
      '${accountId == null ? '' : '&account_id=$accountId'}',
    );
    final summary = json['summary'] as Map<String, dynamic>? ?? {};
    final items = (json['data'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .map(PluggyImportedTxItem.fromJson)
        .toList();

    return (
      summary: {
        for (final MapEntry(:key, :value) in summary.entries)
          key: (value as num).toInt(),
      },
      items: items,
      balances: (json['balances'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .map(PluggyBalance.fromJson)
          .toList(),
      total:
          ((json['meta'] as Map?)?['total'] as num?)?.toInt() ?? items.length,
    );
  }

  /// Contas em aberto que o movimento pode pagar ou receber.
  Future<List<PluggyTarget>> fetchOptions(int spaceId, int txId) async {
    final json = await _api.get('/spaces/$spaceId/pluggy/inbox/$txId/options');
    return (json['data'] as List<dynamic>)
        .map((item) => PluggyTarget.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  /// O movimento é [target]: algo já lançado ou uma conta em aberto.
  Future<void> settle(int spaceId, int txId, PluggyTarget target) =>
      _reconcile(spaceId, txId, switch (target.type) {
        'movement' => {
          'action': 'link_movement',
          'account_movement_id': target.id,
        },
        'payable' => {'action': 'settle_payable', 'payable_id': target.id},
        _ => {'action': 'settle_installment', 'installment_id': target.id},
      });

  Future<void> createMovement(
    int spaceId,
    int txId, {
    required String name,
    int? categoryId,
  }) => _reconcile(spaceId, txId, {
    'action': 'create_movement',
    'counterparty_name': name,
    'category_id': ?categoryId,
  });

  Future<void> _reconcile(int spaceId, int txId, Map<String, dynamic> body) =>
      _api.post('/spaces/$spaceId/pluggy/inbox/$txId/reconcile', body);

  Future<void> ignoreTransaction(int spaceId, int txId) async {
    await _api.post('/spaces/$spaceId/pluggy/inbox/$txId/ignore', {});
  }
}
