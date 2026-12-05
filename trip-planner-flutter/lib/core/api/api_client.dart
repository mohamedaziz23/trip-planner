import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:image_picker/image_picker.dart' show XFile;

import '../config/app_config.dart';
import '../util/json.dart';
import 'api_exception.dart';
import 'session_store.dart';

/// `{ data, message }` of a successful API envelope.
class ApiResult {
  const ApiResult(this.data, this.message);
  final dynamic data;
  final String message;
}

/// Client of the Express API (`/api/v1`).
///
/// Mirrors `trip-planner-web/src/lib/api.ts`: the access token lives in memory, a 401 triggers
/// one single-flight refresh with the stored refresh token and the call is replayed once.
/// The header `X-Client-Type: native` makes the API return/accept the refresh token in the
/// body instead of a browser cookie.
class ApiClient {
  ApiClient(this._store)
      : _dio = Dio(BaseOptions(
          connectTimeout: const Duration(seconds: 10),
          sendTimeout: const Duration(seconds: 45),
          receiveTimeout: const Duration(seconds: 45),
          validateStatus: (_) => true, // statuses are handled here
        ));

  final SessionStore _store;
  final Dio _dio;
  Future<String?>? _refreshing;
  final _sessions = StreamController<Map<String, dynamic>?>.broadcast();

  /// Emits the user JSON when a session is (re)established, `null` when it is lost.
  Stream<Map<String, dynamic>?> get sessionChanges => _sessions.stream;

  String? get accessToken => _store.accessToken;
  Future<bool> get hasRefreshToken async => (await _store.readRefreshToken()) != null;

  // ------------------------------------------------------------------ session
  Future<void> startSession({required String accessToken, String? refreshToken}) async {
    _store.accessToken = accessToken;
    await _store.saveRefreshToken(refreshToken);
  }

  Future<void> endSession() => _store.clear();

  /// Tells the API to revoke the refresh token (best effort: ignored when offline).
  Future<void> logoutRemote() async {
    final refreshToken = await _store.readRefreshToken();
    if (refreshToken == null) return;
    try {
      await request('POST', '/auth/logout', body: {'refreshToken': refreshToken}, auth: false);
    } catch (_) {
      // offline: the token expires on its own
    }
  }

  /// Exchanges the stored refresh token for a new access token (single-flight).
  /// Returns null when the session is gone; throws [NetworkException] when offline.
  Future<String?> refreshSession() => _refreshing ??= _doRefresh().whenComplete(() => _refreshing = null);

  Future<String?> _doRefresh() async {
    final refreshToken = await _store.readRefreshToken();
    if (refreshToken == null) {
      _store.accessToken = null;
      return null;
    }
    final res = await _raw('POST', '/auth/refresh', body: {'refreshToken': refreshToken});
    final status = res.statusCode ?? 0;
    if (status < 200 || status >= 300) {
      if (status >= 500) throw const NetworkException();
      await _store.clear();
      _sessions.add(null);
      return null;
    }
    final data = asMap(asMap(res.data)['data']);
    _store.accessToken = str(data['accessToken']);
    await _store.saveRefreshToken(strOrNull(data['refreshToken']));
    _sessions.add(asMap(data['user']));
    return _store.accessToken;
  }

  // ------------------------------------------------------------------ requests
  Future<Response<dynamic>> _raw(
    String method,
    String path, {
    Object? body,
    Map<String, dynamic>? query,
    FormData? form,
    String? token,
    ResponseType responseType = ResponseType.json,
    Duration? receiveTimeout,
  }) async {
    try {
      return await _dio.request<dynamic>(
        '${AppConfig.apiUrl}$path',
        data: form ?? body,
        queryParameters: query,
        options: Options(
          method: method,
          responseType: responseType,
          receiveTimeout: receiveTimeout,
          contentType: form != null ? null : (body != null ? Headers.jsonContentType : null),
          headers: {
            'X-Client-Type': 'native',
            if (token != null) 'Authorization': 'Bearer $token',
          },
        ),
      );
    } on DioException catch (e) {
      // a slow server is not an offline device: say so (still a NetworkException so queued writes are kept and retried)
      final slow = e.type == DioExceptionType.receiveTimeout || e.type == DioExceptionType.sendTimeout;
      throw NetworkException(slow ? 'The server took too long to answer. Please try again.' : 'You appear to be offline', e);
    }
  }

  ApiResult _parse(Response<dynamic> res) {
    final status = res.statusCode ?? 0;
    final body = res.data is Map ? asMap(res.data) : null;
    if (status < 200 || status >= 300) {
      // no JSON envelope on a 5xx = the API itself is unreachable (proxy error page)
      if (status >= 500 && body == null) throw const NetworkException();
      final errors = asMapList(body?['errors']).map((e) => FieldError(str(e['path']), str(e['message']))).toList();
      throw ApiException(status, str(body?['message'], 'Request failed ($status)'), errors: errors, data: body?['data']);
    }
    return ApiResult(body?['data'], str(body?['message']));
  }

  /// Calls the API and returns `{ data, message }`; retries once after refreshing an expired token.
  ///
  /// [auth] false for public endpoints. [optionalAuth] sends the token when there is a session
  /// (public reads that behave differently for members, like the forum) without forcing a login.
  Future<ApiResult> request(
    String method,
    String path, {
    Object? body,
    Map<String, dynamic>? query,
    FormData? form,
    bool auth = true,
    bool optionalAuth = false,
    Duration? receiveTimeout,
  }) async {
    String? token;
    if (optionalAuth) {
      token = _store.accessToken;
    } else if (auth) {
      token = _store.accessToken ?? await refreshSession();
    }
    var res = await _raw(method, path, body: body, query: query, form: form?.clone(), token: token, receiveTimeout: receiveTimeout);
    if (res.statusCode == 401 && auth && !optionalAuth) {
      token = await refreshSession();
      if (token != null) res = await _raw(method, path, body: body, query: query, form: form?.clone(), token: token, receiveTimeout: receiveTimeout);
    }
    return _parse(res);
  }

