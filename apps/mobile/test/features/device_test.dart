import 'dart:convert';

import 'package:bigdevz_finance/bootstrap.dart';
import 'package:bigdevz_finance/features/device/device_bridge.dart';
import 'package:bigdevz_finance/features/settings/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_backend.dart';

class _FakeDevice implements DeviceBridge {
  @override
  String platform = 'android';
  @override
  bool installed = false;
  @override
  bool canInstall = false;
  @override
  bool pushSupported = true;
  @override
  String permission = 'default';

  PushRegistration? registration;
  int installs = 0;
  late void Function(String kind, int spaceId) notice;
  late void Function() installChanged;

  @override
  Future<bool> install() async {
    installs++;
    return true;
  }

  @override
  Future<PushRegistration?> currentRegistration() async => registration;

  @override
  Future<PushRegistration?> subscribe(String publicKey) async {
    if (permission == 'denied') return null;
    permission = 'granted';
    return registration = (
      endpoint: 'https://fcm.googleapis.com/x',
      p256dh: publicKey,
      auth: 'segredo',
    );
  }

  @override
  Future<void> unsubscribe() async => registration = null;

  @override
  void listen({
    required void Function(String kind, int spaceId) onNotice,
    required void Function() onInstallChanged,
  }) {
    notice = onNotice;
    installChanged = onInstallChanged;
  }
}

void main() {
  late FakeBackend backend;
  late MemorySessionStorage storage;
  late _FakeDevice device;

  setUp(() {
    backend = FakeBackend();
    storage = MemorySessionStorage()..values['auth_token'] = backend.validToken;
    device = _FakeDevice();
    const choices = {'due': true, 'bank': true, 'connection': true};
    backend.routes.addAll({
      'GET /push': {
        'data': {'public_key': 'chave', 'preferences': choices},
      },
      'POST /push/subscriptions': <String, Object?>{},
      'POST /push/unsubscribe': <String, Object?>{},
      'PATCH /push/preferences': {
        'data': {...choices, 'bank': false},
      },
      for (final id in [1, 2])
        'GET /spaces/$id/alerts': {
          'data': [
            {
              'key': 'bank_to_check:9',
              'target_id': 9,
              'type': 'bank_to_check',
              'name': '3 movimentos do banco para conferir',
              'title': '3 movimentos do banco para conferir',
              'description': 'Confira para o saldo bater.',
            },
            {
              'key': 'payable:1',
              'target_id': 1,
              'type': 'payable_overdue',
              'name': 'LUZ',
              'title': 'LUZ',
              'description': 'Venceu',
              'due_date': '2026-03-05',
              'amount': '10.00',
            },
          ],
          'meta': {'unread_active_count': 2, 'total_active_count': 2},
        },
      'POST /spaces/2/alerts/read-all': {
        'data': {'read': 2},
      },
    });
  });

  Future<void> launch(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      buildApp(
        baseUrl: 'http://api.test/api',
        storage: storage,
        client: backend.client,
        device: device,
      ),
    );
    await tester.pumpAndSettle();
  }

  int calls(String method, String path) => backend.requests
      .where((r) => r.method == method && r.url.path == '/api$path')
      .length;

  testWidgets('no Android, um toque instala e o convite não volta', (
    tester,
  ) async {
    await launch(tester);
    expect(find.text('Adicionar agora'), findsNothing);

    // O navegador só libera a instalação depois de a tela abrir.
    device.canInstall = true;
    device.installChanged();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Adicionar agora'));
    await tester.pumpAndSettle();
    expect(device.installs, 1);

    device.installChanged();
    await tester.pumpAndSettle();
    expect(find.text('Adicionar agora'), findsNothing);
  });

  testWidgets('no iPhone, mostra onde tocar', (tester) async {
    device
      ..platform = 'ios'
      ..pushSupported = false;
    await launch(tester);
    expect(find.textContaining('Adicionar à Tela de Início'), findsOneWidget);
    await tester.tap(find.text('Entendi'));
    await tester.pumpAndSettle();
    expect(storage.values['install_invite_seen'], '1');
  });

  testWidgets('no computador ou já instalado, não convida a instalar', (
    tester,
  ) async {
    device
      ..platform = 'desktop'
      ..canInstall = true;
    await launch(tester);
    expect(find.byType(BottomSheet), findsNothing);
  });

  testWidgets('app instalado convida e ativa as notificações', (tester) async {
    device.installed = true;
    await launch(tester);
    await tester.tap(find.text('Ativar notificações'));
    await tester.pumpAndSettle();

    final request = backend.requests.lastWhere(
      (r) => r.url.path == '/api/push/subscriptions',
    );
    expect(jsonDecode(request.body), {
      'endpoint': 'https://fcm.googleapis.com/x',
      'p256dh': 'chave',
      'auth': 'segredo',
    });
    expect(storage.values['push_owner'], '1');
  });

  testWidgets('permissão negada explica o que fazer', (tester) async {
    device.installed = true;
    await launch(tester);
    device.permission = 'denied';
    await tester.tap(find.text('Ativar notificações'));
    await tester.pumpAndSettle();
    expect(find.textContaining('estão bloqueadas'), findsOneWidget);
    expect(calls('POST', '/push/subscriptions'), 0);
  });

  testWidgets('aparelho de outra pessoa não é religado ao entrar', (
    tester,
  ) async {
    device
      ..permission = 'granted'
      ..registration = (endpoint: 'https://x', p256dh: 'p', auth: 'a');
    storage.values['push_owner'] = '99';
    await launch(tester);
    expect(calls('POST', '/push/subscriptions'), 0);
  });

  testWidgets('tocar no aviso de contas abre o sininho no espaço certo', (
    tester,
  ) async {
    device.platform = 'desktop';
    await launch(tester);
    device.notice('due', 2);
    await tester.pumpAndSettle();

    expect(find.text('Notificações e Vencimentos'), findsOneWidget);
    expect(find.text('Banco (1)'), findsOneWidget);
    expect(storage.values['active_space_id'], '2');

    await tester.tap(find.text('Marcar todas como lidas'));
    await tester.pumpAndSettle();
    expect(calls('POST', '/spaces/2/alerts/read-all'), 1);
    expect(find.text('Lida'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('configurações ligam, escolhem e desligam', (tester) async {
    device.platform = 'desktop';
    await launch(tester);
    final context = tester.element(find.byType(NavigationBar));
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen()));
    await tester.pumpAndSettle();

    final toggle = find.text('Receber neste aparelho');
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Movimentos do banco'));
    await tester.tap(find.text('Movimentos do banco'));
    await tester.pumpAndSettle();
    expect(calls('PATCH', '/push/preferences'), 1);

    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(calls('POST', '/push/unsubscribe'), 1);
    expect(device.registration, isNull);
    expect(find.text('Movimentos do banco'), findsNothing);
  });
}
