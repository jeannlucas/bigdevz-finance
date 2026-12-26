import 'package:bigdevz_finance/bootstrap.dart';
import 'package:bigdevz_finance/core/dates.dart';
import 'package:bigdevz_finance/features/alerts/alert_row.dart';
import 'package:bigdevz_finance/features/auth/session_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import '../support/fake_backend.dart';

String _day(int offset) {
  final now = DateTime.now();
  return toApiDate(DateTime(now.year, now.month, now.day + offset));
}

Map<String, Object?> _alert(
  String key,
  String type,
  String name,
  int offset, {
  String? amount = '189.90',
}) => {
  'key': key,
  'target_id': 9,
  'type': type,
  'name': name,
  'title': 'Aviso: $name',
  'description': 'Restante: 189.90',
  'due_date': _day(offset),
  'amount': amount,
};

void main() {
  late FakeBackend backend;

  setUp(() {
    backend = FakeBackend();
    for (final id in [1, 2]) {
      for (final path in [
        'payables',
        'agreements',
        'statement',
        'accounts',
        'cards',
        'payable-recurrences',
        'categories',
      ]) {
        backend.routes['GET /spaces/$id/$path'] = {'data': <Object>[]};
      }
      backend.routes['GET /spaces/$id/alerts/badge'] = {
        'data': {'unread_active_count': 3},
      };
    }
  });

  Future<void> launch(WidgetTester tester, double width) async {
    tester.view.physicalSize = Size(width, 900);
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

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  const selector = ValueKey('space_selector');
  const launcher = ValueKey('launch_button');

  for (final width in [840.0, 1099.0, 1100.0, 1440.0]) {
    testWidgets(
      'AC-UI-025: menu lateral mostra todos os destinos com nome em ${width.toInt()}px',
      (tester) async {
        await launch(tester, width);
        for (final label in [
          'Início',
          'Extrato',
          'A receber',
          'A pagar',
          'Cartões',
          'Contas',
          'Previsão de saldo',
          'Conferir com o banco',
          'Configurações',
        ]) {
          expect(find.text(label).hitTestable(), findsWidgets, reason: label);
        }

        // Os destinos abrem ao lado do menu, que continua visível.
        await tap(tester, find.byKey(const ValueKey('menu_item_8')));
        expect(find.text('Aparência'), findsOneWidget);
        expect(find.byType(BackButton), findsNothing);
        expect(find.byKey(selector), findsOneWidget);
      },
    );
  }

  for (final width in [390.0, 1440.0]) {
    testWidgets(
      'AC-UI-026: seletor acompanha o texto e troca de espaço em ${width.toInt()}px',
      (tester) async {
        await launch(tester, width);
        // Ícone, etiqueta, seta e respiros somam menos de 100px além do nome.
        final name = find.descendant(
          of: find.byKey(selector),
          matching: find.text('Pessoal'),
        );
        expect(
          tester.getSize(find.byKey(selector)).width -
              tester.getSize(name).width,
          lessThan(100),
        );
        expect(
          find.descendant(of: find.byKey(selector), matching: find.text('PF')),
          findsOneWidget,
        );
        await tap(tester, find.byKey(selector));
        await tap(tester, find.byKey(const ValueKey('space_option_PJ')));
        expect(
          find.descendant(of: find.byKey(selector), matching: find.text('PJ')),
          findsOneWidget,
        );
        expect(find.text(r'R$ 5.000,00'), findsWidgets);
      },
    );

    testWidgets(
      'AC-UI-027: Lançar reúne os cinco lançamentos em ${width.toInt()}px',
      (tester) async {
        await launch(tester, width);
        await tap(tester, find.byKey(launcher));
        for (final title in [
          'Já paguei',
          'Já recebi',
          'Vou pagar',
          'Vou receber',
          'Transferir',
        ]) {
          expect(find.text(title), findsOneWidget, reason: title);
        }
        expect(find.text('Sai do saldo agora'), findsOneWidget);
        await tap(tester, find.text('Já paguei'));
        expect(find.text('Registrar Despesa Paga'), findsOneWidget);
      },
    );

    testWidgets(
      'AC-UI-029: avisos separados por prazo, com ação, em ${width.toInt()}px',
      (tester) async {
        backend.routes['GET /spaces/1/alerts'] = {
          'data': [
            _alert('a', 'payable_overdue', 'FINANCIAMENTO', -3),
            _alert('b', 'payable_due_today', 'LUZ', 0),
            _alert('c', 'awaiting_amount', 'AGUA', 4, amount: null),
          ],
          'meta': {'unread_active_count': 3, 'total_active_count': 3},
        };
        await launch(tester, width);
        await tap(tester, find.byTooltip('3 notificação(ões)'));

        // O Início, atrás do painel, mostra os mesmos avisos.
        Finder inPanel(String text) => find.descendant(
          of: find.byWidgetPredicate(
            (widget) => widget is AlertRow && widget.onDismiss != null,
          ),
          matching: find.text(text),
        );
        expect(find.text('Atrasadas (1)'), findsOneWidget);
        expect(find.text('Hoje (1)'), findsOneWidget);
        expect(find.text('Próximas (1)'), findsOneWidget);
        expect(inPanel('Venceu há 3 dias'), findsOneWidget);
        expect(inPanel('Vence hoje'), findsOneWidget);
        expect(inPanel('Informar valor'), findsOneWidget);
        expect(inPanel(r'R$ 189,90'), findsNWidgets(2));

        await tap(tester, find.text('Pagar').hitTestable().first);
        expect(find.text('Notificações e Vencimentos'), findsNothing);
        expect(
          backend.requests.any((r) => r.url.path.endsWith('/payables/9')),
          isTrue,
        );
      },
    );
  }

  testWidgets('AC-UI-029: avisos respeitam os valores ocultos', (tester) async {
    backend.routes['GET /spaces/1/alerts'] = {
      'data': [_alert('a', 'payable_overdue', 'FINANCIAMENTO', -3)],
      'meta': {'unread_active_count': 1, 'total_active_count': 1},
    };
    await launch(tester, 1440);
    await tap(tester, find.byKey(const ValueKey('user_menu')));
    await tap(tester, find.text('Ocultar valores'));
    await tap(tester, find.byTooltip('3 notificação(ões)'));
    expect(find.text('FINANCIAMENTO'), findsWidgets);
    expect(find.textContaining('189'), findsNothing);
  });

  testWidgets(
    'AC-UI-028: menu do avatar no celular leva ao que não cabe na barra',
    (tester) async {
      await launch(tester, 390);
      await tap(tester, find.byTooltip('Conta'));
      for (final label in [
        'Editar perfil',
        'Cartões',
        'Previsão de saldo',
        'Conferir com o banco',
        'Configurações',
        'Sair',
      ]) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      await tap(tester, find.text('Cartões'));
      expect(find.text('Cartões e recorrências'), findsOneWidget);
      expect(find.byType(BackButton), findsOneWidget);
    },
  );

  testWidgets(
    'AC-UI-025: contador não vê lançamento nem ferramentas restritas',
    (tester) async {
      backend.routes['GET /spaces'] = {
        'data': [
          {'id': 2, 'kind': 'PJ', 'name': 'Empresa', 'role': 'contador'},
        ],
      };
      await launch(tester, 1440);
      expect(find.byKey(launcher), findsNothing);
      expect(find.text('Previsão de saldo'), findsNothing);
      expect(find.text('Conferir com o banco'), findsNothing);
      expect(find.text('Extrato'), findsOneWidget);
    },
  );

  testWidgets('AC-UI-027: Extrato aberto se atualiza após um lançamento', (
    tester,
  ) async {
    await launch(tester, 1440);
    await tap(tester, find.byKey(const ValueKey('menu_item_1')));
    int loads() => backend.requests
        .where((r) => r.url.path.endsWith('/spaces/1/statement'))
        .length;
    final before = loads();
    tester
        .element(find.byKey(selector))
        .read<SessionController>()
        .dataChanged();
    await tester.pumpAndSettle();
    expect(loads(), before + 1);
  });

  testWidgets('AC-UI-028: tema escuro em um clique no menu do usuário', (
    tester,
  ) async {
    await launch(tester, 1440);
    await tap(tester, find.byKey(const ValueKey('user_menu')));
    await tap(tester, find.text('Tema escuro'));
    expect(
      Theme.of(tester.element(find.byKey(selector))).brightness,
      Brightness.dark,
    );
  });
}
