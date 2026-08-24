import 'package:flutter/foundation.dart';

import '../services/auth_service.dart';

enum AuthStatus { unknown, authenticated, unauthenticated }

/// Tracks whether the user is signed in to a Dnote server and exposes the
/// configured API endpoint.
class SessionProvider extends ChangeNotifier {
  final AuthService authService;

  SessionProvider({required this.authService});

  AuthStatus _status = AuthStatus.unknown;
  String? _email;
  String? _apiEndpoint;

  AuthStatus get status => _status;
  bool get isAuthenticated => _status == AuthStatus.authenticated;
  bool get isUnknown => _status == AuthStatus.unknown;
  String? get email => _email;
  String? get apiEndpoint => _apiEndpoint;

  /// Restores a previously stored session from local storage.
  Future<void> initialize() async {
    final restored = await authService.restoreSession();
    _email = await authService.getEmail();
    _apiEndpoint = await authService.getApiEndpoint();
    _status =
        restored ? AuthStatus.authenticated : AuthStatus.unauthenticated;
    notifyListeners();
  }

  Future<void> signIn(String email, String password) async {
    await authService.signIn(email, password);
    _email = email;
    _status = AuthStatus.authenticated;
    notifyListeners();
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