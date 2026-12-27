import 'package:bigdevz_finance/core/api_client.dart';
import 'package:bigdevz_finance/features/integrations/data/pluggy_models.dart';
import 'package:bigdevz_finance/features/integrations/presentation/integrations_screen.dart';
import 'package:bigdevz_finance/features/integrations/presentation/pluggy_inbox_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeApiClient extends ApiClient {
  _FakeApiClient({this.syncStatus = 'success'})
    : super(baseUrl: 'http://127.0.0.1:8000/api');

  final String syncStatus;
  final List<Map<String, dynamic>> posts = [];
  bool empty = false;

  /// Segundo banco na conferência, com um movimento.
  bool twoBanks = false;
  final List<String> gets = [];

  @override
  Future<Map<String, dynamic>> get(String path) async {
    gets.add(path);
    final onlySecond = path.contains('account_id=2');
    if (path == '/pluggy/status') {
      return {
        'enabled': true,
        'allowed_for_user': true,
        'connection': {'id': 1, 'label': 'Meu Pluggy', 'is_active': true},
        'items': [
          {
            'id': 10,
            'pluggy_item_id': 'item-test',
            'institution_name': 'Mercado Pago',
            'status': 'UPDATED',
            'account_links': [
              {
                'id': 1,
                'space_id': 1,
                'account_id': 1,
                'pluggy_account_id': 'acc-1',
                'pluggy_account_name': 'Conta',
                'pluggy_account_type': 'BANK',
                'is_active': true,
              },
            ],
          },
        ],
        'sync_logs': <Object>[],
      };
    }
    if (path.endsWith('/options')) {
      return {
        'data': [_target('payable', 77, 'Conta de luz')],
      };
    }
    return {
      'summary': {'to_check_count': empty ? 0 : 3},
      'balances': [
        {
          'account_id': 1,
          'to_check_count': empty ? 0 : 3,
          'account_name': 'Conta',
          'bank_cents': 100000,
          'finance_cents': empty ? 100000 : 90000,
        },
        if (twoBanks)
          {
            'account_id': 2,
            'to_check_count': 1,
            'account_name': 'Outro',
            'bank_cents': null,
            'finance_cents': 5000,
          },
      ],
      'data': [
        if (twoBanks) _tx(4, 'debit', 900, name: 'Loja', account: 2),
        if (!empty && !onlySecond) ...[
          _tx(1, 'debit', 4550, suggestion: _target('payable', 9, 'Internet')),
          _tx(2, 'credit', 123456, name: 'Cliente Exemplo'),
          _tx(3, 'debit', 700, suggestion: _target('movement', 5, 'Padaria')),
        ],
      ],
    };
  }

  static Map<String, dynamic> _target(String type, int id, String title) => {
    'type': type,
    'id': id,
    'title': title,
    'amount': '45.50',
    'due_date': '2026-12-20',
  };

  static Map<String, dynamic> _tx(
    int id,
    String type,
    int cents, {
    String? name,
    int account = 1,
    Map<String, dynamic>? suggestion,
  }) => {
    'id': id,
    'account_id': account,
    'amount_cents': cents,
    'type': type,
    'posted_at': '2026-12-25',
    'description': 'Pix $id',
    'counterparty_name': name,
    'suggestion': suggestion,
  };

  @override
  Future<Map<String, dynamic>> post(
    String path,
    Map<String, dynamic> body, {
    String? idempotencyKey,
  }) async {
    posts.add({'path': path, ...body});
    return {
      'sync_log': {'id': 2, 'status': syncStatus, 'transactions_imported': 0},
    };
  }
}

