import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import '../config.dart';
import '../data/db.dart';
import 'scopus_filters.dart';

class ScopusError implements Exception {
  ScopusError(this.status);
  final int status;
}

/// Searching Scopus with the person's own Scopus key (entered in M2's menu, kept only on this
/// tablet). Results are turned into Mendeley-shaped papers so they can be added like any other.
class Scopus {
  Scopus._();
  static final instance = Scopus._();
  static const _storage = FlutterSecureStorage();
  static const _keyName = 'scopus_key';
  static const _tokenName = 'scopus_insttoken';

  String? _key;
  bool _loaded = false;

  Future<String?> key() async {
    if (!_loaded) {
      _key = await _storage.read(key: _keyName);
      _loaded = true;
    }
    return _key;
  }

  Future<void> setKey(String? k) async {
    _key = (k == null || k.trim().isEmpty) ? null : k.trim();
    _loaded = true;
    _key == null ? await _storage.delete(key: _keyName) : await _storage.write(key: _keyName, value: _key);
  }

  /// An institution token (InstToken) the person's university may give them; optional.
  Future<String?> instToken() => _storage.read(key: _tokenName);

  Future<void> setInstToken(String? v) async {
    v = v?.trim();
    (v == null || v.isEmpty) ? await _storage.delete(key: _tokenName) : await _storage.write(key: _tokenName, value: v);
  }

  Future<Map<String, String>> _headers(String key) async => {
        'X-ELS-APIKey': key,
        'X-ELS-Insttoken': ?await instToken(),
        'Accept': 'application/json',
        'User-Agent': Config.userAgent,
      };

  /// What the key may do: 'full' (abstracts and filter counts, through an institution), 'basic'
  /// (titles, authors, journals, citation counts), 'refused' (key not accepted) or 'offline'.
  /// Remembered on the tablet, so searches ask for abstracts only when allowed.
  Future<String> checkAccess() async {
    final k = await key();
    if (k == null) return 'refused';
    Future<int> probe(String view) async {
      final uri = Uri.https('api.elsevier.com', '/content/search/scopus', {'query': 'TITLE(review)', 'count': '1', 'view': view});
      return (await http.get(uri, headers: await _headers(k)).timeout(const Duration(seconds: 20))).statusCode;
    }

    String result;
    try {
      final basic = await probe('STANDARD');
      result = basic != 200 ? 'refused' : (await probe('COMPLETE')) == 200 ? 'full' : 'basic';
    } catch (_) {
      return 'offline';
    }
    Db.instance.setMeta('scopus_access', result);
    return result;
  }

  /// The article's full-text PDF from Elsevier (ScienceDirect), if this key (and institution token)
  /// is entitled to it. Elsevier answers non-entitled requests with only the first page; the caller
  /// checks the page count.
  Future<List<int>?> fullTextPdf(String doi) async {
    final k = await key();
    if (k == null) return null;
    final uri = Uri.parse('https://api.elsevier.com/content/article/doi/${Uri.encodeComponent(doi)}');
    final r = await http
        .get(uri, headers: {...await _headers(k), 'Accept': 'application/pdf'})
        .timeout(const Duration(seconds: 60));
    if (r.statusCode != 200 || r.bodyBytes.length < 4) return null;
    return String.fromCharCodes(r.bodyBytes.take(4)) == '%PDF' ? r.bodyBytes : null;
  }

  bool get fullAccess => Db.instance.meta('scopus_access') == 'full';

  Future<({List<Map<String, dynamic>> results, int total})> search(String text, ScopusFilters filters,
      {int start = 0}) async {
    final k = await key();
    if (k == null) throw ScopusError(401);
    final uri = Uri.https('api.elsevier.com', '/content/search/scopus', {
      'query': filters.query(text),
      'count': '25',
      'start': '$start',
      'view': fullAccess ? 'COMPLETE' : 'STANDARD',
      if (filters.sort != 'relevancy') 'sort': filters.sort,
    });
    final r = await http
        .get(uri, headers: await _headers(k))
        .timeout(const Duration(seconds: 30));
    if (r.statusCode != 200) throw ScopusError(r.statusCode);
    final sr = (jsonDecode(r.body) as Map)['search-results'] as Map;
    final total = int.tryParse('${sr['opensearch:totalResults']}') ?? 0;
    final entries = ((sr['entry'] as List?) ?? const []).cast<Map>().where((e) => e['error'] == null);
    return (results: entries.map(_toPaper).toList(), total: total);
  }

  static Map<String, dynamic> _toPaper(Map e) {
    final creator = (e['dc:creator'] as String?)?.trim();
    // Scopus gives the first author as "Last F.M." in this view.
    Map<String, dynamic>? author;
    if (creator != null && creator.isNotEmpty) {
      final parts = creator.split(' ');
      author = {'last_name': parts.first, if (parts.length > 1) 'first_name': parts.sublist(1).join(' ')};
    }
    final year = int.tryParse(((e['prism:coverDate'] as String?) ?? '').split('-').first);
    final eid = e['eid'] as String?;
    final type = switch (e['prism:aggregationType']) {
      'Book' => 'book',
      'Book Series' => 'book_section',
      'Conference Proceeding' => 'conference_proceedings',
      _ => 'journal',
    };
    return {
      'title': e['dc:title'],
      'type': type,
      'authors': [?author],
      'source': e['prism:publicationName'],
      'year': ?year,
      'volume': e['prism:volume'],
      'issue': e['prism:issueIdentifier'],
      'pages': e['prism:pageRange'],
      'abstract': e['dc:description'],
      'identifiers': {
        'doi': ?e['prism:doi'],
        'issn': ?e['prism:issn'],
        'scopus': ?eid,
      },
      // Shown in the results only; not saved to Mendeley.
      '_cited_by': int.tryParse('${e['citedby-count']}'),
      '_open_access': e['openaccessFlag'] == true || e['openaccess'] == '1',
      '_eissn': e['prism:eIssn'],
    }..removeWhere((k, v) => v == null);
  }
}
