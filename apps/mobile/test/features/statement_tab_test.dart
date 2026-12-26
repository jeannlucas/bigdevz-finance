import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'package:bigdevz_finance/core/api_client.dart';
import 'package:bigdevz_finance/features/accounts/accounts_repository.dart';
import 'package:bigdevz_finance/features/auth/auth_models.dart';
import 'package:bigdevz_finance/features/settings/preferences_controller.dart';
import 'package:bigdevz_finance/features/statement/statement_repository.dart';
import 'package:bigdevz_finance/features/statement/statement_tab.dart';

import '../support/fake_backend.dart';

const pf = Space(id: 1, kind: 'PF', name: 'Pessoal');

void main() {
  late MemorySessionStorage storage;

  setUp(() {
    storage = MemorySessionStorage();
  });

  Widget buildTestWidget({
    required http.Client client,
    PreferencesController? preferences,
  }) {
    final api = ApiClient(baseUrl: 'http://test.local', client: client);

    return MultiProvider(
      providers: [
        Provider(create: (_) => AccountsRepository(api)),
        Provider(create: (_) => StatementRepository(api)),
        ChangeNotifierProvider<PreferencesController?>.value(
          value: preferences,
        ),
      ],
      child: const MaterialApp(home: StatementTab(space: pf)),
    );
  }

  testWidgets('renders statement entries with credit and debit formatting', (
    tester,
  ) async {
    final client = MockClient((request) async {
      if (request.url.path == '/spaces/1/accounts') {
        return http.Response(
          jsonEncode({
            'data': [
              {
                'id': 10,
                'name': 'Banco do Brasil',
                'balance': '1000.00',
                'opening_balance': '1000.00',
                'opening_balance_date': '2026-01-01',
                'is_archived': false,
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }

      if (request.url.path == '/spaces/1/statement') {
        return http.Response(
          jsonEncode({
            'data': [
              {
                'id': 1,
                'account_id': 10,
                'account_name': 'Banco do Brasil',
                'effective_date': '2026-02-15',
                'amount': '350.00',
                'raw_amount_cents': -35000,
                'direction': 'debit',
                'type': 'payment',
                'description': 'Pagamento de Internet',
              },
              {
                'id': 2,
                'account_id': 10,
                'account_name': 'Banco do Brasil',
                'effective_date': '2026-02-10',
                'amount': '1200.00',
                'raw_amount_cents': 120000,
                'direction': 'credit',
                'type': 'receipt',
                'description': 'Recebimento de Salário',
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }

      return http.Response('Not found', 404);
    });

    await tester.pumpWidget(buildTestWidget(client: client));
    await tester.pumpAndSettle();

    expect(find.text('Extrato'), findsOneWidget);
    expect(find.text('PAGAMENTO DE INTERNET'), findsOneWidget);
    expect(find.text('RECEBIMENTO DE SALÁRIO'), findsOneWidget);
    expect(find.text('- R\$ 350,00'), findsOneWidget);
    expect(find.text('+ R\$ 1.200,00'), findsOneWidget);
  });

  testWidgets(
    'StatementTab inicializa sem filtro de direção e sem status restritivo, listando todas as movimentações do mês corrente',
    (tester) async {
      String? requestedUrl;
      final client = MockClient((request) async {
        if (request.url.path == '/spaces/1/accounts') {
          return http.Response(
            jsonEncode({'data': []}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.url.path == '/spaces/1/statement') {
          requestedUrl = request.url.toString();
          return http.Response(
            jsonEncode({
              'data': [
                {
                  'id': 101,
                  'account_id': 1,
                  'account_name': 'Conta Corrente',
                  'effective_date': '2026-11-05',
                  'amount': '500.00',
                  'raw_amount_cents': 50000,
                  'direction': 'credit',
                  'type': 'receipt',
                  'description': 'Recebimento de Consultoria',
                },
                {
                  'id': 102,
                  'account_id': 1,
                  'account_name': 'Conta Corrente',
                  'effective_date': '2026-11-12',
                  'amount': '150.00',
                  'raw_amount_cents': -15000,
                  'direction': 'debit',
                  'type': 'payment',
                  'description': 'Pagamento de Energia',
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('Not found', 404);
      });

      await tester.pumpWidget(buildTestWidget(client: client));
      await tester.pumpAndSettle();

      // Confirma que a URL não restringe direção nem status
      expect(requestedUrl, isNotNull);
      final uri = Uri.parse(requestedUrl!);
      expect(uri.queryParameters.containsKey('direction'), isFalse);
      expect(uri.queryParameters.containsKey('status'), isFalse);
      expect(uri.queryParameters.containsKey('from'), isTrue);
      expect(uri.queryParameters.containsKey('to'), isTrue);

      // Ambas as movimentações (entrada e saída) estão visíveis
      expect(find.text('RECEBIMENTO DE CONSULTORIA'), findsOneWidget);
      expect(find.text('PAGAMENTO DE ENERGIA'), findsOneWidget);
      expect(find.text('+ R\$ 500,00'), findsOneWidget);
      expect(find.text('- R\$ 150,00'), findsOneWidget);
    },
  );

  testWidgets('masks values when obscureValues is true', (tester) async {
    final client = MockClient((request) async {
      if (request.url.path == '/spaces/1/accounts') {
        return http.Response(
          jsonEncode({'data': []}),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (request.url.path == '/spaces/1/statement') {
        return http.Response(
          jsonEncode({
            'data': [
              {
                'id': 1,
                'account_id': 1,
                'account_name': 'Nubank',
                'effective_date': '2026-02-15',
                'amount': '500.00',
                'raw_amount_cents': 50000,
                'direction': 'credit',
                'type': 'receipt',
                'description': 'Venda',
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response('Not found', 404);
    });

    await storage.write(PreferencesController.hideByDefaultKey, 'true');
    final preferences = PreferencesController(storage: storage);
    await preferences.load();

    await tester.pumpWidget(
      buildTestWidget(client: client, preferences: preferences),
    );
    await tester.pumpAndSettle();

    expect(find.text('+ R\$ ••••••••'), findsOneWidget);
    expect(find.text('+ R\$ 500,00'), findsNothing);
  });

  testWidgets('shows empty state when no entries exist', (tester) async {
    final client = MockClient((request) async {
      return http.Response(
        jsonEncode({'data': []}),
        200,
        headers: {'content-type': 'application/json'},
      );
    });

    await tester.pumpWidget(buildTestWidget(client: client));
    await tester.pumpAndSettle();

    expect(find.text('Nenhuma movimentação encontrada'), findsOneWidget);
  });

  Map<String, Object?> entry(
    int id,
    String type,
    int cents, {
    String date = '2026-06-10',
    String account = 'Nubank',
    String? flow,
    String? name,
    int? transferId,
    String? counterpart,
    Map<String, Object?>? category,
  }) => {
    'id': id,
    'account_id': id,
    'account_name': account,
    'effective_date': date,
    'amount':
        '${cents.abs() ~/ 100}.${(cents.abs() % 100).toString().padLeft(2, '0')}',
    'raw_amount_cents': cents,
    'direction': cents < 0 ? 'debit' : 'credit',
    'type': type,
    'description': 'Pagamento: $name',
    'name': name,
    'flow': flow ?? (cents < 0 ? 'out' : 'in'),
    'transfer_id': transferId,
    'counterpart_name': counterpart,
    'category': category,
  };

  Future<List<Uri>> open(
    WidgetTester tester,
    List<Map<String, Object?>> entries, {
    double width = 1200,
    PreferencesController? preferences,
  }) async {
    tester.view.physicalSize = Size(width, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final statementRequests = <Uri>[];
    http.Response json(Object data) => http.Response.bytes(
      utf8.encode(jsonEncode({'data': data})),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/statement')) {
        statementRequests.add(request.url);
        return json(entries);
      }
      if (request.url.path.endsWith('/accounts')) {
        return json([
          for (final (id, name) in [(1, 'Nubank'), (2, 'Itaú')])
            {
              'id': id,
              'name': name,
              'balance': '10.00',
              'opening_balance': '10.00',
              'opening_balance_date': '2026-01-01',
            },
        ]);
      }
      return http.Response('Not found', 404);
    });
    await tester.pumpWidget(
      buildTestWidget(client: client, preferences: preferences),
    );
    await tester.pumpAndSettle();
    return statementRequests;
  }

  final sample = [
    entry(
      1,
      'payment',
      -12000,
      name: 'Mercado',
      category: {'id': 3, 'name': 'Alimentação', 'type': 'expense'},
    ),
    entry(2, 'receipt', 50000, name: 'Salário'),
    entry(
      3,
      'transfer',
      30000,
      account: 'Itaú',
      flow: 'internal',
      transferId: 9,
      counterpart: 'Nubank',
    ),
    entry(
      4,
      'transfer',
      -30000,
      flow: 'internal',
      transferId: 9,
      counterpart: 'Itaú',
    ),
    entry(5, 'payment', -3000, date: '2026-06-04', name: 'Farmácia'),
    entry(
      6,
      'payment_reversal',
      3000,
      date: '2026-06-04',
      flow: 'out',
      name: 'Farmácia',
    ),
  ];

  for (final width in [375.0, 1200.0]) {
    testWidgets(
      'AC-UI-034: agrupa por dia e junta as pontas da transferência em ${width.toInt()}px',
      (tester) async {
        await open(tester, sample, width: width);

        expect(find.textContaining('10 de junho'), findsOneWidget);
        expect(find.text('NUBANK → ITAÚ'), findsOneWidget);
        expect(find.text('MERCADO'), findsOneWidget);
        // Entrou 500, saiu 120: nem a transferência nem o estorno somam.
        expect(find.text(r'R$ 500,00'), findsOneWidget);
        expect(find.text(r'R$ 120,00'), findsOneWidget);
        expect(find.text(r'+ R$ 380,00'), findsNWidgets(2));
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('AC-UI-034: filtra por tipo e busca sem acento, sem nova carga', (
    tester,
  ) async {
    final requests = await open(tester, sample);
    final loads = requests.length;

    await tester.tap(find.widgetWithText(ChoiceChip, 'Entrou'));
    await tester.pumpAndSettle();
    expect(find.text('SALÁRIO'), findsOneWidget);
    expect(find.text('MERCADO'), findsNothing);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Transferências'));
    await tester.pumpAndSettle();
    expect(find.text('NUBANK → ITAÚ'), findsOneWidget);
    expect(find.text('SALÁRIO'), findsNothing);

    await tester.tap(find.text('Limpar filtros'));
    await tester.pumpAndSettle();
    final afterClear = requests.length;
    await tester.enterText(find.byType(TextField), 'alimentacao');
    await tester.pumpAndSettle();
    expect(find.text('MERCADO'), findsOneWidget);
    expect(find.text('SALÁRIO'), findsNothing);

    expect(afterClear, loads + 1);
    expect(requests.length, afterClear);
  });

  testWidgets('AC-UI-034: numa conta só, a transferência conta como saída', (
    tester,
  ) async {
    final requests = await open(tester, [sample[3]]);
    await tester.tap(find.text('Todas as contas'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(MenuItemButton, 'NUBANK'));
    await tester.pumpAndSettle();

    expect(requests.last.queryParameters['account_id'], '1');
    expect(find.text('TRANSFERÊNCIA PARA ITAÚ'), findsOneWidget);
    expect(find.text(r'R$ 300,00'), findsOneWidget);
  });

  testWidgets('AC-UI-035: detalhes mostram conta, tipo e categoria', (
    tester,
  ) async {
    await open(tester, sample);
    await tester.tap(find.text('MERCADO'));
    await tester.pumpAndSettle();
    expect(find.text('Detalhes do lançamento'), findsOneWidget);
    expect(find.text('Pagamento'), findsOneWidget);
    expect(find.text('10/06/2026'), findsOneWidget);
    expect(find.text('Alimentação'), findsOneWidget);

    await tester.tap(find.byTooltip('Fechar'));
    await tester.pumpAndSettle();
    expect(find.text('Detalhes do lançamento'), findsNothing);
  });

  testWidgets('AC-UI-034: valores ocultos também para o leitor de tela', (
    tester,
  ) async {
    await storage.write(PreferencesController.hideByDefaultKey, 'true');
    final preferences = PreferencesController(storage: storage);
    await preferences.load();
    await open(tester, sample, preferences: preferences);
    expect(find.textContaining(RegExp(r'\d,\d\d')), findsNothing);
    expect(find.bySemanticsLabel(RegExp(r'\d,\d\d')), findsNothing);
  });

  testWidgets('AC-UI-034: avisa quando a lista chega ao limite', (
    tester,
  ) async {
    await open(tester, [
      for (var i = 0; i < 500; i++) entry(i, 'payment', -100, name: 'Item $i'),
    ]);
    expect(find.textContaining('500 lançamentos mais recentes'), findsOne);
  });
}
