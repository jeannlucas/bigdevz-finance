import '../../core/api_client.dart';

/// Pessoa com acesso ao Finance. Só dados de acesso, nunca financeiros.
class AccessUser {
  const AccessUser({
    required this.id,
    required this.name,
    required this.email,
    required this.isOwner,
    required this.pending,
    this.passwordExpiresAt,
    this.lastLoginAt,
    this.lastSeenAt,
  });

  factory AccessUser.fromJson(Map<String, dynamic> json) => AccessUser(
    id: json['id'] as int,
    name: json['name'] as String,
    email: json['email'] as String,
    isOwner: json['is_owner'] == true,
    pending: json['pending'] == true,
    passwordExpiresAt: _date(json['password_expires_at']),
    lastLoginAt: _date(json['last_login_at']),
    lastSeenAt: _date(json['last_seen_at']),
  );

  static DateTime? _date(Object? value) =>
      value is String ? DateTime.parse(value) : null;

  final int id;
  final String name;
  final String email;
  final bool isOwner;

  /// Ainda não criou a própria senha.
  final bool pending;
  final DateTime? passwordExpiresAt;
  final DateTime? lastLoginAt;
  final DateTime? lastSeenAt;

  bool get expired =>
      pending && (passwordExpiresAt?.isBefore(DateTime.now()) ?? false);
}

class AccessRepository {
  const AccessRepository(this._api);

  final ApiClient _api;

  Future<List<AccessUser>> list() async =>
      ((await _api.get('/access/users'))['data'] as List)
          .map((item) => AccessUser.fromJson(item as Map<String, dynamic>))
          .toList();

  Future<(AccessUser, String)> invite({
    required String name,
    required String email,
  }) async => _withPassword(
    await _api.post('/access/users', {'name': name, 'email': email}),
  );

  Future<(AccessUser, String)> renewPassword(AccessUser user) async =>
      _withPassword(await _api.post('/access/users/${user.id}/password', {}));

  (AccessUser, String) _withPassword(Map<String, dynamic> json) => (
    AccessUser.fromJson(json['data'] as Map<String, dynamic>),
    json['temporary_password'] as String,
  );

  /// Endereço do Finance com o e-mail preenchido. A senha nunca vai no link, e
  /// o trecho depois do `#` não é enviado ao servidor.
  String inviteLink(String email, {Uri? page}) {
    final base = page ?? Uri.base;
    final origin = base.scheme.startsWith('http')
        ? base.origin
        : Uri.parse(_api.baseUrl).origin;
    return '$origin/#entrar?${Uri(queryParameters: {'email': email}).query}';
  }
}