  Future<dynamic> get(String path, {Map<String, dynamic>? query, bool auth = true, bool optionalAuth = false}) async =>
      (await request('GET', path, query: query, auth: auth, optionalAuth: optionalAuth)).data;

  Future<dynamic> post(String path, {Object? body, FormData? form, bool auth = true, Duration? receiveTimeout}) async =>
      (await request('POST', path, body: body, form: form, auth: auth, receiveTimeout: receiveTimeout)).data;

  Future<dynamic> patch(String path, {Object? body}) async => (await request('PATCH', path, body: body)).data;

  Future<dynamic> put(String path, {Object? body}) async => (await request('PUT', path, body: body)).data;

  Future<dynamic> delete(String path, {Object? body}) async => (await request('DELETE', path, body: body)).data;

  /// Error of a non-2xx response whose body was read as bytes (download / stream): the API's JSON
  /// envelope message when there is one, otherwise the usual "unreachable" / generic failure.
  Exception _errorFromBytes(int status, Object? raw) {
    Map<String, dynamic>? body;
    try {
      final decoded = jsonDecode(utf8.decode(List<int>.from(raw as List), allowMalformed: true));
      if (decoded is Map) body = asMap(decoded);
    } catch (_) {
      // not JSON
    }
    if (body == null) return status >= 500 ? const NetworkException() : ApiException(status, 'Request failed ($status)');
    final errors = asMapList(body['errors']).map((e) => FieldError(str(e['path']), str(e['message']))).toList();
    return ApiException(status, str(body['message'], 'Request failed ($status)'), errors: errors, data: body['data']);
  }

  /// Downloads a binary response (PDF export, story book) with the access token.
  /// [path] may carry a query string; [receiveTimeout] lifts the default for slow server-side generation.
  Future<Uint8List> download(String path, {Duration? receiveTimeout}) async {
    var token = _store.accessToken ?? await refreshSession();
    var res = await _raw('GET', path, token: token, responseType: ResponseType.bytes, receiveTimeout: receiveTimeout);
    if (res.statusCode == 401) {
      token = await refreshSession();
      if (token != null) res = await _raw('GET', path, token: token, responseType: ResponseType.bytes, receiveTimeout: receiveTimeout);
    }
    final status = res.statusCode ?? 0;
    if (status < 200 || status >= 300) throw _errorFromBytes(status, res.data);
    return Uint8List.fromList(List<int>.from(res.data as List));
  }

  /// Calls an endpoint that answers with a chunked `text/plain` stream (AI story) and yields the
  /// decoded text as it arrives. A non-2xx answer throws [ApiException] / [NetworkException] before
  /// the first chunk. Note: in a browser dio buffers the body, so the text then arrives in one piece.
  Stream<String> streamText(String method, String path, {Object? body}) async* {
    const timeout = Duration(minutes: 3);
    var token = _store.accessToken ?? await refreshSession();
    var res = await _raw(method, path, body: body, token: token, responseType: ResponseType.stream, receiveTimeout: timeout);
    if (res.statusCode == 401) {
      try {
        await (res.data as ResponseBody).stream.drain<void>();
      } catch (_) {
        // the body is not needed
      }
      token = await refreshSession();
      if (token != null) res = await _raw(method, path, body: body, token: token, responseType: ResponseType.stream, receiveTimeout: timeout);
    }
    final status = res.statusCode ?? 0;
    final stream = (res.data as ResponseBody).stream;
    if (status < 200 || status >= 300) {
      final bytes = <int>[];
      try {
        await for (final chunk in stream) {
          bytes.addAll(chunk);
        }
      } on DioException catch (e) {
        // a slow server is not an offline device: say so (still a NetworkException so queued writes are kept and retried)
      final slow = e.type == DioExceptionType.receiveTimeout || e.type == DioExceptionType.sendTimeout;
      throw NetworkException(slow ? 'The server took too long to answer. Please try again.' : 'You appear to be offline', e);
      }
      throw _errorFromBytes(status, bytes);
    }
    try {
      yield* stream.cast<List<int>>().transform(utf8.decoder);
    } on DioException catch (e) {
      throw NetworkException('The connection was interrupted', e);
    }
  }

  // ------------------------------------------------------------------ uploads
  static DioMediaType _imageType(String filename) {
    final ext = filename.toLowerCase().split('.').last;
    switch (ext) {
      case 'png':
        return DioMediaType('image', 'png');
      case 'webp':
        return DioMediaType('image', 'webp');
      case 'gif':
        return DioMediaType('image', 'gif');
      case 'avif':
        return DioMediaType('image', 'avif');
      default:
        return DioMediaType('image', 'jpeg');
    }
  }

  /// Multipart body with image files (the API only accepts JPEG, PNG, WebP, GIF, AVIF up to 5 MB).
  static Future<FormData> imageForm(String field, List<XFile> files) async {
    final form = FormData();
    for (final file in files) {
      final name = file.name.isEmpty ? 'photo.jpg' : file.name;
      form.files.add(MapEntry(field, MultipartFile.fromBytes(await file.readAsBytes(), filename: name, contentType: _imageType(name))));
    }
    return form;
  }

  /// POST /uploads?folder=receipts|journal|misc -> stored image URLs.
  Future<List<String>> uploadImages(List<XFile> files, {String folder = 'misc'}) async {
    final data = await request('POST', '/uploads', query: {'folder': folder}, form: await imageForm('files', files));
    return strList(asMap(data.data)['urls']);
  }
}
