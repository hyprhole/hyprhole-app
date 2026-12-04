// HTTP client for hyprholed's API (hyprhole/src/http.rs). Authenticates with the
// device token as a Bearer header, which the daemon accepts alongside its cookie.

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'input.dart';

class ApiException implements Exception {
  ApiException(this.status, this.message);
  final int status;
  final String message;

  bool get unauthorized => status == 401;

  @override
  String toString() => message;
}

class Fetched {
  Fetched(this.bytes, this.contentType);
  final Uint8List bytes;
  final String contentType;

  bool get isSvg => contentType.contains('svg');
}

class Api {
  Api(this.base, {this.token});

  final Uri base;
  String? token;
  final http.Client _client = http.Client();

  static const timeout = Duration(seconds: 10);

  Map<String, String> get authHeaders => {if (token != null) 'Authorization': 'Bearer $token'};

  Uri url(String path, [Map<String, String>? query]) =>
      base.replace(path: '${base.path}$path', queryParameters: query);

  Future<dynamic> json(String method, String path, {Object? body}) async {
    final resp = await _send(method, path, body: body);
    return _decode(resp);
  }

  Future<http.Response> _send(String method, String path, {Object? body}) {
    final req = http.Request(method, url(path))..headers.addAll(authHeaders);
    if (body != null) {
      req.headers['Content-Type'] = 'application/json';
      req.body = jsonEncode(body);
    }
    return _client.send(req).then(http.Response.fromStream).timeout(timeout);
  }

  dynamic _decode(http.Response resp) {
    final ct = resp.headers['content-type'] ?? '';
    final data = ct.contains('json') && resp.body.isNotEmpty ? jsonDecode(resp.body) : null;
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      final msg = data is Map && data['error'] is String
          ? data['error'] as String
          : (resp.reasonPhrase ?? 'HTTP ${resp.statusCode}');
      throw ApiException(resp.statusCode, msg);
    }
    return data;
  }

  Future<Map<String, dynamic>> status() async => (await json('GET', '/api/status')) as Map<String, dynamic>;

  Future<String> pairStart(String name) async {
    final r = await json('POST', '/api/pair/start', body: {'name': name});
    return (r as Map)['pair_id'] as String;
  }

  /// Finishes pairing and returns the device token (sent as a cookie by the daemon).
  Future<String> pairFinish(String pairId, String code) async {
    final resp = await _send('POST', '/api/pair/finish', body: {'pair_id': pairId, 'code': code});
    _decode(resp);
    final t = tokenFromSetCookie(resp.headers['set-cookie']);
    if (t == null) throw ApiException(500, 'Paired, but the desktop sent no token');
    return t;
  }

  /// Saves a file in the desktop's ~/Downloads; returns the path it was saved at.
  Future<String> upload(String name, Uint8List data) async {
    final req = http.Request('POST', url('/api/upload', {'name': name}))
      ..headers.addAll(authHeaders)
      ..headers['Content-Type'] = 'application/octet-stream'
      ..bodyBytes = data;
    final resp = await _client.send(req).then(http.Response.fromStream).timeout(const Duration(minutes: 5));
    return ((_decode(resp) as Map)['path'] as String?) ?? name;
  }

  Future<Fetched> bytes(String path, [Map<String, String>? query]) async {
    final resp = await _client.get(url(path, query), headers: authHeaders).timeout(timeout);
    if (resp.statusCode != 200) throw ApiException(resp.statusCode, 'HTTP ${resp.statusCode}');
    return Fetched(resp.bodyBytes, resp.headers['content-type'] ?? '');
  }
}
