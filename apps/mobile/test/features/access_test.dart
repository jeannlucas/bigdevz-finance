import 'dart:convert';

import 'package:bigdevz_finance/bootstrap.dart';
import 'package:bigdevz_finance/core/api_client.dart';
import 'package:bigdevz_finance/features/access/access_repository.dart';
import 'package:bigdevz_finance/features/access/access_screen.dart';
import 'package:bigdevz_finance/features/home/home_shell.dart';
import 'package:bigdevz_finance/features/settings/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_backend.dart';

Map<String, Object?> _person({
  int id = 2,
  bool owner = false,
  bool pending = true,
  String? login,
}) => {
  'id': id,
  'name': owner ? 'Pessoa Teste' : 'Amigo',
  'email': owner ? 'teste@example.com' : 'amigo+1@example.com',
  'is_owner': owner,
  'pending': pending,
  'password_expires_at': pending ? '2099-01-02T12:00:00Z' : null,
  'last_login_at': login,
  'last_seen_at': login,
};

void main() {
  late FakeBackend backend;
  late MemorySessionStorage storage;

  setUp(() {
    backend = FakeBackend();
    storage = MemorySessionStorage()..values['auth_token'] = backend.validToken;
  });

  void me({bool owner = false, bool temporary = false}) =>
      backend.routes['GET /me'] = {
        'data': {
          'id': 1,
          'name': 'Pessoa Teste',
          'email': 'teste@example.com',
          'is_owner': owner,
          'must_change_password': temporary,
        },
      };

  Future<void> pump(WidgetTester tester, {String? inviteEmail}) async {
    await tester.binding.setSurfaceSize(const Size(1280, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      buildApp(
        baseUrl: 'http://api.test/api',
        storage: storage,
        client: backend.client,
        inviteEmail: inviteEmail,
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, Widget screen) async {
    Navigator.of(tester.element(find.byType(HomeShell)))
        .push(MaterialPageRoute<void>(builder: (_) => screen));
    await tester.pumpAndSettle();
  }

  for (final owner in [true, false]) {
    testWidgets('área de acesso aparece só para o dono: $owner', (
      tester,
    ) async {
      me(owner: owner);
      await pump(tester);
      await open(tester, const SettingsScreen());
      expect(
        find.text('Pessoas com acesso'),
        owner ? findsOneWidget : findsNothing,
      );
    });
  }

  testWidgets('dono libera o acesso e copia o convite', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    me(owner: true);
    backend.routes['GET /access/users'] = {
      'data': [
        _person(
          id: 1,
          owner: true,
          pending: false,
          login: '2026-12-26T12:00:00Z',
        ),
        _person(),
      ],
    };
    backend.overrides['POST /access/users'] = (_) => FakeBackend.json({
      'data': _person(),
      'temporary_password': 'abcd-efgh-2345',
    }, 201);
    await pump(tester);
    await open(tester, const AccessScreen());

    expect(find.text('Pessoa Teste (você)'), findsOneWidget);
    expect(find.textContaining('Último uso: '), findsOneWidget);
    expect(find.text('Ainda não entrou'), findsOneWidget);
    expect(find.text('Gerar nova senha'), findsOneWidget);

    await tester.tap(find.text('Liberar acesso'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Nome'), 'Amigo');
    await tester.enterText(
      find.widgetWithText(TextFormField, 'E-mail'),
      'amigo+1@example.com',
    );
    await tester.tap(find.text('Gerar senha e link'));
    await tester.pumpAndSettle();

    final sent = backend.requests.lastWhere((r) => r.method == 'POST');
    expect(jsonDecode(sent.body), {
      'name': 'Amigo',
      'email': 'amigo+1@example.com',
    });
    expect(find.text('abcd-efgh-2345'), findsOneWidget);
    await tester.tap(find.text('Copiar convite'));
    await tester.pumpAndSettle();
    expect(find.text('Convite copiado.'), findsOneWidget);
    expect(copied, contains('Senha provisória: abcd-efgh-2345'));
    expect(copied, contains('#entrar?email=amigo%2B1%40example.com'));
  });

  test('link leva o e-mail e nunca a senha', () {
    final repository = AccessRepository(
      ApiClient(baseUrl: 'https://finance.test/api', client: backend.client),
    );
    final link = Uri.parse(
      repository.inviteLink('a+b@x.com', page: Uri.parse('file:///app')),
    );
    expect(link.origin, 'https://finance.test');
    expect(link.query, isEmpty);
    expect(Uri.splitQueryString(link.fragment.split('?').last), {
      'email': 'a+b@x.com',
    });
  });

  testWidgets('convite abre o login com o e-mail preenchido', (tester) async {
    storage.values.clear();
    await pump(tester, inviteEmail: 'amigo@example.com');
    expect(find.text('amigo@example.com'), findsOneWidget);
  });

  testWidgets('primeiro acesso cria a senha antes de abrir o app', (
    tester,
  ) async {
    me(temporary: true);
    backend.overrides['POST /me/password'] = (_) {
      me();
      return FakeBackend.json(backend.routes['GET /me']!);
    };
    await pump(tester);
    expect(find.text('Crie sua senha'), findsOneWidget);
    expect(find.byType(HomeShell), findsNothing);
    expect(
      backend.requests.any((r) => r.url.path.endsWith('/spaces')),
      isFalse,
    );

    final password = find.widgetWithText(TextFormField, 'Nova senha');
    final confirmation = find.widgetWithText(
      TextFormField,
      'Confirme a nova senha',
    );
    await tester.enterText(password, 'senha ficticia');
    await tester.enterText(confirmation, 'diferente');
    await tester.tap(find.text('Criar senha e entrar'));
    await tester.pumpAndSettle();
    expect(find.text('As senhas precisam ser iguais.'), findsOneWidget);

    await tester.enterText(confirmation, 'senha ficticia');
    await tester.tap(find.text('Criar senha e entrar'));
    await tester.pumpAndSettle();
    expect(find.byType(HomeShell), findsOneWidget);
  });
}
