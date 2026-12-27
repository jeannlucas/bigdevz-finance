import 'package:bigdevz_finance/core/api_client.dart';
import 'package:bigdevz_finance/features/auth/auth_models.dart';
import 'package:bigdevz_finance/features/reconciliation/bank_check_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import '../support/fake_backend.dart';

void main() {
  late FakeBackend backend;
  setUp(() => backend = FakeBackend());

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      Provider(
        create: (_) =>
            ApiClient(baseUrl: 'http://api.test/api', client: backend.client)
              ..token = backend.validToken,
        child: const MaterialApp(
          home: Scaffold(
            body: BankCheckScreen(
              space: Space(id: 1, kind: 'PF', name: 'Pessoal'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final allowed in [true, false]) {
    testWidgets('sem banco conectado, liberado: $allowed', (tester) async {
      backend.routes['GET /pluggy/status'] = {
        'enabled': true,
        'allowed_for_user': allowed,
        'connected': false,
        'items': <Object>[],
      };
      await pump(tester);
      expect(
        find.text('Conectar banco'),
        allowed ? findsOneWidget : findsNothing,
      );
      expect(
        find.text('Conexão indisponível'),
        allowed ? findsNothing : findsOneWidget,
      );
    });
  }

  testWidgets('falha ao consultar oferece nova tentativa', (tester) async {
    await pump(tester);
    expect(find.text('Registro não encontrado.'), findsOneWidget);
    expect(find.text('Nenhum banco conectado'), findsNothing);
  });
}
