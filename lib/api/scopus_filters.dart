import 'dart:convert';

import '../data/db.dart';

/// The Scopus filters (as on the Scopus website's "Refine results"), turned into Scopus query terms.
/// Kept on the tablet so the next search starts with the same filters.
class ScopusFilters {
  ScopusFilters();

  /// Where plain words are searched.
  static const searchFields = ['TITLE-ABS-KEY', 'TITLE', 'ABS', 'KEY', 'AUTHOR-NAME', 'SRCTITLE', 'AFFIL', 'ALL'];
  static const docTypes = ['ar', 're', 'cp', 'ch', 'bk', 'ed', 'le', 'no', 'sh', 'dp', 'er'];
  static const sourceTypes = ['j', 'b', 'k', 'p', 'd'];
  static const subjects = [
    'AGRI', 'ARTS', 'BIOC', 'BUSI', 'CENG', 'CHEM', 'COMP', 'DECI', 'DENT', 'EART', 'ECON', 'ENER', 'ENGI', 'ENVI',
    'HEAL', 'IMMU', 'MATE', 'MATH', 'MEDI', 'NEUR', 'NURS', 'PHAR', 'PHYS', 'PSYC', 'SOCI', 'VETE', 'MULT',
  ];
  static const languages = [
    'english', 'chinese', 'spanish', 'german', 'french', 'japanese', 'portuguese', 'russian', 'korean', 'italian',
  ];
  static const sorts = ['relevancy', '-citedby-count', '-coverDate', '+coverDate'];

  String searchIn = 'TITLE-ABS-KEY';
  String sort = 'relevancy';
  int? yearFrom, yearTo;
  Set<String> docType = {}, sourceType = {}, subject = {}, language = {};
  bool openAccessOnly = false, finalOnly = false;
  String sourceTitle = '', author = '', affiliation = '', country = '', keyword = '', funder = '';

  /// Number of filters in use (shown on the Filters button).
  int get count => [
        yearFrom != null || yearTo != null,
        docType.isNotEmpty,
        sourceType.isNotEmpty,
        subject.isNotEmpty,
        language.isNotEmpty,
        openAccessOnly,
        finalOnly,
        sourceTitle.isNotEmpty,
        author.isNotEmpty,
        affiliation.isNotEmpty,
        country.isNotEmpty,
        keyword.isNotEmpty,
        funder.isNotEmpty,
      ].where((x) => x).length;

  static String _q(String s) => '"${s.replaceAll('"', ' ').trim()}"';
  static String _any(String field, Iterable<String> values) =>
      '(${values.map((v) => '$field($v)').join(' OR ')})';

  /// The whole Scopus query: the typed words (or a query typed in Scopus's own syntax) plus filters.
  String query(String text) {
    final s = text.trim();
    final advanced = RegExp(r'[A-Z-]{3,}\s*\(').hasMatch(s);
    final parts = <String>[
      if (s.isNotEmpty) advanced ? '($s)' : '$searchIn(${s.replaceAll(')', ' ').replaceAll('(', ' ')})',
      if (yearFrom != null) 'PUBYEAR > ${yearFrom! - 1}',
      if (yearTo != null) 'PUBYEAR < ${yearTo! + 1}',
      if (docType.isNotEmpty) _any('DOCTYPE', docType),
      if (sourceType.isNotEmpty) _any('SRCTYPE', sourceType),
      if (subject.isNotEmpty) _any('SUBJAREA', subject),
      if (language.isNotEmpty) _any('LANGUAGE', language),
      if (openAccessOnly) 'OPENACCESS(1)',
      if (finalOnly) 'PUBSTAGE(final)',
      if (sourceTitle.isNotEmpty) 'SRCTITLE(${_q(sourceTitle)})',
      if (author.isNotEmpty) 'AUTHOR-NAME(${_q(author)})',
      if (affiliation.isNotEmpty) 'AFFIL(${_q(affiliation)})',
      if (country.isNotEmpty) 'AFFILCOUNTRY(${_q(country)})',
      if (keyword.isNotEmpty) 'KEY(${_q(keyword)})',
      if (funder.isNotEmpty) 'FUND-SPONSOR(${_q(funder)})',
    ];
    return parts.join(' AND ');
  }

  Map<String, dynamic> toJson() => {
        'searchIn': searchIn,
        'sort': sort,
        'yearFrom': yearFrom,
        'yearTo': yearTo,
        'docType': docType.toList(),
        'sourceType': sourceType.toList(),
        'subject': subject.toList(),
        'language': language.toList(),
        'openAccessOnly': openAccessOnly,
        'finalOnly': finalOnly,
        'sourceTitle': sourceTitle,
        'author': author,
        'affiliation': affiliation,
        'country': country,
        'keyword': keyword,
        'funder': funder,
      };

  static ScopusFilters fromJson(Map j) {
    Set<String> set(String k) => {...((j[k] as List?) ?? const []).cast<String>()};
    String str(String k) => (j[k] as String?) ?? '';
    return ScopusFilters()
      ..searchIn = searchFields.contains(j['searchIn']) ? j['searchIn'] as String : 'TITLE-ABS-KEY'
      ..sort = sorts.contains(j['sort']) ? j['sort'] as String : 'relevancy'
      ..yearFrom = (j['yearFrom'] as num?)?.toInt()
      ..yearTo = (j['yearTo'] as num?)?.toInt()
      ..docType = set('docType')
      ..sourceType = set('sourceType')
      ..subject = set('subject')
      ..language = set('language')
      ..openAccessOnly = j['openAccessOnly'] == true
      ..finalOnly = j['finalOnly'] == true
      ..sourceTitle = str('sourceTitle')
      ..author = str('author')
      ..affiliation = str('affiliation')
      ..country = str('country')
      ..keyword = str('keyword')
      ..funder = str('funder');
  }

  ScopusFilters copy() => fromJson(toJson());

  static ScopusFilters load() {
    try {
      final s = Db.instance.meta('scopus_filters');
      return s == null ? ScopusFilters() : fromJson(jsonDecode(s) as Map);
    } catch (_) {
      return ScopusFilters();
    }
  }

  void save() => Db.instance.setMeta('scopus_filters', jsonEncode(toJson()));
}