void main() {
  Future<void> import(WidgetTester tester, String status) async {
    await tester.pumpWidget(
      MaterialApp(
        home: IntegrationsScreen(
          apiClient: _FakeApiClient(syncStatus: status),
          activeSpaceId: 1,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(pluggyRefreshNotice), findsOneWidget);
    await tester.ensureVisible(find.text('Importar agora'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Importar agora'));
    await tester.pumpAndSettle();
  }

  testWidgets('Importar agora avisa quando a importação falha', (tester) async {
    await import(tester, 'failed');
    expect(find.textContaining('A importação falhou'), findsOneWidget);
  });

  testWidgets('Importar agora explica quando não há novidade', (tester) async {
    await import(tester, 'success');
    expect(find.textContaining('Nenhuma movimentação nova'), findsOneWidget);
  });

  Future<_FakeApiClient> open(WidgetTester tester, {bool empty = false}) async {
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = _FakeApiClient()..empty = empty;
    await tester.pumpWidget(
      MaterialApp(home: PluggyInboxScreen(apiClient: api, spaceId: 1)),
    );
    await tester.pumpAndSettle();
    return api;
  }

  testWidgets('conferência mostra valores, saldos e o que cada item parece', (
    tester,
  ) async {
    await open(tester);
    expect(find.text('- R\$ 45,50'), findsOneWidget);
    expect(find.text('+ R\$ 1.234,56'), findsOneWidget);
    expect(find.text('CLIENTE EXEMPLO'), findsOneWidget);
    expect(find.textContaining('pagamento de INTERNET'), findsOneWidget);
    expect(find.textContaining('PADARIA já foi lançado'), findsOneWidget);
    expect(find.text('R\$ 100,00'), findsOneWidget); // diferença
    expect(tester.takeException(), isNull);
  });

  testWidgets('confirmar usa a sugestão, conta ou lançamento repetido', (
    tester,
  ) async {
    final api = await open(tester);
    await tester.tap(find.text('Confirmar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('É o mesmo'));
    await tester.pumpAndSettle();
    expect(api.posts.map((post) => post['action']), [
      'settle_payable',
      'link_movement',
    ]);
    expect(api.posts.first['payable_id'], 9);
    expect(api.posts.last['account_movement_id'], 5);
  });

  testWidgets('sem sugestão, lança com o nome escolhido', (tester) async {
    final api = await open(tester);
    await tester.tap(find.text('Lançar'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('pluggy-name')), 'Fulano');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Confirmar').last);
    await tester.pumpAndSettle();
    expect(api.posts.single['action'], 'create_movement');
    expect(api.posts.single['counterparty_name'], 'FULANO');
  });

  testWidgets('É outra coisa permite escolher uma conta em aberto', (
    tester,
  ) async {
    final api = await open(tester);
    await tester.tap(find.text('É outra coisa').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Conta a pagar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('CONTA DE LUZ'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Confirmar').last);
    await tester.pumpAndSettle();
    expect(api.posts.single['payable_id'], 77);
  });

  testWidgets('fila vazia mostra que está tudo certo', (tester) async {
    await open(tester, empty: true);
    expect(find.text('Tudo certo'), findsOneWidget);
    expect(find.text('Saldos iguais'), findsOneWidget);
  });

  testWidgets('escolher um banco mostra só ele, e dá para voltar', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = _FakeApiClient()..twoBanks = true;
    await tester.pumpWidget(
      MaterialApp(home: PluggyInboxScreen(apiClient: api, spaceId: 1)),
    );
    await tester.pumpAndSettle();
    expect(find.text('LOJA'), findsOneWidget);
    expect(find.text('CLIENTE EXEMPLO'), findsOneWidget);
    expect(find.text('Toque em um banco para ver só ele.'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('bank-2')));
    await tester.pumpAndSettle();
    expect(api.gets.last, contains('account_id=2'));
    expect(find.text('Para conferir (1)'), findsOneWidget);
    expect(find.text('LOJA'), findsOneWidget);
    expect(find.text('CLIENTE EXEMPLO'), findsNothing);

    await tester.tap(find.text('Ver todos'));
    await tester.pumpAndSettle();
    expect(api.gets.last, isNot(contains('account_id')));
    expect(find.text('CLIENTE EXEMPLO'), findsOneWidget);
  });

  for (final (width, columns) in [(1400.0, 3), (800.0, 2), (360.0, 1)]) {
    testWidgets('em $width de largura mostra $columns por linha', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = _FakeApiClient()..twoBanks = true;
      await tester.pumpWidget(
        MaterialApp(home: PluggyInboxScreen(apiClient: api, spaceId: 1)),
      );
      await tester.pumpAndSettle();
      final tops = [
        for (final id in [4, 1, 2, 3])
          tester.getTopLeft(find.byKey(ValueKey(id))).dy,
      ];
      expect(tops.where((top) => top == tops.first).length, columns);
      expect(tester.takeException(), isNull);
    });
  }
}
