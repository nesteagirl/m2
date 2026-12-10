import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import '../config.dart';

/// Holds the Mendeley sign-in for this tablet. Tokens live in the device's secure storage.
class Auth {
  Auth._();
  static final instance = Auth._();

  static const _storage = FlutterSecureStorage();
  String? _access;
  String? _refresh;
  DateTime? _expires;

  bool get isSignedIn => _refresh != null;

  Future<void> load() async {
    _access = await _storage.read(key: 'access_token');
    _refresh = await _storage.read(key: 'refresh_token');
    final e = await _storage.read(key: 'expires_at');
    _expires = e == null ? null : DateTime.tryParse(e);
    // Test builds only: start signed in with a sign-in passed at build time (never in a release build).
    const dev = String.fromEnvironment('M2_DEV_REFRESH_TOKEN');
    if (kDebugMode && dev.isNotEmpty && _refresh == null) _refresh = dev;
  }

  String get authorizeUrl => Uri.parse('${Config.apiBase}/oauth/authorize').replace(queryParameters: {
        'client_id': Config.clientId,
        'redirect_uri': Config.redirectUri,
        'response_type': 'code',
        'scope': 'all',
      }).toString();

  Future<void> exchangeCode(String code) => _token({
        'grant_type': 'authorization_code',
        'code': code,
        'redirect_uri': Config.redirectUri,
      });

  /// A valid access token, renewing it first if it is about to run out. Throws [AuthExpired]
  /// if Mendeley no longer accepts the saved sign-in.
  Future<String> accessToken() async {
    if (_access != null && _expires != null && DateTime.now().isBefore(_expires!.subtract(const Duration(minutes: 2)))) {
      return _access!;
    }
    if (_refresh == null) throw AuthExpired();
    await _token({'grant_type': 'refresh_token', 'refresh_token': _refresh!, 'redirect_uri': Config.redirectUri});
    return _access!;
  }

  Future<void> _token(Map<String, String> body) async {
    final basic = base64Encode(utf8.encode('${Config.clientId}:${Config.clientSecret}'));
    final r = await http.post(Uri.parse('${Config.apiBase}/oauth/token'),
        headers: {'Authorization': 'Basic $basic', 'User-Agent': Config.userAgent}, body: body);
    if (r.statusCode == 400 || r.statusCode == 401) throw AuthExpired();
    if (r.statusCode != 200) throw Exception('Sign-in failed (${r.statusCode})');
    final j = jsonDecode(r.body) as Map<String, dynamic>;
    _access = j['access_token'] as String;
    _refresh = (j['refresh_token'] as String?) ?? _refresh;
    _expires = DateTime.now().add(Duration(seconds: (j['expires_in'] as num?)?.toInt() ?? 3600));
    await _storage.write(key: 'access_token', value: _access);
    await _storage.write(key: 'refresh_token', value: _refresh);
    await _storage.write(key: 'expires_at', value: _expires!.toIso8601String());
  }

  Future<void> signOut() async {
    _access = _refresh = null;
    _expires = null;
    await _storage.deleteAll();
  }
}

class AuthExpired implements Exception {}
