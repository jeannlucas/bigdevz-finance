import 'package:bigdevz_finance/core/api_client.dart';
import 'package:bigdevz_finance/features/integrations/presentation/integrations_screen.dart';
import 'package:bigdevz_finance/features/integrations/presentation/pluggy_manage_screen.dart';
import 'package:bigdevz_finance/features/integrations/presentation/pluggy_wizard_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeApiClient extends ApiClient {
  _FakeApiClient() : super(baseUrl: 'http://127.0.0.1:8000/api');

  @override
  Future<Map<String, dynamic>> get(String path) async {
    if (path == '/pluggy/status') {
      return {
        'enabled': true,
        'allowed_for_user': true,
        'connection': {
          'id': 1,
          'label': 'Meu Pluggy',
          'is_active': true,
          'credentials_version': 1,
        },
        'items': [
          {
            'id': 10,
            'pluggy_item_id': 'item-test',
            'institution_name': 'Mercado Pago',
            'status': 'UPDATED',
            'is_consent_expired': false,
            'account_links': [],
          },
        ],
        'sync_logs': [
          {
            'id': 1,
            'status': 'success',
            'trigger': 'manual',
            'accounts_updated': 2,
            'transactions_imported': 628,
            'pending_count': 9,
            'review_count': 12,
          },
        ],
      };
    }
    return {};
  }
}

void main() {
  testWidgets('IntegrationsScreen exibe card Meu Pluggy e métricas', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: IntegrationsScreen(apiClient: _FakeApiClient(), activeSpaceId: 1),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Meu Pluggy'), findsOneWidget);
    expect(find.text('Configuração pendente'), findsOneWidget);
    expect(find.textContaining('Mercado Pago'), findsOneWidget);
    expect(find.textContaining('628 importadas'), findsOneWidget);
  });

  testWidgets('PluggyWizardScreen exibe etapas do assistente', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: PluggyWizardScreen(apiClient: _FakeApiClient(), activeSpaceId: 1),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Conectar Meu Pluggy'), findsOneWidget);
    expect(find.text('Conecte suas instituições financeiras'), findsOneWidget);
    expect(find.text('Acessar Meu Pluggy'), findsOneWidget);
    expect(find.text('Já tenho minhas credenciais'), findsOneWidget);
  });

  testWidgets(
    'PluggyManageScreen renderiza sem BoxConstraints infinitas com FilledButton global',
    (tester) async {
      final api = _FakeApiClient();
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            filledButtonTheme: FilledButtonThemeData(
              style: FilledButton.styleFrom(
                minimumSize: const Size(double.infinity, 44),
              ),
            ),
          ),
          home: PluggyManageScreen(
            apiClient: api,
            activeSpaceId: 1,
            activeSpaceLabel: 'Pessoal (PF)',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Gerenciar Meu Pluggy'), findsOneWidget);
      expect(find.text('Adicionar instituição'), findsOneWidget);
      expect(find.text('Retomar vinculação'), findsOneWidget);
    },
  );
}
