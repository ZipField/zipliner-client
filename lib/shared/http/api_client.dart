import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';
import 'package:tf_framework/tf_framework.dart';

import 'package:zipliner_client/shared/http/api_exception.dart';
import 'package:zipliner_client/app/config.dart';
import 'package:zipliner_client/l10n/app_locale.dart';
import 'package:zipliner_client/l10n/app_strings.dart';

typedef Json = Map<String, dynamic>;

/// 访问 Zipliner API 的唯一 HTTP 入口。
///
/// 服务端契约（见 Zipliner.Server `AccountPostGuardMiddleware`）：
/// - 会话只通过 `Set-Cookie` 下发，所以请求必须经过持久化的 Cookie jar；
/// - 带会话 Cookie 的 POST 必须带白名单内的 `Origin`；
/// - `/api/account/*` 下受保护的 POST 需要 `X-Zipliner-CSRF`；
/// - 响应统一为 `{success, data, message, code?, requestId?}`。
class ApiClient {
  ApiClient({
    required String baseUrl,
    required this.cookieJar,
    String? origin,
    HttpClientAdapter? httpClientAdapter,
    this.languageProvider,
    this.metadataPreferences,
    AppStrings? strings,
    AppLocale? locale,
    Duration timeout = AppConfig.requestTimeout,
  }) : _locale = locale ?? AppLocale(strings ?? const AppStringsZh()),
       baseUrl = AppConfig.normalizeBaseUrl(baseUrl),
       origin = origin ?? AppConfig.webOrigin,
       _dio = Dio(
         BaseOptions(
           baseUrl: AppConfig.normalizeBaseUrl(baseUrl),
           connectTimeout: timeout,
           receiveTimeout: timeout,
           sendTimeout: timeout,
           responseType: ResponseType.plain,
           validateStatus: (_) => true,
         ),
       ) {
    if (httpClientAdapter != null) _dio.httpClientAdapter = httpClientAdapter;
    _dio.interceptors.add(CookieManager(cookieJar));
    _dio.interceptors.add(
      InterceptorsWrapper(
        onResponse: (response, handler) {
          final date = response.headers.value('date');
          if (date != null) {
            try {
              serverClockOffset = HttpDate.parse(date)
                  .difference(DateTime.now());
            } catch (_) {
              /* An absent or invalid Date header is optional. */
            }
          }
          handler.next(response);
        },
      ),
    );
  }

  Duration serverClockOffset = Duration.zero;
  final TfPreferencesController? metadataPreferences;

  /// 统一文案状态；独立构造时持有私有实例，组合根传入共享实例后跟随语言。
  final AppLocale _locale;

  /// 当前语言文案（按需从 [_locale] 读取，语言变化后自动是新值）。
  AppStrings get strings => _locale.strings;

  /// Public map metadata is cached separately from account data and credentials.
  Future<dynamic> getMapMetadata(
    String path, {
    Map<String, Object?>? query,
  }) async => (await getMapMetadataResult(path, query: query)).data;

  Future<({dynamic data, bool cached, DateTime? fetchedAt})>
  getMapMetadataResult(String path, {Map<String, Object?>? query}) async {
    if (path != '/api/maps/info' && path != '/api/maps/region-config') {
      throw ArgumentError('Only public map metadata can be cached');
    }
    final key = TfPreferenceKey<String>(
      'map.metadata.${languageProvider?.call() ?? 'default'}.$path.${query?['mapId'] ?? ''}',
      defaultValue: '',
    );
    try {
      final data = await get(path, query: query);
      final content =
          data is Map && path == '/api/maps/info' && data['maps'] is! List
          ? data['data']
          : data;
      if (content is! Map ||
          (path == '/api/maps/info'
              ? content['maps'] is! List
              : content['regions'] is! List ||
                    content['mapId'] != query?['mapId'])) {
        throw const FormatException('Invalid map config payload');
      }
      final fetchedAt = DateTime.now();
      if (metadataPreferences != null) {
        try {
          await metadataPreferences!.set(
            key,
            jsonEncode({
              'metadataCacheVersion': 1,
              'fetchedAt': fetchedAt.toIso8601String(),
              'payload': data,
            }),
          );
        } catch (_) {
          /* A cache write failure must not discard live metadata. */
        }
      }
      return (data: data, cached: false, fetchedAt: fetchedAt);
    } on ApiException catch (e) {
      if (e.isUnauthorized ||
          e.isForbidden ||
          (!e.isNetworkError && (e.statusCode ?? 0) < 500)) {
        rethrow;
      }
      final cached = metadataPreferences?.get(key) ?? '';
      if (cached.isEmpty) rethrow;
      final record = jsonDecode(cached);
      if (record is Map && record['metadataCacheVersion'] == 1) {
        return (
          data: record['payload'],
          cached: true,
          fetchedAt: DateTime.tryParse(record['fetchedAt']?.toString() ?? ''),
        );
      }
      return (data: record, cached: true, fetchedAt: null);
    }
  }

