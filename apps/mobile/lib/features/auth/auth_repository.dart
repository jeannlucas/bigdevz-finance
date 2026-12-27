import '../../core/api_client.dart';
import 'auth_models.dart';

class AuthRepository {
  const AuthRepository(this._api);

  final ApiClient _api;

  /// Devolve o token emitido pela API (Sanctum).
  Future<(String, AppUser)> login(
    String email,
    String password, {
    required bool persistent,
  }) async {
    final json = await _api.post('/auth/login', {
      'email': email,
      'password': password,
      'device_name': 'app-mobile',
      'persistent': persistent,
    });
    return (
      json['token'] as String,
      AppUser.fromJson(json['user'] as Map<String, dynamic>),
    );
  }

  Future<void> requestPasswordLink(String email) =>
      _api.post('/auth/forgot-password', {'email': email});

  Future<void> resetPassword({
    required String email,
    required String token,
    required String password,
    required String confirmation,
  }) => _api.post('/auth/reset-password', {
    'email': email,
    'token': token,
    'password': password,
    'password_confirmation': confirmation,
  });

  Future<void> logout() => _api.post('/auth/logout', {});

  Future<AppUser> me() async =>
      AppUser.fromJson((await _api.get('/me'))['data'] as Map<String, dynamic>);

  Future<AppUser> updateProfile(String name) async => AppUser.fromJson(
    (await _api.patch('/me', {'name': name}))['data'] as Map<String, dynamic>,
  );

  Future<AppUser> createPassword(String password, String confirmation) async =>
      AppUser.fromJson(
        (await _api.post('/me/password', {
              'password': password,
              'password_confirmation': confirmation,
            }))['data']
            as Map<String, dynamic>,
      );

  Future<List<Space>> spaces() async =>
      ((await _api.get('/spaces'))['data'] as List)
          .map((item) => Space.fromJson(item as Map<String, dynamic>))
          .toList();
}
