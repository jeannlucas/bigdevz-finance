import 'package:bigdevz_finance/bootstrap.dart';
import 'package:bigdevz_finance/features/auth/login_screen.dart';
import 'package:bigdevz_finance/features/home/home_shell.dart';
import 'package:bigdevz_finance/features/settings/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_backend.dart';

void main() {
  late FakeBackend backend;
  late MemorySessionStorage storage;
  late DateTime now;

  setUp(() {
    backend = FakeBackend();
    now = DateTime.utc(2026, 12, 26, 12);
    storage = MemorySessionStorage()..values['auth_token'] = backend.validToken;
  });

  Future<void> pump(WidgetTester tester, {bool browser = true}) async {
    await tester.pumpWidget(
      buildApp(
        baseUrl: 'http://api.test/api',
        storage: storage,
        client: backend.client,
        idleLimit: browser ? const Duration(minutes: 30) : null,
        now: () => now,
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> wait(WidgetTester tester, Duration time) async {
    now = now.add(time);
    await tester.pump(time);
    await tester.pump();
  }

  bool revoked() =>
      backend.requests.any((r) => r.url.path.endsWith('/auth/logout'));

  testWidgets('avisa um minuto antes e sai de qualquer tela', (tester) async {
    await pump(tester);
    Navigator.of(tester.element(find.byType(HomeShell)))
        .push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen()));
    await tester.pumpAndSettle();

    await wait(tester, const Duration(minutes: 28));
    expect(find.text('Você ainda está aí?'), findsNothing);
    await wait(tester, const Duration(minutes: 1));
    expect(find.text('Você ainda está aí?'), findsOneWidget);
    await wait(tester, const Duration(minutes: 1));
    await tester.pumpAndSettle();

    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.byType(SettingsScreen), findsNothing);
    expect(find.textContaining('Você saiu por falta de uso'), findsOneWidget);
    expect(revoked(), isTrue);
    expect(storage.values['auth_token'], isNull);
  });

  testWidgets('continuar conectado recomeça a contagem', (tester) async {
    await pump(tester);
    await wait(tester, const Duration(minutes: 29, seconds: 10));
    await tester.tap(find.text('Continuar conectado'));
    await tester.pump();
    expect(find.text('Você ainda está aí?'), findsNothing);
    await wait(tester, const Duration(minutes: 28));
    expect(find.byType(HomeShell), findsOneWidget);
    expect(find.text('Você ainda está aí?'), findsNothing);
  });

  testWidgets('uso e outra aba aberta mantêm a sessão', (tester) async {
    await pump(tester);
    await wait(tester, const Duration(minutes: 20));
    await tester.tapAt(const Offset(5, 5));
    await wait(tester, const Duration(minutes: 20));
    expect(find.text('Você ainda está aí?'), findsNothing);

    storage.values['last_activity'] = now.toIso8601String();
    await wait(tester, const Duration(minutes: 20));
    expect(find.text('Você ainda está aí?'), findsNothing);
    expect(find.byType(HomeShell), findsOneWidget);
  });

  testWidgets('reabrir depois do prazo pede login', (tester) async {
    storage.values['last_activity'] = now
        .subtract(const Duration(minutes: 31))
        .toIso8601String();
    await pump(tester);
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(revoked(), isTrue);
  });

  testWidgets('app instalado continua conectado', (tester) async {
    await pump(tester, browser: false);
    await wait(tester, const Duration(hours: 5));
    expect(find.byType(HomeShell), findsOneWidget);
    expect(storage.values, isNot(contains('last_activity')));
  });
}
