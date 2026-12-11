import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../config.dart';
import 'auth.dart';

const docType = 'application/vnd.mendeley-document.1+json';
const annType = 'application/vnd.mendeley-annotation.1+json';
const folderType = 'application/vnd.mendeley-folder.1+json';
const fileType = 'application/vnd.mendeley-file.1+json';
const groupType = 'application/vnd.mendeley-group-list+json';
const profileType = 'application/vnd.mendeley-profiles.1+json';

class ApiError implements Exception {
  ApiError(this.status, this.body);
  final int status;
  final String body;
  @override
  String toString() => 'Mendeley answered $status';
}

/// Thin client for the Mendeley API. Every request carries M2's identity (Mendeley's firewall
/// refuses anonymous clients).
class Mendeley {
  Mendeley._();
  static final instance = Mendeley._();

  /// Tests only: Mendeley carries out the next create, but its answer never reaches the tablet
  /// (as when the connection drops mid-request).
  /// 'post' for the next create, 'upload' for the next PDF upload.
  static String? testLoseNextReply;

  void _maybeLoseReply(String kind) {
    if (testLoseNextReply != kind) return;
    testLoseNextReply = null;
    throw const SocketException('test: reply lost');
  }
  final _client = http.Client();

  Future<Map<String, String>> _headers([String? accept, String? contentType]) async => {
        'Authorization': 'Bearer ${await Auth.instance.accessToken()}',
        'User-Agent': Config.userAgent,
        'Accept': ?accept,
        'Content-Type': ?contentType,
      };

  Uri _uri(String path, [Map<String, String>? q]) => Uri.parse('${Config.apiBase}$path').replace(queryParameters: q);

  static const _timeout = Duration(seconds: 45);

  Future<http.Response> _check(Future<http.Response> f) async {
    final r = await f.timeout(_timeout);
    if (r.statusCode >= 300) throw ApiError(r.statusCode, r.body);
    return r;
  }

  Future<dynamic> getJson(String path, String accept, [Map<String, String>? q]) async {
    final r = await _check(_client.get(_uri(path, q), headers: await _headers(accept)));
    return jsonDecode(utf8.decode(r.bodyBytes));
  }

  /// Follows Mendeley's paging (Link: rel="next") and returns every item.
  Future<List<Map<String, dynamic>>> getAll(String path, String accept, [Map<String, String>? q]) async {
    final out = <Map<String, dynamic>>[];
    Uri? next = _uri(path, {'limit': '200', ...?q}); // 200 is the most every endpoint accepts
    while (next != null) {
      final r = await _check(_client.get(next, headers: await _headers(accept)));
      out.addAll((jsonDecode(utf8.decode(r.bodyBytes)) as List).cast<Map<String, dynamic>>());
      next = _nextLink(r.headers['link']);
    }
    return out;
  }

  Uri? _nextLink(String? link) {
    if (link == null) return null;
    for (final part in link.split(',')) {
      if (part.contains('rel="next"')) {
        final m = RegExp(r'<([^>]+)>').firstMatch(part);
        if (m != null) return Uri.parse(m.group(1)!);
      }
    }
    return null;
  }

  /// Sends a change. If no answer comes in time the connection is cut, so the change cannot reach
  /// Mendeley later, after a newer one sent on a retry.
  Future<http.Response> _write(String method, Uri uri, Map<String, String> headers, [Object? body]) async {
    final req = http.AbortableRequest(method, uri, abortTrigger: Future<void>.delayed(_timeout))..headers.addAll(headers);
    if (body is String) req.body = body;
    if (body is List<int>) req.bodyBytes = body;
    try {
      return await http.Response.fromStream(await _client.send(req));
    } on http.RequestAbortedException {
      throw TimeoutException('no answer from Mendeley');
    }
  }

  Future<Map<String, dynamic>> post(String path, String type, Map<String, dynamic> body) async {
    final r = await _check(_write('POST', _uri(path), await _headers(type, type), jsonEncode(body)));
    _maybeLoseReply('post');
    return r.body.isEmpty ? {} : jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> patch(String path, String type, Map<String, dynamic> body) async {
    final r = await _check(_write('PATCH', _uri(path), await _headers(type, type), jsonEncode(body)));
    return r.body.isEmpty ? {} : jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
  }

  Future<void> delete(String path) async {
    final r = await _write('DELETE', _uri(path), await _headers());
    if (r.statusCode >= 300 && r.statusCode != 404) throw ApiError(r.statusCode, r.body);
  }

  Future<void> postEmpty(String path) async {
    await _check(_write('POST', _uri(path), await _headers()));
  }

  Future<void> addToFolder(String folderId, String docId, {String? groupId}) async {
    await _check(_write('POST', _uri('/folders/$folderId/documents'), await _headers(null, docType), jsonEncode({'id': docId})));
  }

  /// Downloads a PDF. Mendeley answers with a redirect to a storage link; the sign-in header must
  /// not be sent there, or the storage service refuses the request.
  Future<void> downloadFile(String fileId, File target) async {
    final req = http.Request('GET', _uri('/files/$fileId'))
      ..followRedirects = false
      ..headers.addAll(await _headers());
    final first = await _client.send(req).timeout(_timeout);
    await first.stream.drain<void>();
    final location = first.headers['location'];
    if (first.statusCode < 300 || first.statusCode >= 400 || location == null) {
      throw ApiError(first.statusCode, 'no download link');
    }
    final second = await _client
        .send(http.Request('GET', Uri.parse(location))..headers['User-Agent'] = Config.userAgent)
        .timeout(_timeout);
    if (second.statusCode != 200) throw ApiError(second.statusCode, 'download failed');
    final tmp = File('${target.path}.part');
    final sink = tmp.openWrite();
    await second.stream.pipe(sink);
    await tmp.rename(target.path);
  }

  Future<Map<String, dynamic>> uploadFile(String docId, File file, String fileName) async {
    final r = await _check(_client.post(_uri('/files'),
        headers: {
          ...await _headers(fileType, 'application/pdf'),
          'Content-Disposition': 'attachment; filename="${fileName.replaceAll('"', '')}"',
          'Link': '<${Config.apiBase}/documents/$docId>; rel="document"',
        },
        body: await file.readAsBytes()));
    _maybeLoseReply('upload');
    return jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
  }

  Future<List<Map<String, dynamic>>> searchCatalog(String query) async =>
      ((await getJson('/search/catalog', docType, {'query': query, 'limit': '25', 'view': 'bib'})) as List)
          .cast<Map<String, dynamic>>();

  Future<Map<String, dynamic>?> lookupDoi(String doi) async {
    try {
      final l = await getJson('/catalog', docType, {'doi': doi, 'view': 'bib'}) as List;
      return l.isEmpty ? null : l.first as Map<String, dynamic>;
    } on ApiError catch (e) {
      if (e.status == 404) return null;
      rethrow;
    }
  }
}
