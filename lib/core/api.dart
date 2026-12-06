import '../l10n/strings.dart';

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import 'timing.dart';

dynamic _decodeJsonBytes(Uint8List bytes) {
  final text = utf8.decode(bytes, allowMalformed: true);
  if (text.isEmpty) return null;
  try {
    return jsonDecode(text);
  } catch (_) {
    return text;
  }
}

class ApiException implements Exception {
  ApiException(this.status, this.message, [this.path = '']);

  final int status;
  final String message;
  final String path;

  bool get isUnauthorized => status == 401;

  @override
  String toString() => 'HTTP $status: $message';
}

class ApiClient {
  ApiClient({
    required String baseUrl,
    this.token,
    this.apiKey,
    http.Client? client,
    this.timeout = apiTimeout,
  }) : baseUrl = baseUrl.replaceAll(RegExp(r'/+$'), ''),
       _http = client ?? http.Client();

  /// The web app's `/api/proxy` middleware only skips its cookie gate when an
  /// `X-Api-Key` header is present; the backend still enforces the real JWT or
  /// API key. Sending a non-secret marker lets native JWT requests reach it.
  static const proxyGateKey = 'scrob-native-client';

  final String baseUrl;
  final String? token;
  final String? apiKey;
  final Duration timeout;
  final http.Client _http;

  Future<http.StreamedResponse> _sendRequest(http.BaseRequest request) => _http
      .send(request)
      .timeout(
        timeout,
        onTimeout: () =>
            throw ApiException(0, tr("Request timed out"), request.url.path),
      );

  /// Completes a request and gives every transport failure the same
  /// [ApiException] shape, so `getBytes`/multipart callers see the same errors
  /// as JSON verbs instead of raw SocketException/TimeoutException.
  Future<http.Response> _response(http.BaseRequest request) async {
    try {
      final streamed = await _sendRequest(request);
      return await http.Response.fromStream(streamed);
    } on ApiException {
      rethrow;
    } catch (error) {
      throw ApiException(
        0,
        tr("Network error: {0}", [error]),
        request.url.path,
      );
    }
  }

  /// Decodes bytes explicitly as UTF-8; a proxy that omits the charset header
  /// must not turn non-ASCII titles into mojibake.
  dynamic _decode(http.Response response) =>
      _decodeJsonBytes(response.bodyBytes);

  /// Large calendar/history payloads are decoded off the UI isolate. Below the
  /// threshold the isolate hand-off costs more than the parse.
  Future<dynamic> _decodeResponse(http.Response response) async {
    if (response.bodyBytes.length < 200 * 1024) return _decode(response);
    return compute(_decodeJsonBytes, response.bodyBytes);
  }

  ApiException _errorFor(http.Response response, String path) {
    var detail = _decode(response);
    if (detail is Map && detail['detail'] != null) {
      detail = detail['detail'];
    }
    if (detail is List) {
      detail = detail
          .map(
            (entry) =>
                entry is Map ? (entry['msg'] ?? entry.toString()) : '$entry',
          )
          .join('\n');
    }
    return ApiException(
      response.statusCode,
      detail == null || '$detail'.isEmpty
          ? (response.reasonPhrase ?? tr("Request failed"))
          : '$detail',
      path,
    );
  }

  Map<String, String> get _headers => {
    'Accept': 'application/json',
    if (token != null && token!.isNotEmpty) 'Authorization': 'Bearer $token',
    'X-Api-Key': (apiKey != null && apiKey!.isNotEmpty)
        ? apiKey!
        : proxyGateKey,
  };

  Uri _uri(String path, [Map<String, dynamic>? query]) {
    final clean = path.startsWith('/') ? path : '/$path';
    final uri = Uri.parse('$baseUrl$clean');
    if (query == null || query.isEmpty) return uri;
    final qp = <String, dynamic>{};
    query.forEach((key, value) {
      if (value == null) return;
      if (value is Iterable) {
        final values = value
            .where((e) => e != null && '$e'.isNotEmpty)
            .map((e) => '$e')
            .toList();
        if (values.isNotEmpty) qp[key] = values;
      } else if ('$value'.isNotEmpty) {
        qp[key] = value.toString();
      }
    });
    return uri.replace(queryParameters: qp.isEmpty ? null : qp);
  }

  Future<dynamic> get(String path, [Map<String, dynamic>? query]) =>
      _send('GET', _uri(path, query));

  Future<dynamic> post(
    String path, [
    Object? body,
    Map<String, dynamic>? query,
  ]) => _send('POST', _uri(path, query), body: body);

  Future<dynamic> postForm(String path, Map<String, Object?> form) =>
      _send('POST', _uri(path), body: form, form: true);

  Future<dynamic> patch(
    String path, [
    Object? body,
    Map<String, dynamic>? query,
  ]) => _send('PATCH', _uri(path, query), body: body);

  Future<dynamic> put(
    String path, [
    Object? body,
    Map<String, dynamic>? query,
  ]) => _send('PUT', _uri(path, query), body: body);

  Future<dynamic> delete(String path, [Map<String, dynamic>? query]) =>
      _send('DELETE', _uri(path, query));

  Future<Uint8List> getBytes(String path, [Map<String, dynamic>? query]) async {
    final request = http.Request('GET', _uri(path, query))
      ..headers.addAll(_headers);
    http.Response response;
    try {
      response = await _response(request);
    } on ApiException catch (error) {
      if (!_isRetryable(error)) rethrow;
      await Future<void>.delayed(getRetryDelay);
      response = await _response(request);
    }
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return response.bodyBytes;
    }
    throw _errorFor(response, request.url.path);
  }

  Future<dynamic> postMultipart(
    String path, {
    required String field,
    required Uint8List bytes,
    required String filename,
    Map<String, String> fields = const {},
    String? mimeType,
  }) async {
    final request = http.MultipartRequest('POST', _uri(path))
      ..headers.addAll(_headers)
      ..fields.addAll(fields)
      ..files.add(
        http.MultipartFile.fromBytes(
          field,
          bytes,
          filename: filename,
          contentType: mimeType == null ? null : MediaType.parse(mimeType),
        ),
      );

    final response = await _response(request);
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return await _decodeResponse(response);
    }
    throw _errorFor(response, request.url.path);
  }

  bool _isRetryable(ApiException error) =>
      error.status == 0 ||
      error.status == 502 ||
      error.status == 503 ||
      error.status == 504;

  Future<dynamic> _send(
    String method,
    Uri uri, {
    Object? body,
    bool form = false,
  }) async {
    try {
      return await _sendAttempt(method, uri, body: body, form: form);
    } on ApiException catch (error) {
      if (method != 'GET' || !_isRetryable(error)) rethrow;
      await Future<void>.delayed(getRetryDelay);
      return _sendAttempt(method, uri, body: body, form: form);
    }
  }

  Future<dynamic> _sendAttempt(
    String method,
    Uri uri, {
    Object? body,
    bool form = false,
  }) async {
    final request = http.Request(method, uri)..headers.addAll(_headers);
    if (body != null) {
      if (form) {
        request.headers['Content-Type'] = 'application/x-www-form-urlencoded';
        request.body = (body as Map).entries
            .map(
              (e) =>
                  '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent('${e.value}')}',
            )
            .join('&');
      } else {
        request.headers['Content-Type'] = 'application/json';
        request.body = jsonEncode(body);
      }
    }

    final response = await _response(request);
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return await _decodeResponse(response);
    }
    throw _errorFor(response, uri.path);
  }
}
