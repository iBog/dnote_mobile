import '../api/dio_api.dart';
import '../database/database_helper.dart';
import '../utils/app_logger.dart';

/// Handles authentication with a Dnote server and persists the session in the
/// local `system` table exactly like the original client.
class AuthService {
  final DatabaseHelper db;
  final DioApi api;

  AuthService({required this.db, required this.api});

  /// Signs in and stores the session key + expiry.
  Future<void> signIn(String email, String password) async {
    logger.i('auth: signing in $email');
    final resp = await api.signin(email, password);
    await db.upsertSystem(SystemKeys.sessionToken, resp.key);
    await db.upsertSystem(
        SystemKeys.sessionTokenExpiry, resp.expiresAt.toString());
    await db.upsertSystem(SystemKeys.email, email);
    api.configure(sessionKey: resp.key);
    logger.i('auth: signed in $email');
  }

  /// Signs out on the server (best effort) and clears local credentials.
  Future<void> signOut() async {
    await api.signout();
    await db.deleteSystem(SystemKeys.sessionToken);
    await db.deleteSystem(SystemKeys.sessionTokenExpiry);
    await db.deleteSystem(SystemKeys.email);
    api.clearSession();
  }

  Future<String?> getSessionKey() =>
      db.getSystemString(SystemKeys.sessionToken);

  Future<String?> getEmail() => db.getSystemString(SystemKeys.email);

  Future<String?> getApiEndpoint() =>
      db.getSystemString(SystemKeys.apiEndpoint);

  /// Persists the API endpoint and applies it to the HTTP client immediately.
  Future<void> saveApiEndpoint(String url) async {
    await db.upsertSystem(SystemKeys.apiEndpoint, url);
    api.configure(baseUrl: url);
  }

  /// Restores the stored session into [DioApi] (no network involved).
  Future<bool> restoreSession() async {
    final key = await getSessionKey();
    if (key == null || key.isEmpty) {
      api.configure(sessionKey: null);
      return false;
    }
    final endpoint = await getApiEndpoint();
    if (endpoint != null && endpoint.isNotEmpty) {
      api.configure(baseUrl: endpoint, sessionKey: key);
    } else {
      api.configure(sessionKey: key);
    }
    return true;
  }
}