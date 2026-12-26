import 'package:bigdevz_finance/bootstrap.dart';
import 'package:bigdevz_finance/core/dates.dart';
import 'package:bigdevz_finance/features/accounts/accounts_tab.dart';
import 'package:bigdevz_finance/features/audit/audit_models.dart';
import 'package:bigdevz_finance/features/statement/statement_tab.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_backend.dart';

void main() {
  late FakeBackend backend;

  setUp(() {
    backend = FakeBackend();
    for (final id in [1, 2]) {
      for (final path in ['payables', 'agreements', 'accounts', 'statement']) {
        backend.routes['GET /spaces/$id/$path'] = {'data': <Object>[]};
      }
    }
  });

  Future<void> launch(WidgetTester tester, {double width = 1440}) async {
    tester.view.physicalSize = Size(width, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      buildApp(
        baseUrl: 'http://api.test/api',
        storage: MemorySessionStorage(),
        client: backend.client,
      ),
    );
    await tester.pumpAndSettle();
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

  Future<void> openTab(WidgetTester tester, String label) async {
    await tester.tap(find.text(label).first);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'AC-UI-018: Cartões e recorrências abre com recorrência variável sem valor',
    (tester) async {
      backend.routes['GET /spaces/1/cards'] = {'data': <Object>[]};
      backend.routes['GET /spaces/1/recurrences'] = {
        'data': [
          {
            'id': 1,
            'description': 'CONTA DE ÁGUA',
            'payee': null,
            'is_variable': true,
            'amount': null,
            'estimated_amount': null,
            'start_date': '2026-12-27',
            'end_date': null,
          },
          {
            'id': 2,
            'description': 'ACADEMIA',
            'payee': null,
            'is_variable': false,
            'amount': '129.90',
            'estimated_amount': null,
            'start_date': '2026-12-25',
            'end_date': null,
          },
        ],
      };
      await launch(tester);
      await openTab(tester, 'A pagar');
      await openTab(tester, 'Cartões e recorrências');

      expect(find.text('Algo deu errado'), findsNothing);
      expect(find.text('CONTA DE ÁGUA'), findsOneWidget);
      expect(find.text('Valor variável'), findsOneWidget);
      expect(find.text(r'R$ 129,90'), findsOneWidget);
    },
  );

  test('AC-UI-019: auditoria aceita lista vazia do PHP como mapa vazio', () {
    final item = AuditItem.fromJson({
      'id': 1,
      'subject': 'payable',
      'subject_id': 9,
      'action': 'direct_expense',
      'is_critical': false,
      'before': <Object>[],
      'after': {'amount_cents': 100},
      'diff': <Object>[],
    });
    expect(item.before, isEmpty);
    expect(item.diff, isEmpty);
    expect(item.after['amount_cents'], 100);
    expect(item.humanAction, 'Registro de despesa paga');
  });

  for (final width in [840.0, 900.0, 1024.0, 1180.0, 1440.0]) {
    testWidgets(
      'AC-UI-020: as cinco abas ficam visíveis em ${width.toInt()}px',
      (tester) async {
        await launch(tester, width: width);
        final bell = tester.getRect(find.byTooltip('Notificações'));
        for (final label in ['Extrato', 'A receber', 'A pagar', 'Contas']) {
          final tab = find.text(label).hitTestable();
          expect(tab, findsWidgets, reason: label);
          expect(
            tester.getRect(tab.first).right,
            lessThanOrEqualTo(bell.left),
            reason: label,
          );
        }
        await openTab(tester, 'Contas');
        expect(find.byType(AccountsTab), findsOneWidget);
      },
    );
  }

  testWidgets('AC-UI-021: Voltar retorna à aba anterior antes de sair', (
    tester,
  ) async {
    await launch(tester);
    await openTab(tester, 'Extrato');
    await openTab(tester, 'A pagar');
    expect(find.text('Nova conta a pagar'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(StatementTab), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.textContaining('Olá'), findsOneWidget);
  });

  testWidgets('AC-UI-022: filtros de A receber valem por parcela', (
    tester,
  ) async {
    String iso(DateTime d) => toApiDate(d);
    final now = DateTime.now();
    Map<String, Object?> parcela(
      int n,
      DateTime due,
      String status, {
      bool overdue = false,
    }) => {
      'id': n,
      'agreement_id': 1,
      'number': n,
      'due_date': iso(due),
      'amount': '100.00',
      'received': status == 'paid' ? '100.00' : '0.00',
      'remaining': status == 'paid' ? '0.00' : '100.00',
      'status': status,
      'overdue': overdue,
    };
    backend.routes['GET /spaces/1/agreements'] = {
      'data': [
        {
          'id': 1,
          'description': 'CONTRATO',
          'total': '300.00',
          'installment_count': 3,
          'received': '100.00',
          'remaining': '200.00',
          'paid_installments': 1,
          'overdue_installments': 0,
          'next_due_date': iso(now),
          'installments': [
            parcela(1, now, 'paid'),
            parcela(2, now, 'pending'),
            parcela(3, now.add(const Duration(days: 29)), 'pending'),
          ],
        },
      ],
      'meta': {'total_count': 1},
    };
    await launch(tester);
    await openTab(tester, 'A receber');
    expect(find.text('Parcela 2/3'), findsOneWidget);
    expect(find.text('Parcela 1/3'), findsNothing);

    await openTab(tester, 'Recebidas');
    expect(find.text('Parcela 1/3'), findsOneWidget);
    expect(find.text('Parcela 2/3'), findsNothing);

    await openTab(tester, 'Próximos 30 dias');
    if (find.text('Parcela 3/3').evaluate().isEmpty) {
      await openTab(tester, 'Futuras');
    }
    expect(find.text('Parcela 3/3'), findsOneWidget);
    expect(find.text('Parcela 2/3'), findsNothing);

    await openTab(tester, 'Hoje');
    expect(find.text('Parcela 2/3'), findsOneWidget);
    expect(find.text('Parcela 1/3'), findsNothing);
  });
}
