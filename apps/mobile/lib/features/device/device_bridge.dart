import 'device_bridge_stub.dart'
    if (dart.library.js_interop) 'device_bridge_web.dart'
    as impl;

/// Aparelho ativado no serviço de notificações do navegador.
typedef PushRegistration = ({String endpoint, String p256dh, String auth});

/// O que o aparelho permite: instalar o app e receber notificações.
abstract interface class DeviceBridge {
  factory DeviceBridge() => impl.createDeviceBridge();

  /// `ios`, `android` ou `desktop`.
  String get platform;

  /// Aberto pelo atalho, fora do navegador.
  bool get installed;

  /// O navegador oferece a instalação em um toque.
  bool get canInstall;
  Future<bool> install();

  bool get pushSupported;

  /// `default` (nunca perguntou), `granted` ou `denied`.
  String get permission;
  Future<PushRegistration?> currentRegistration();

  /// Pede a permissão e ativa. Nulo se a pessoa recusar.
  Future<PushRegistration?> subscribe(String publicKey);
  Future<void> unsubscribe();

  void listen({
    required void Function(String kind, int spaceId) onNotice,
    required void Function() onInstallChanged,
  });
}

/// Fora da web, ou em navegador sem suporte: nada é oferecido.
class UnsupportedDeviceBridge implements DeviceBridge {
  const UnsupportedDeviceBridge();

  @override
  String get platform => 'desktop';
  @override
  bool get installed => false;
  @override
  bool get canInstall => false;
  @override
  Future<bool> install() async => false;
  @override
  bool get pushSupported => false;
  @override
  String get permission => 'denied';
  @override
  Future<PushRegistration?> currentRegistration() async => null;
  @override
  Future<PushRegistration?> subscribe(String publicKey) async => null;
  @override
  Future<void> unsubscribe() async {}
  @override
  void listen({
    required void Function(String kind, int spaceId) onNotice,
    required void Function() onInstallChanged,
  }) {}
}
