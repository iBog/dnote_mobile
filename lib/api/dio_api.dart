import 'package:dio/dio.dart';

import '../models/sync_models.dart';
import '../utils/app_logger.dart';

/// Error returned when the Dnote server rejects a request.
class ApiException implements Exception {
  final int? statusCode;
  final String message;
  final bool isConflict;

  const ApiException({
    this.statusCode,
    required this.message,
    this.isConflict = false,
  });

  @override
  String toString() => message;
}

/// HTTP client for the Dnote server.
///
/// Uses the same `/v3/...` endpoints, request/response shapes and headers
/// (`CLI-Version`, `Authorization: Bearer <key>`) as the original client.
class DioApi {
  DioApi._();

  static final DioApi instance = DioApi._();

  static const defaultBaseUrl = 'https://api.getdnote.com';
  static const cliVersion = '0.4.1';

  String baseUrl = defaultBaseUrl;
  String? _sessionKey;

  late final Dio _dio = _buildDio();

  /// The Dnote server mounts its API under `/api`; the user enters the server
  /// root (e.g. `http://localhost:3001`) and the client appends `/api`.
  String _apiBaseUrl() {
    var u = baseUrl.trim();
    while (u.endsWith('/')) {
      u = u.substring(0, u.length - 1);
    }
    if (u.endsWith('/api')) return u;
    return '$u/api';
  }

  Dio _buildDio() {
    final dio = Dio(
      BaseOptions(
        baseUrl: _apiBaseUrl(),
        connectTimeout: const Duration(seconds: 20),
        receiveTimeout: const Duration(seconds: 30),
        headers: {'CLI-Version': cliVersion},
      ),
    );
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          final key = _sessionKey;
          if (key != null && key.isNotEmpty) {
            options.headers['Authorization'] = 'Bearer $key';
          }
          logger.i('HTTP ${options.method} ${options.uri}');
          handler.next(options);
        },
        onResponse: (response, handler) {
          logger.d(
            'HTTP ${response.statusCode} ${response.requestOptions.method} '
            '${response.requestOptions.uri}',
          );
          handler.next(response);
        },
        onError: (error, handler) {
          logger.e(
            'HTTP ${error.requestOptions.method} ${error.requestOptions.uri} '
            '-> ${error.type.name} '
            '(${error.response?.statusCode ?? 'no status'})',
          );
          handler.next(error);
        },
      ),
    );
    return dio;
  }

  /// Updates the base URL and/or session key used for subsequent requests.
  void configure({String? baseUrl, String? sessionKey}) {
    if (baseUrl != null && baseUrl.isNotEmpty) {
      this.baseUrl = baseUrl.trim();
      _dio.options.baseUrl = _apiBaseUrl();
    }
    if (sessionKey != null) {
      _sessionKey = sessionKey;
    }
  }

  /// Clears the current session key (used on sign out).
  void clearSession() {
    _sessionKey = null;
  }

  /// Maps a thrown [DioException] to an [ApiException].
  ApiException mapError(Object error) {
    if (error is DioException) {
      final status = error.response?.statusCode;
      String message = error.message ?? 'Request failed';
      final data = error.response?.data;
      if (data is String && data.isNotEmpty) message = data;
      return ApiException(
        statusCode: status,
        message: message,
        isConflict: status == 409,
      );
    }
    if (error is ApiException) return error;
    return ApiException(message: error.toString());
  }

  // ---------------------------------------------------------------------
  // Auth
  // ---------------------------------------------------------------------

  Future<SigninResponse> signin(String email, String password) async {
    logger.i('signin: $email');
    try {
      final res = await _dio.post(
        '/v3/signin',
        data: {'email': email, 'password': password},
      );
      logger.i('signin: success for $email');
      return SigninResponse.fromJson(res.data as Map<String, dynamic>);
    } on DioException catch (e) {
      if (e.response?.statusCode == 401) {
        logger.w('signin: wrong credentials for $email');
        throw const ApiException(statusCode: 401, message: 'Wrong credentials');
      }
      logger.e('signin: failed for $email');
      throw mapError(e);
    }
  }

  Future<void> signout() async {
    try {
      await _dio.post('/v3/signout');
    } on DioException {
      // Best effort: the server session may already be gone.
    }
  }

  Future<int> getPresignin(String email) async {
    final res = await _dio.get(
      '/v3/presignin',
      queryParameters: {'email': email},
    );
    final data = res.data as Map<String, dynamic>;
    return (data['iteration'] as num?)?.toInt() ?? 0;
  }

  // ---------------------------------------------------------------------
  // Sync
  // ---------------------------------------------------------------------

  Future<SyncState> getSyncState() async {
    final res = await _dio.get('/v3/sync/state');
    return SyncState.fromJson(res.data as Map<String, dynamic>);
  }

  Future<SyncFragment> getSyncFragment(int afterUsn) async {
    final res = await _dio.get(
      '/v3/sync/fragment',
      queryParameters: {'after_usn': afterUsn},
    );
    return SyncFragment.fromJson(res.data as Map<String, dynamic>);
  }

  // ---------------------------------------------------------------------
  // Books
  // ---------------------------------------------------------------------

  Future<Map<String, dynamic>> createBook(String label) async {
    final res = await _dio.post('/v3/books', data: {'name': label});
    final data = res.data as Map<String, dynamic>;
    return (data['book'] as Map<String, dynamic>?) ?? const {};
  }

  Future<Map<String, dynamic>> updateBook(String uuid, String label) async {
    final res = await _dio.patch('/v3/books/$uuid', data: {'name': label});
    final data = res.data as Map<String, dynamic>;
    return (data['book'] as Map<String, dynamic>?) ?? const {};
  }

  Future<Map<String, dynamic>> deleteBook(String uuid) async {
    final res = await _dio.delete('/v3/books/$uuid');
    final data = res.data as Map<String, dynamic>;
    return (data['book'] as Map<String, dynamic>?) ?? const {};
  }

  Future<List<Map<String, dynamic>>> getBooks() async {
    final res = await _dio.get('/v3/books');
    return (res.data as List<dynamic>).cast<Map<String, dynamic>>();
  }

  // ---------------------------------------------------------------------
  // Notes
  // ---------------------------------------------------------------------

  Future<Map<String, dynamic>> createNote(String bookUuid, String body) async {
    final res = await _dio.post(
      '/v3/notes',
      data: {'book_uuid': bookUuid, 'content': body},
    );
    final data = res.data as Map<String, dynamic>;
    return (data['result'] as Map<String, dynamic>?) ?? const {};
  }

  Future<Map<String, dynamic>> updateNote(
    String uuid,
    String bookUuid,
    String body,
  ) async {
    final res = await _dio.patch(
      '/v3/notes/$uuid',
      data: {'book_uuid': bookUuid, 'content': body},
    );
    final data = res.data as Map<String, dynamic>;
    return (data['result'] as Map<String, dynamic>?) ?? const {};
  }

  Future<Map<String, dynamic>> deleteNote(String uuid) async {
    final res = await _dio.delete('/v3/notes/$uuid');
    final data = res.data as Map<String, dynamic>;
    return (data['result'] as Map<String, dynamic>?) ?? const {};
  }
}
