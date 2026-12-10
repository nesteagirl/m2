import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import '../config.dart';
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

  Future<({List<Map<String, dynamic>> results, int total})> search(String text, ScopusFilters filters,
      {int start = 0}) async {
    final k = await key();
    if (k == null) throw ScopusError(401);
    final uri = Uri.https('api.elsevier.com', '/content/search/scopus', {
      'query': filters.query(text),
      'count': '25',
      'start': '$start',
      'view': 'STANDARD',
      if (filters.sort != 'relevancy') 'sort': filters.sort,
    });
    final r = await http
        .get(uri, headers: {'X-ELS-APIKey': k, 'Accept': 'application/json', 'User-Agent': Config.userAgent})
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
      'identifiers': {
        'doi': ?e['prism:doi'],
        'issn': ?e['prism:issn'],
        'scopus': ?eid,
      },
      // Shown in the results only; not saved to Mendeley.
      '_cited_by': int.tryParse('${e['citedby-count']}'),
      '_open_access': e['openaccessFlag'] == true || e['openaccess'] == '1',
    }..removeWhere((k, v) => v == null);
  }
}
