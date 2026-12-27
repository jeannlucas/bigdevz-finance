import 'package:flutter/foundation.dart';

import '../../core/api_client.dart';
import '../../core/token_storage.dart';
import 'device_bridge.dart';

/// Avisos que a pessoa pode ligar ou desligar.
enum PushKind { due, bank, connection }

/// Instalação do app e notificações neste aparelho.
class DeviceController extends ChangeNotifier {
  DeviceController({
    required this._api,
    required this._storage,
    required this._bridge,
  });

  static const _ownerKey = 'push_owner';
  static const _installInviteKey = 'install_invite_seen';
  static const _pushInviteKey = 'push_invite_seen';

  final ApiClient _api;
  final SessionStorage _storage;
  final DeviceBridge _bridge;

  String? _publicKey;
  int? _userId;
  bool enabled = false;
  bool busy = false;
  String? error;
  Map<PushKind, bool> choices = {
    for (final kind in PushKind.values) kind: true,
  };

  /// Notificação tocada, à espera de a tela abrir.
  ({String kind, int spaceId})? _notice;

  bool get isIos => _bridge.platform == 'ios';
  bool get isAndroid => _bridge.platform == 'android';
  bool get isMobile => isIos || isAndroid;
  bool get installed => _bridge.installed;
  bool get canInstall => _bridge.canInstall;
  bool get pushSupported => _bridge.pushSupported;
  bool get blocked => pushSupported && _bridge.permission == 'denied';

  void listen() => _bridge.listen(
    onNotice: (kind, spaceId) {
      _notice = (kind: kind, spaceId: spaceId);
      notifyListeners();
    },
    onInstallChanged: notifyListeners,
  );

  ({String kind, int spaceId})? takeNotice() {
    final notice = _notice;
    _notice = null;
    return notice;
  }

  /// Ao entrar: carrega as escolhas e religa o aparelho se for da mesma pessoa.
  Future<void> refresh(int userId) async {
    _userId = userId;
    enabled = false;
    if (!pushSupported) return;
    try {
      final data = (await _api.get('/push'))['data'] as Map<String, dynamic>;
      _publicKey = data['public_key'] as String;
      _readChoices(data['preferences'] as Map<String, dynamic>);
      final registration = _bridge.permission == 'granted'
          ? await _bridge.currentRegistration()
          : null;
      if (registration != null && await _storage.read(_ownerKey) == '$userId') {
        await _register(registration);
        enabled = true;
      }
    } catch (_) {
      // Sem conexão: a tela de configurações tenta de novo ao ativar.
    }
    notifyListeners();
  }

  Future<bool> enable() => _run(() async {
    // A chave já está carregada: o iPhone exige o pedido logo após o toque.
    final key =
        _publicKey ??
        ((await _api.get('/push'))['data']
                as Map<String, dynamic>)['public_key']
            as String;
    _publicKey = key;
    final registration = await _bridge.subscribe(key);
    if (registration == null) {
      error = blocked
          ? 'As notificações estão bloqueadas. Libere nas configurações do aparelho.'
          : 'As notificações não foram ativadas.';
      return;
    }
    await _register(registration);
    await _storage.write(_ownerKey, '$_userId');
    enabled = true;
  }, 'Não foi possível ativar as notificações. Tente novamente.');

  Future<bool> disable() => _run(() async {
    await _unregister();
    await _bridge.unsubscribe();
    await _storage.delete(_ownerKey);
    enabled = false;
  }, 'Não foi possível desativar. Tente novamente.');

  Future<bool> choose(PushKind kind, bool value) => _run(() async {
    final response = await _api.patch('/push/preferences', {kind.name: value});
    _readChoices(response['data'] as Map<String, dynamic>);
  }, 'Não foi possível salvar. Tente novamente.');

  Future<bool> sendTest() => _run(
    () => _api.post('/push/test', {}),
    'Não foi possível enviar o teste.',
  );

  /// Ao sair da conta o aparelho para de receber; volta se a mesma pessoa entrar.
  Future<void> detach() async {
    enabled = false;
    try {
      await _unregister();
    } catch (_) {
      // Sair da conta não pode depender disso.
    }
  }

  Future<bool> install() => _bridge.install();

  /// Convite de instalação: só no celular, no navegador e uma única vez.
  /// No Android, só quando o navegador instala em um toque.
  Future<bool> shouldInviteInstall() async =>
      !installed &&
      (isIos || (isAndroid && canInstall)) &&
      await _storage.read(_installInviteKey) == null;

  Future<void> installInviteSeen() => _storage.write(_installInviteKey, '1');

  /// Convite de notificações: só no app já instalado no celular.
  Future<bool> shouldInvitePush() async =>
      installed &&
      isMobile &&
      pushSupported &&
      !enabled &&
      _publicKey != null &&
      _bridge.permission == 'default' &&
      await _storage.read(_pushInviteKey) == null;

  Future<void> pushInviteSeen() => _storage.write(_pushInviteKey, '1');

  Future<void> _register(PushRegistration registration) =>
      _api.post('/push/subscriptions', {
        'endpoint': registration.endpoint,
        'p256dh': registration.p256dh,
        'auth': registration.auth,
      });

  Future<void> _unregister() async {
    final registration = await _bridge.currentRegistration();
    if (registration == null) return;
    await _api.post('/push/unsubscribe', {'endpoint': registration.endpoint});
  }

  void _readChoices(Map<String, dynamic> data) => choices = {
    for (final kind in PushKind.values) kind: data[kind.name] as bool? ?? true,
  };

  Future<bool> _run(Future<void> Function() action, String fallback) async {
    if (busy) return false;
    busy = true;
    error = null;
    notifyListeners();
    try {
      await action();
    } on ApiException catch (failure) {
      error = failure.message;
    } catch (_) {
      error = fallback;
    }
    busy = false;
    notifyListeners();
    return error == null;
  }
}
