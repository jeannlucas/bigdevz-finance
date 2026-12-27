import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/api_client.dart';
import '../../core/token_storage.dart';
import 'auth_models.dart';
import 'auth_repository.dart';

enum SessionStatus { restoring, unreachable, signedOut, firstAccess, signedIn }

/// Sessão autenticada e espaço ativo. Trocar de espaço ou confirmar uma
/// gravação incrementa [dataVersion], e as telas recarregam da API.
class SessionController extends ChangeNotifier {
  SessionController({
    required this._api,
    required this._auth,
    required this._storage,
    this._beforeLogout,
    this.idleLimit,
    this._now = DateTime.now,
  }) {
    _api.onUnauthorized = _expire;
  }

  static const _tokenKey = 'auth_token';
  static const _spaceKey = 'active_space_id';
  static const _activityKey = 'last_activity';

  final ApiClient _api;
  final AuthRepository _auth;
  final SessionStorage _storage;

  /// Executado ainda com a sessão válida. Não deve falhar nem demorar.
  final Future<void> Function()? _beforeLogout;

  /// Tempo sem uso até sair. Nulo no app instalado, que fica conectado.
  final Duration? idleLimit;
  final DateTime Function() _now;

  DateTime? _lastActivity;
  DateTime? _savedActivity;
  DateTime? _lastPing;

  SessionStatus status = SessionStatus.restoring;
  AppUser? user;
  List<Space> spaces = const [];
  Space? activeSpace;
  int dataVersion = 0;
  String? message;

  Future<void> restore() async {
    status = SessionStatus.restoring;
    notifyListeners();
    final token = await _storage.read(_tokenKey);
    if (token == null) return _signOutLocally();
    _api.token = token;
    if (idleLimit case final limit?) {
      _lastActivity = null;
      await syncActivity();
      if (_lastActivity != null && idleFor >= limit) return expireIdle();
      touch(force: true);
    }
    try {
      user = await _auth.me();
      await _open();
    } on ApiException catch (error) {
      if (error.isUnauthorized) {
        return _signOutLocally(notice: 'Sua sessão expirou. Entre novamente.');
      }
      status = SessionStatus.unreachable;
      message = error.message;
    } catch (_) {
      // Resposta fora do contrato: não descarta o token, permite tentar de novo.
      status = SessionStatus.unreachable;
      message = 'Não foi possível abrir a sessão. Tente novamente.';
    }
    notifyListeners();
  }

  Future<void> login(String email, String password) async {
    final (token, loggedUser) = await _auth.login(
      email,
      password,
      persistent: idleLimit == null,
    );
    _api.token = token;
    await _storage.write(_tokenKey, token);
    user = loggedUser;
    touch(force: true);
    await _open();
    notifyListeners();
  }

  /// Com senha provisória, a API só libera os espaços depois da troca.
  Future<void> _open() async {
    if (user!.mustChangePassword) {
      status = SessionStatus.firstAccess;
    } else {
      await _loadSpaces();
      status = SessionStatus.signedIn;
    }
    message = null;
  }

  /// Primeiro acesso: troca a senha provisória e abre o app.
  Future<void> createPassword({
    required String password,
    required String confirmation,
  }) async {
    user = await _auth.createPassword(password, confirmation);
    await restore();
  }

  Future<void> requestPasswordLink(String email) =>
      _auth.requestPasswordLink(email);

  Future<void> resetPassword({
    required String email,
    required String token,
    required String password,
    required String confirmation,
  }) => _auth.resetPassword(
    email: email,
    token: token,
    password: password,
    confirmation: confirmation,
  );

  Future<void> updateProfile({required String name}) async {
    final updated = await _auth.updateProfile(name.trim());
    user = updated;
    notifyListeners();
  }

  Future<void> logout() async {
    await _beforeLogout?.call();
    try {
      await _auth.logout();
    } on ApiException {
      // O token local é descartado mesmo se a API estiver fora do ar.
    }
    await _signOutLocally();
  }

  Duration get idleFor =>
      _lastActivity == null ? Duration.zero : _now().difference(_lastActivity!);

  /// Registra uso. Grava no máximo a cada 15 s, para as outras abas verem, e
  /// avisa a API a cada 5 min, para o servidor não vencer a sessão em uso.
  void touch({bool force = false}) {
    if (idleLimit == null) return;
    final now = _now();
    _lastActivity = now;
    if (force ||
        _savedActivity == null ||
        now.difference(_savedActivity!) >= const Duration(seconds: 15)) {
      _savedActivity = now;
      unawaited(_storage.write(_activityKey, now.toUtc().toIso8601String()));
    }
    _lastPing ??= now;
    if (status == SessionStatus.signedIn &&
        now.difference(_lastPing!) >= const Duration(minutes: 5)) {
      _lastPing = now;
      unawaited(_auth.me().then<void>((_) {}, onError: (_) {}));
    }
  }

  /// Considera o uso feito em outra aba do mesmo navegador.
  Future<void> syncActivity() async {
    final saved = DateTime.tryParse(await _storage.read(_activityKey) ?? '');
    if (saved != null &&
        (_lastActivity == null || saved.isAfter(_lastActivity!))) {
      _lastActivity = saved;
    }
  }

  /// Sai por falta de uso. As notificações do aparelho continuam ativas.
  Future<void> expireIdle() async {
    final revoke = _auth.logout().then<void>((_) {}, onError: (_) {});
    await _signOutLocally(
      notice: 'Você saiu por falta de uso. Entre novamente.',
    );
    await revoke;
  }

  Future<void> selectSpace(Space space) async {
    if (space.id == activeSpace?.id) return;
    activeSpace = space;
    dataVersion++;
    notifyListeners();
    await _storage.write(_spaceKey, '${space.id}');
  }

  /// Chamado depois que a API confirma uma gravação.
  void dataChanged() {
    dataVersion++;
    notifyListeners();
  }

  /// Recarrega a lista de espaços e atualiza permissões do espaço ativo.
  Future<void> reloadSpaces() async {
    final currentId = activeSpace?.id;
    spaces = await _auth.spaces();
    activeSpace =
        spaces.where((space) => space.id == currentId).firstOrNull ??
        spaces.where((space) => space.isPf).firstOrNull ??
        spaces.firstOrNull;
    dataVersion++;
    notifyListeners();
  }

  Future<void> _loadSpaces() async {
    spaces = await _auth.spaces();
    final saved = int.tryParse(await _storage.read(_spaceKey) ?? '');
    activeSpace =
        spaces.where((space) => space.id == saved).firstOrNull ??
        spaces.where((space) => space.isPf).firstOrNull ??
        spaces.firstOrNull;
    dataVersion++;
  }

  void _expire() {
    if (status == SessionStatus.signedIn ||
        status == SessionStatus.firstAccess) {
      _signOutLocally(notice: 'Sua sessão expirou. Entre novamente.');
    }
  }

  Future<void> _signOutLocally({String? notice}) async {
    _api.token = null;
    user = null;
    spaces = const [];
    activeSpace = null;
    dataVersion++;
    status = SessionStatus.signedOut;
    message = notice;
    notifyListeners();
    await _storage.delete(_tokenKey);
    _lastActivity = _savedActivity = _lastPing = null;
    if (idleLimit != null) await _storage.delete(_activityKey);
  }
}
