import 'package:flutter/foundation.dart';

import '../database/database_helper.dart';
import '../services/auth_service.dart';

enum AuthStatus { unknown, authenticated, unauthenticated }

/// Tracks whether the user is signed in to a Dnote server and exposes the
/// configured API endpoint.
class SessionProvider extends ChangeNotifier {
  final AuthService authService;
  final DatabaseHelper db;

  SessionProvider({required this.authService, required this.db});

  AuthStatus _status = AuthStatus.unknown;
  String? _email;
  String? _apiEndpoint;
  bool _signInPromptDismissed = false;

  AuthStatus get status => _status;
  bool get isAuthenticated => _status == AuthStatus.authenticated;
  bool get isUnknown => _status == AuthStatus.unknown;
  String? get email => _email;
  String? get apiEndpoint => _apiEndpoint;

  /// Whether the user closed the "sign in to sync" prompt. Persisted, so the
  /// prompt stays gone across launches until they sign in again.
  bool get signInPromptDismissed => _signInPromptDismissed;

  /// Restores a previously stored session from local storage.
  Future<void> initialize() async {
    final restored = await authService.restoreSession();
    _email = await authService.getEmail();
    _apiEndpoint = await authService.getApiEndpoint();
    _signInPromptDismissed =
        await db.getSystemString(SystemKeys.signInPromptDismissed) == 'true';
    _status =
        restored ? AuthStatus.authenticated : AuthStatus.unauthenticated;
    notifyListeners();
  }

  Future<void> signIn(String email, String password) async {
    await authService.signIn(email, password);
    _email = email;
    _status = AuthStatus.authenticated;
    // Signing in answers the prompt, so a later sign-out shows it again.
    await db.deleteSystem(SystemKeys.signInPromptDismissed);
    _signInPromptDismissed = false;
    notifyListeners();
  }

  /// Hides the "sign in to sync" prompt for good (until the next sign-in).
  Future<void> dismissSignInPrompt() async {
    if (_signInPromptDismissed) return;
    _signInPromptDismissed = true;
    notifyListeners();
    await db.upsertSystem(SystemKeys.signInPromptDismissed, 'true');
  }

  Future<void> signOut() async {
    await authService.signOut();
    _email = null;
    _status = AuthStatus.unauthenticated;
    notifyListeners();
  }

  /// Drops a session the server has already rejected (expired or 401),
  /// without the pointless round trip to `/v3/signout`.
  Future<void> invalidateSession() async {
    await authService.clearLocalSession();
    _email = null;
    _status = AuthStatus.unauthenticated;
    notifyListeners();
  }

  Future<void> saveApiEndpoint(String endpoint) async {
    await authService.saveApiEndpoint(endpoint);
    _apiEndpoint = endpoint;
    notifyListeners();
  }
}