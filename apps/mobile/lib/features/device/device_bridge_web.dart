import 'dart:convert';
import 'dart:js_interop';

import 'device_bridge.dart';

@JS('financeDevice')
external _FinanceDevice? get _device;

/// Implementado em `web/finance_device.js`.
extension type _FinanceDevice(JSObject _) implements JSObject {
  external String get platform;
  external bool get installed;
  external bool get canInstall;
  external JSPromise<JSBoolean> install();
  external bool get pushSupported;
  external String get permission;
  external JSPromise<JSString> currentSubscription();
  external JSPromise<JSString> subscribe(String publicKey);
  external JSPromise<JSAny?> unsubscribe();
  external void listen(JSFunction notice, JSFunction install);
}

DeviceBridge createDeviceBridge() {
  final device = _device;
  return device == null
      ? const UnsupportedDeviceBridge()
      : _WebDeviceBridge(device);
}

class _WebDeviceBridge implements DeviceBridge {
  const _WebDeviceBridge(this._device);

  final _FinanceDevice _device;

  @override
  String get platform => _device.platform;
  @override
  bool get installed => _device.installed;
  @override
  bool get canInstall => _device.canInstall;
  @override
  Future<bool> install() async => (await _device.install().toDart).toDart;
  @override
  bool get pushSupported => _device.pushSupported;
  @override
  String get permission => _device.permission;

  @override
  Future<PushRegistration?> currentRegistration() async =>
      _parse((await _device.currentSubscription().toDart).toDart);

  @override
  Future<PushRegistration?> subscribe(String publicKey) async =>
      _parse((await _device.subscribe(publicKey).toDart).toDart);

  @override
  Future<void> unsubscribe() async => _device.unsubscribe().toDart;

  @override
  void listen({
    required void Function(String kind, int spaceId) onNotice,
    required void Function() onInstallChanged,
  }) => _device.listen(
    ((String kind, int spaceId) => onNotice(kind, spaceId)).toJS,
    (() => onInstallChanged()).toJS,
  );

  static PushRegistration? _parse(String json) {
    if (json.isEmpty) return null;
    final data = jsonDecode(json) as Map<String, dynamic>;
    return (
      endpoint: data['endpoint'] as String,
      p256dh: data['p256dh'] as String,
      auth: data['auth'] as String,
    );
  }
}