  static const sessionCookieNames = [
    '__Host-zipliner_session',
    'zipliner_session',
  ];
  static const csrfHeader = 'X-Zipliner-CSRF';

  /// 这些 `/api/account/*` 路由在服务端被列为 CSRF 豁免，调用时不能先去拿令牌
  /// （例如登录前根本没有会话）。
  static const _csrfExemptPrefixes = [
    '/api/account/register',
    '/api/account/login/password',
    '/api/account/email/verify',
    '/api/account/email/verification/resend',
    '/api/account/password/reset/',
    '/api/account/migration/skland/qr/create',
    '/api/account/migration/skport/email-password',
    '/api/account/migration/claim',
  ];

  final String baseUrl;
  final String origin;
  final CookieJar cookieJar;
  final Dio _dio;

  /// 返回当前界面语言（如 `zh-CN`），作为 `X-Language` 发送。
  String? Function()? languageProvider;

  /// 需要登录的请求返回 401 时调用，用于把界面切回登录页。
  void Function(ApiException error)? onUnauthorized;

  String? _csrfToken;
  DateTime? _csrfExpiresAt;
  Future<String>? _csrfInFlight;

  Uri get _baseUri => Uri.parse(baseUrl);

  Future<dynamic> get(
    String path, {
    Map<String, Object?>? query,
    bool auth = false,
  }) => _send('GET', path, query: query, auth: auth);

  Future<dynamic> post(
    String path, {
    Object? body,
    Map<String, Object?>? query,
    bool auth = false,
  }) => _send('POST', path, body: body, query: query, auth: auth);

  /// 下载二进制内容（例如二维码图片）。
  Future<Uint8List> getBytes(String path, {Map<String, Object?>? query}) async {
    final Response<List<int>> response;
    try {
      response = await _dio.get<List<int>>(
        path,
        queryParameters: _compactQuery(query),
        options: Options(
          responseType: ResponseType.bytes,
          headers: _baseHeaders(),
        ),
      );
    } on DioException catch (e) {
      throw ApiException(_networkMessage(e));
    }
    final status = response.statusCode ?? 0;
    final bytes = Uint8List.fromList(response.data ?? const []);
    if (status < 200 || status >= 300) {
      final text = utf8.decode(bytes, allowMalformed: true);
      throw _errorFrom(status, _tryDecode(text), text, strings);
    }
    return bytes;
  }

  /// 当前会话令牌（来自 Cookie jar）；SignalR 在原生端拿不到 Dio 的 Cookie，
  /// 用 `X-Zipliner-Session` 头传递它。
  Future<String?> sessionToken() async {
    final cookies = await cookieJar.loadForRequest(_baseUri);
    for (final name in sessionCookieNames) {
      for (final cookie in cookies) {
        if (cookie.name == name && cookie.value.isNotEmpty) return cookie.value;
      }
    }
    return null;
  }

  Future<bool> hasSession() async => await sessionToken() != null;

  /// 退出或会话失效后清掉本地 Cookie 与 CSRF。
  Future<void> clearSession() async {
    resetCsrf();
    await cookieJar.deleteAll();
  }

  void resetCsrf() {
    _csrfToken = null;
    _csrfExpiresAt = null;
    _csrfInFlight = null;
  }

  Future<String> _ensureCsrf() {
    final token = _csrfToken;
    final expiresAt = _csrfExpiresAt;
    if (token != null &&
        expiresAt != null &&
        DateTime.now().isBefore(expiresAt)) {
      return Future.value(token);
    }
    return _csrfInFlight ??= _fetchCsrf().whenComplete(
      () => _csrfInFlight = null,
    );
  }

  Future<String> _fetchCsrf() async {
    final data = await _send('GET', '/api/account/csrf', auth: true);
    final json = data is Map ? data : const {};
    final token = json['csrfToken']?.toString() ?? '';
    if (token.isEmpty) throw ApiException(strings.csrfTokenMissing);
    final seconds = (json['expiresInSeconds'] as num?)?.toInt() ?? 1800;
    _csrfToken = token;
    // 提前一分钟刷新，避免请求在途中过期。
    _csrfExpiresAt = DateTime.now().add(
      Duration(seconds: seconds > 120 ? seconds - 60 : seconds),
    );
    return token;
  }

  bool _needsCsrf(String path) =>
      path.startsWith('/api/account/') &&
      !_csrfExemptPrefixes.any(path.startsWith);

  Map<String, Object> _baseHeaders() {
    final language = languageProvider?.call();
    return {
      if (language != null && language.isNotEmpty) 'X-Language': language,
    };
  }

