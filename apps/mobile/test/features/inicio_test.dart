import 'package:bigdevz_finance/core/dates.dart';
import 'package:bigdevz_finance/core/money.dart';
import 'package:bigdevz_finance/features/accounts/account.dart';
import 'package:bigdevz_finance/features/alerts/alerts_repository.dart';
import 'package:bigdevz_finance/features/summary/balance_projection_chart.dart';
import 'package:bigdevz_finance/features/summary/summary.dart';
import 'package:bigdevz_finance/features/summary/summary_cards.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

String _day(int offset) {
  final now = DateTime.now();
  return toApiDate(DateTime(now.year, now.month, now.day + offset));
}

AlertItem _alert(String name, int offset, {String type = 'payable_overdue'}) =>
    AlertItem(
      key: name,
      targetId: 1,
      type: type,
      title: name,
      description: '',
      name: name,
      dueDate: _day(offset),
      amount: const Money(18990),
    );

Account _account(int id, String name, int cents) => Account(
  id: id,
  name: name,
  openingBalance: Money.zero,
  openingBalanceDate: '2026-01-01',
  balance: Money(cents),
);

void main() {
  Future<void> show(WidgetTester tester, Widget child, {double width = 800}) {
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    return tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Align(alignment: Alignment.topLeft, child: child),
          ),
        ),
      ),
    );
  }

  test('AC-FIN-042 a 044: lê previsão, meses e categorias do mês da API', () {
    final summary = SpaceSummary.fromJson({
      'balance': '100.00',
      'receivable_remaining': '0.00',
      'received_total': '0.00',
      'accounts_count': 1,
      'agreements_count': 0,
      'overdue_installments': 0,
      'projection': [
        {'date': '2026-06-15', 'balance': '-200.00'},
      ],
      'monthly': [
        {
          'month': '2026-06',
          'inflow': '500.00',
          'outflow': '160.00',
          'net': '340.00',
        },
      ],
      'categories_summary': {
        'expenses': [
          {'id': 1, 'name': 'Todas', 'total': '900.00', 'total_cents': 90000},
        ],
        'incomes': <Object>[],
      },
      'month_categories_summary': {
        'expenses': [
          {'id': 1, 'name': 'Casa', 'total': '80.00', 'total_cents': 8000},
        ],
        'incomes': <Object>[],
      },
    });

    expect(summary.projection.single.balance.cents, -20000);
    expect(summary.monthly.single.net.cents, 34000);
    expect(summary.categories.expenses.single.name, 'Casa');
  });

  group('AC-UI-030: previsão do saldo', () {
    final points = [
      for (var i = 0; i <= 30; i++)
        ProjectionPoint(date: _day(i), balance: Money(i < 10 ? 10000 : -5000)),
    ];

    testWidgets('mostra o valor do dia sob o mouse e o esconde ao sair', (
      tester,
    ) async {
      await show(
        tester,
        SizedBox(
          width: 600,
          child: BalanceProjectionChart(
            current: const Money(10000),
            points: points,
            obscure: false,
          ),
        ),
      );
      expect(find.textContaining('no fim de'), findsNothing);

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: const Offset(700, 700));
      await mouse.moveTo(const Offset(599, 40));
      await tester.pump();
      expect(find.text('no fim de ${formatDayMonth(_day(30))}'), findsOne);
      expect(find.text(const Money(-5000).brl), findsOne);

      await mouse.moveTo(const Offset(700, 700));
      await tester.pump();
      expect(find.textContaining('no fim de'), findsNothing);
    });

    testWidgets('não revela valores ocultos, nem ao leitor de tela', (
      tester,
    ) async {
      await show(
        tester,
        SizedBox(
          width: 600,
          child: BalanceProjectionChart(
            current: const Money(10000),
            points: points,
            obscure: true,
          ),
        ),
      );
      await tester.tapAt(const Offset(300, 40));
      await tester.pump();
      expect(find.text(r'R$ ••••••••'), findsOne);
      expect(find.bySemanticsLabel(RegExp('Valores ocultos')), findsOne);
      expect(find.bySemanticsLabel(RegExp(r'R\$')), findsNothing);
    });
  });

  group('AC-UI-031: Precisa da sua atenção', () {
    Widget card(List<AlertItem> alerts, {int overdue = 0}) => AttentionCard(
      alerts: alerts,
      overdueCount: overdue,
      obscure: false,
      onResolve: (_) {},
      onOpenAll: () {},
    );

    testWidgets('traz os mais atrasados primeiro, até 4, e o total', (
      tester,
    ) async {
      await show(
        tester,
        card([
          _alert('DAQUI A 20', 20),
          _alert('HOJE', 0),
          _alert('AMANHÃ', 1),
          _alert('ATRASADA', -3),
          _alert('RECEBER', -5, type: 'installment_overdue'),
          _alert('EM 5 DIAS', 5),
        ]),
      );
      expect(find.text('Ver todos (6)'), findsOne);
      expect(find.text('Receber'), findsOne);
      expect(find.text('Pagar'), findsNWidgets(3));
      expect(find.text('EM 5 DIAS'), findsNothing);
      expect(find.text('DAQUI A 20'), findsNothing);
      expect(
        tester.getTopLeft(find.text('RECEBER')).dy,
        lessThan(tester.getTopLeft(find.text('ATRASADA')).dy),
      );
    });

    testWidgets('só diz que está em dia quando não há conta vencida', (
      tester,
    ) async {
      await show(tester, card(const []));
      expect(find.textContaining('Tudo em dia'), findsOne);

      await show(tester, card(const [], overdue: 2));
      expect(find.textContaining('Tudo em dia'), findsNothing);
      expect(find.textContaining('2 contas vencidas'), findsOne);
    });
  });

  testWidgets('AC-UI-032: resultado do mês com o detalhe de cada mês', (
    tester,
  ) async {
    MonthResult month(String name, int inflow, int outflow) => MonthResult(
      month: name,
      inflow: Money(inflow),
      outflow: Money(outflow),
      net: Money(inflow - outflow),
    );
    await show(
      tester,
      MonthResultCard(
        months: [
          month('2026-05', 10000, 40000),
          month('2026-06', 50000, 16000),
        ],
        obscure: false,
        onOpenStatement: () {},
      ),
      width: 375,
    );
    expect(find.text('Resultado de junho'), findsOne);
    expect(find.text(r'+ R$ 340,00'), findsOne);

    await tester.tap(find.text('mai'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.textContaining(r'Sobrou -R$ 300,00'), findsOne);
    await tester.pumpAndSettle(const Duration(seconds: 2));
  });

  testWidgets('AC-UI-033: contas negativas aparecem mesmo com a lista cheia', (
    tester,
  ) async {
    await show(
      tester,
      AccountsBalanceCard(
        accounts: [
          for (var i = 1; i <= 7; i++) _account(i, 'Conta $i', i * 1000),
          _account(8, 'Carteira', -72867),
        ],
        accountsCount: 8,
        obscure: false,
        onOpen: () {},
      ),
      width: 375,
    );
    expect(find.text('CARTEIRA'), findsOne);
    expect(find.text('CONTA 7'), findsOne);
    expect(find.text('CONTA 1'), findsNothing);
    expect(find.text('e mais 3 contas'), findsOne);
    expect(tester.takeException(), isNull);
  });
}
