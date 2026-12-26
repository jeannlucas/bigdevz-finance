import 'dart:convert';

import 'package:bigdevz_finance/bootstrap.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import '../support/fake_backend.dart';

const _nubank = {
  'id': 7,
  'space_id': 1,
  'name': 'NUBANK',
  'balance': '1000.00',
  'opening_balance': '0.00',
  'opening_balance_date': '2026-01-01',
};
const _carteira = {
  'id': 5,
  'space_id': 1,
  'name': 'CARTEIRA',
  'balance': '-50.00',
  'opening_balance': '0.00',
  'opening_balance_date': '2026-01-01',
};

void main() {
  late FakeBackend backend;
  late MemorySessionStorage storage;

  setUp(() {
    backend = FakeBackend();
    storage = MemorySessionStorage();
    for (final id in [1, 2]) {
      for (final path in ['payables', 'agreements', 'statement']) {
        backend.routes['GET /spaces/$id/$path'] = {'data': <Object>[]};
      }
      for (final type in ['income', 'expense']) {
        backend.routes['GET /spaces/$id/categories?type=$type'] = {
          'data': <Object>[],
        };
      }
      backend.routes['GET /spaces/$id/accounts'] = {
        'data': [_carteira, _nubank],
      };
    }
    backend.routes['POST /spaces/1/agreements/direct-income'] = {
      'data': {
        'id': 1,
        'description': 'VENDA',
        'total': '150.00',
        'installment_count': 1,
        'received': '150.00',
        'remaining': '0.00',
        'paid_installments': 1,
        'overdue_installments': 0,
        'next_due_date': null,
        'installments': <Object>[],
      },
    };
  });

  Future<void> launch(WidgetTester tester, {double width = 1440}) async {
    tester.view.physicalSize = Size(width, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      buildApp(
        baseUrl: 'http://api.test/api',
        storage: storage,
        client: backend.client,
      ),
    );
    await tester.pumpAndSettle();
    if (find.text('Entrar').evaluate().isEmpty) return;
    await tester.enterText(
      find.widgetWithText(TextFormField, 'E-mail'),
      'teste@example.com',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Senha'),
      'senha-certa',
    );
    await tester.tap(find.text('Entrar'));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String label, String text) async {
    await tester.enterText(find.widgetWithText(TextFormField, label), text);
    await tester.pumpAndSettle();
  }

  Future<void> enter(WidgetTester tester) async {
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
  }

  List<http.Request> posts(String path) => backend.requests
      .where((r) => r.method == 'POST' && r.url.path == '/api$path')
      .toList();

  Future<void> openIncome(WidgetTester tester) async {
    await tap(tester, find.byKey(const ValueKey('launch_button')));
    await tap(tester, find.text('Já recebi').last);
    await tester.pumpAndSettle();
  }

  for (final width in [520.0, 1440.0]) {
    testWidgets(
      'AC-FIN-039 e AC-UI-023: receita recebida em uma janela, com Enter, e conta lembrada em ${width.toInt()}px',
      (tester) async {
        await launch(tester, width: width);
        await openIncome(tester);
        expect(find.text('Registrar Receita Recebida'), findsOneWidget);
        // Sem histórico, a conta é escolha explícita.
        expect(find.text('Selecione uma conta'), findsOneWidget);
        await tap(tester, find.text('Selecione uma conta'));
        await tester.tap(find.text('NUBANK').last);
        await tester.pumpAndSettle();
        await type(tester, 'Valor Recebido *', '15000');
        await type(tester, 'Descrição da Receita *', 'Venda');
        await enter(tester);

        final request = posts('/spaces/1/agreements/direct-income').single;
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['account_id'], 7);
        expect(body['amount'], '150.00');
        expect(body['description'], 'VENDA');
        expect(request.headers['Idempotency-Key'], isNotEmpty);
        expect(find.text('Registrar Receita Recebida'), findsNothing);

        await openIncome(tester);
        expect(find.text('Selecione uma conta'), findsNothing);
        expect(
          find.descendant(
            of: find.byType(DropdownButtonFormField<int>),
            matching: find.text('NUBANK'),
          ),
          findsOneWidget,
        );
      },
    );
  }

  testWidgets(
    'AC-FIN-040: repetir após falha de rede usa a mesma chave; mudar o conteúdo usa outra',
    (tester) async {
      backend.overrides['POST /spaces/1/agreements/direct-income'] = (_) =>
          throw http.ClientException('rede');
      await launch(tester);
      await openIncome(tester);
      await tap(tester, find.text('Selecione uma conta'));
      await tester.tap(find.text('NUBANK').last);
      await tester.pumpAndSettle();
      await type(tester, 'Valor Recebido *', '15000');
      await type(tester, 'Descrição da Receita *', 'Venda');
      final confirm = find.text('Confirmar Receita Recebida');
      await tap(tester, confirm);
      expect(find.textContaining('não duplica'), findsOneWidget);
      await tap(tester, confirm);
      await type(tester, 'Descrição da Receita *', 'Outra venda');
      await tap(tester, confirm);

      final keys = posts('/spaces/1/agreements/direct-income')
          .map((r) => r.headers['Idempotency-Key'])
          .toList();
      expect(keys, hasLength(3));
      expect(keys[1], keys[0]);
      expect(keys[2], isNot(keys[0]));
    },
  );

  for (final (tab, open, submit, path) in [
    ('A pagar', 'Nova conta a pagar', 'Salvar conta a pagar', 'payables'),
    (
      'A receber',
      'Nova conta a receber',
      'Salvar conta a receber',
      'agreements',
    ),
  ]) {
    testWidgets(
      'AC-UI-023 e AC-UI-024: $open salva com Enter e pergunta antes de descartar',
      (tester) async {
        await launch(tester);
        await tap(tester, find.text(tab).first);

        // Vazio fecha direto.
        await tap(tester, find.text(open));
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.text(submit), findsNothing);

        await tap(tester, find.text(open));
        await type(tester, 'Descrição *', 'Teste');
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.text('Descartar este lançamento?'), findsOneWidget);
        await tap(tester, find.text('Continuar editando'));
        expect(find.text('TESTE'), findsOneWidget);

        // Enter na descrição leva ao valor, sem enviar; no valor, salva.
        await tester.showKeyboard(
          find.widgetWithText(TextFormField, 'Descrição *'),
        );
        await enter(tester);
        expect(posts('/spaces/1/$path'), isEmpty);
        await type(tester, 'Valor *', '5000');
        await enter(tester);
        expect(posts('/spaces/1/$path'), hasLength(1));

        if (find.text(submit).evaluate().isNotEmpty) {
          await tap(tester, find.byTooltip('Fechar'));
          await tap(tester, find.text('Descartar'));
          expect(find.text(submit), findsNothing);
        }
      },
    );
  }
}