  Future<dynamic> _send(
    String method,
    String path, {
    Object? body,
    Map<String, Object?>? query,
    bool auth = false,
    bool retried = false,
  }) async {
    final isPost = method == 'POST';
    final headers = _baseHeaders();
    if (isPost) {
      headers['Origin'] = origin;
      if (_needsCsrf(path) && await hasSession()) {
        headers[csrfHeader] = await _ensureCsrf();
      }
    }

    final Response<String> response;
    try {
      response = await _dio.request<String>(
        path,
        data: body,
        queryParameters: _compactQuery(query),
        options: Options(
          method: method,
          headers: headers,
          contentType: isPost ? Headers.jsonContentType : null,
        ),
      );
    } on DioException catch (e) {
      if (!isPost && !retried && _isTransient(e)) {
        await Future<void>.delayed(const Duration(milliseconds: 600));
        return _send(method, path, query: query, auth: auth, retried: true);
      }
      throw ApiException(_networkMessage(e));
    }

    final status = response.statusCode ?? 0;
    final text = response.data ?? '';
    final decoded = _tryDecode(text);

    if (status >= 200 && status < 300) {
      if (decoded is Map && decoded.containsKey('success')) {
        if (decoded['success'] == false) {
          throw _errorFrom(status, decoded, text, strings);
        }
        return decoded['data'];
      }
      return decoded ?? (text.isEmpty ? null : text);
    }

    if (isPost && status == 403 && !retried && text.contains('CSRF token')) {
      resetCsrf();
      return _send(
        method,
        path,
        body: body,
        query: query,
        auth: auth,
        retried: true,
      );
    }
    if (!isPost && !retried && const {502, 503, 504}.contains(status)) {
      await Future<void>.delayed(const Duration(milliseconds: 600));
      return _send(method, path, query: query, auth: auth, retried: true);
    }

    final error = _errorFrom(status, decoded, text, strings);
    if (status == 401 && auth) {
      resetCsrf();
      onUnauthorized?.call(error);
    }
    throw error;
  }

  static Map<String, Object?>? _compactQuery(Map<String, Object?>? query) {
    if (query == null) return null;
    final result = <String, Object?>{};
    query.forEach((key, value) {
      if (value == null) return;
      if (value is String && value.isEmpty) return;
      result[key] = value is DateTime ? value.toUtc().toIso8601String() : value;
    });
    return result;
  }

  static Object? _tryDecode(String text) {
    if (text.isEmpty) return null;
    final first = text.trimLeft();
    if (!first.startsWith('{') && !first.startsWith('[')) return null;
    try {
      return jsonDecode(text);
    } on FormatException {
      return null;
    }
  }

  static ApiException _errorFrom(
    int status,
    Object? decoded,
    String text, [
    AppStrings strings = const AppStringsZh(),
  ]) {
    String? message;
    String? code;
    String? requestId;
    Object? data;
    if (decoded is Map) {
      data = decoded['data'];
      message = _firstString([
        decoded['message'],
        decoded['error_description'],
        decoded['error'],
        decoded['title'],
      ]);
      code = _firstString([decoded['code'], decoded['errorCode']]);
      if (code == null && data is Map) {
        code = _firstString([data['code'], data['errorCode']]);
      }
      requestId = decoded['requestId']?.toString();
    } else if (text.isNotEmpty && text.length < 300) {
      message = text.trim();
    }
    code ??= _codeFromMessage(message);
    if (code == null && status == 409) code = 'Conflict';
    return ApiException(
      message ?? _statusMessage(status, strings),
      statusCode: status,
      code: code,
      data: data,
      requestId: requestId,
    );
  }

  static const _knownCodes = [
    'TokenMissing',
    'TokenExpired',
    'SessionInvalid',
    'Forbidden',
    'CsrfTokenRequired',
    'CsrfTokenInvalid',
    'PreferencesConflict',
    'WikiConflict',
    'SnapshotRequired',
  ];

  static String? _codeFromMessage(String? message) {
    if (message == null) return null;
    for (final code in _knownCodes) {
      if (message.contains(code)) return code;
    }
    if (message == 'CSRF token required') return 'CsrfTokenRequired';
    if (message == 'CSRF token invalid') return 'CsrfTokenInvalid';
    return null;
  }

  static String? _firstString(List<Object?> values) {
    for (final value in values) {
      if (value is String && value.trim().isNotEmpty) return value.trim();
    }
    return null;
  }

  static String _statusMessage(int status, AppStrings strings) =>
      switch (status) {
        400 => strings.apiBadRequest,
        401 => strings.apiUnauthorized,
        403 => strings.apiForbidden,
        404 => strings.apiNotFound,
        409 => strings.apiConflict,
        423 => strings.apiEmailUnverified,
        429 => strings.apiTooManyRequests,
        >= 500 => strings.apiServerUnavailable,
        _ => strings.apiRequestFailed(status),
      };

  static bool _isTransient(DioException e) => switch (e.type) {
    DioExceptionType.connectionError ||
    DioExceptionType.connectionTimeout ||
    DioExceptionType.receiveTimeout => true,
    _ => false,
  };

  String _networkMessage(DioException e) => switch (e.type) {
    DioExceptionType.connectionTimeout ||
    DioExceptionType.sendTimeout ||
    DioExceptionType.receiveTimeout => strings.apiNetworkTimeout,
    DioExceptionType.badCertificate => strings.apiBadCertificate,
    DioExceptionType.cancel => strings.apiCancelled,
    _ => strings.apiNetworkFailed,
  };
}
