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
    await clearLocalSession();
  }

  /// Drops the stored session without touching the server. Used when the
  /// session is already known to be dead (expired, or rejected with a 401),
  /// where calling `/v3/signout` would just fail.
  Future<void> clearLocalSession() async {
    await db.deleteSystem(SystemKeys.sessionToken);
    await db.deleteSystem(SystemKeys.sessionTokenExpiry);
    await db.deleteSystem(SystemKeys.email);
    api.clearSession();
  }

  /// Expiry of the stored session, or null when unknown.
  Future<DateTime?> getSessionExpiry() async {
    final raw = await db.getSystemInt(SystemKeys.sessionTokenExpiry);
    if (raw == null || raw <= 0) return null;
    // Dnote sends `expires_at` as Unix seconds; tolerate milliseconds too so
    // a server that differs does not log the user out on every launch.
    final ms = raw > 100000000000 ? raw : raw * 1000;
    return DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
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
  ///
  /// Returns false for a missing or already expired session, so the app does
  /// not present itself as signed in with a token every request will reject.
  Future<bool> restoreSession() async {
    // The endpoint applies whether or not a session survives, so a later
    // sign-in still targets the user's own server.
    final endpoint = await getApiEndpoint();
    if (endpoint != null && endpoint.isNotEmpty) {
      api.configure(baseUrl: endpoint);
    }

    final key = await getSessionKey();
    if (key == null || key.isEmpty) {
      api.configure(sessionKey: null);
      return false;
    }

    final expiry = await getSessionExpiry();
    if (expiry != null && !expiry.isAfter(DateTime.now().toUtc())) {
      logger.i('auth: stored session expired at $expiry, clearing');
      await clearLocalSession();
      return false;
    }

    api.configure(sessionKey: key);
    return true;
  }
}