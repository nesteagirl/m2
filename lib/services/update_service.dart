import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

/// Updates from the Agalica App Store (same way as the company's other Android apps). Checked each
/// time M2 is opened or comes back to the front; needs no sign-in. Without internet it does nothing.
class UpdateInfo {
  UpdateInfo(this.versionName, this.versionCode, this.downloadUrl, this.checksum);
  final String versionName;
  final int versionCode;
  final String downloadUrl;
  final String? checksum; // SHA-256
}

class UpdateService {
  /// Off in the iPad/iPhone build (--dart-define=ENABLE_SELF_UPDATE=false): Apple forbids apps that
  /// download updates themselves, so the store's address must not even be in that build.
  static const _enabled = bool.fromEnvironment('ENABLE_SELF_UPDATE', defaultValue: true);
  static const _store = _enabled ? 'https://apps.agalica.com' : '';
  static const _package = 'com.agalica.m2';
  static const _channel = MethodChannel('com.agalica.m2/installer');
  static const _headers = {'User-Agent': 'M2 (Android)'};

  /// A newer published version, or null (also when offline or the store can't be reached).
  static Future<UpdateInfo?> check() async {
    if (!_enabled || !Platform.isAndroid) return null;
    try {
      final current = int.tryParse((await PackageInfo.fromPlatform()).buildNumber) ?? 0;
      final r = await http
          .get(Uri.parse('$_store/apps/$_package/latest/version'), headers: _headers)
          .timeout(const Duration(seconds: 10));
      if (r.statusCode != 200) return null;
      final j = jsonDecode(r.body) as Map<String, dynamic>;
      final code = (j['version_code'] as num?)?.toInt() ?? 0;
      if (code <= current) return null;
      return UpdateInfo(j['version_name'] as String? ?? '', code,
          j['download_url'] as String? ?? '$_store/apps/$_package/latest/download', j['checksum'] as String?);
    } catch (_) {
      return null;
    }
  }

  /// Downloads the new version (reusing an earlier complete download), checks it is intact, and
  /// opens Android's installer.
  static Future<void> downloadAndInstall(UpdateInfo info, {void Function(double)? onProgress}) async {
    final dir = await getTemporaryDirectory();
    final apk = File('${dir.path}/m2-update-${info.versionCode}.apk');
    if (!await apk.exists() || !await _intact(apk, info.checksum)) {
      final part = File('${apk.path}.part');
      final client = http.Client();
      try {
        final resp = await client.send(http.Request('GET', Uri.parse(info.downloadUrl))..headers.addAll(_headers));
        if (resp.statusCode != 200) throw Exception('download failed (${resp.statusCode})');
        final sink = part.openWrite();
        final total = resp.contentLength ?? 0;
        var got = 0;
        await for (final chunk in resp.stream) {
          sink.add(chunk);
          got += chunk.length;
          if (total > 0) onProgress?.call(got / total);
        }
        await sink.close();
      } finally {
        client.close();
      }
      if (!await _intact(part, info.checksum)) {
        await part.delete();
        throw Exception('download damaged');
      }
      await part.rename(apk.path);
    }
    // Older downloads are no longer needed.
    for (final f in dir.listSync().whereType<File>()) {
      if (f.path.contains('m2-update-') && f.path != apk.path) f.deleteSync();
    }
    await _channel.invokeMethod('installApk', {'path': apk.path});
  }

  static Future<bool> _intact(File f, String? checksum) async {
    if (checksum == null || checksum.isEmpty) return true;
    return sha256.convert(await f.readAsBytes()).toString().toLowerCase() == checksum.toLowerCase();
  }
}
