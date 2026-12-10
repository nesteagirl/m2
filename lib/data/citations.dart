/// Reference formatting and export. The styles follow the published style guides; they are not
/// company decisions.
const documentTypes = [
  'journal', 'book', 'book_section', 'conference_proceedings', 'thesis', 'report', 'working_paper', 'generic',
  'magazine_article', 'newspaper_article', 'web_page', 'encyclopedia_article', 'patent', 'computer_program',
  'case', 'statute', 'bill', 'hearing', 'film', 'television_broadcast',
];

class Citations {
  static const styles = ['apa', 'harvard', 'vancouver', 'ieee', 'chicago', 'mla'];

  static List<Map> _authors(Map d) => ((d['authors'] as List?) ?? const []).cast<Map>();
  static String _s(Object? v) => v == null ? '' : '$v'.trim();
  static String? _doi(Map d) => (d['identifiers'] as Map?)?['doi'] as String?;

  static String _initials(String? first, {bool dots = true, bool spaced = true}) {
    if (first == null || first.trim().isEmpty) return '';
    final parts = first.trim().split(RegExp(r'[\s.]+')).where((p) => p.isNotEmpty);
    return parts
        .map((p) => p.split('-').map((h) => h.isEmpty ? '' : '${h[0].toUpperCase()}${dots ? '.' : ''}').join('-'))
        .join(spaced ? ' ' : '');
  }

  static String _join(List<String> names, String and, {String sep = ', ', bool oxford = true}) {
    if (names.isEmpty) return '';
    if (names.length == 1) return names.first;
    final head = names.sublist(0, names.length - 1).join(sep);
    return '$head${oxford && names.length > 2 ? sep.trim() : ''} $and ${names.last}';
  }

  static String _end(String s) => s.isEmpty ? s : (RegExp(r'[.?!]$').hasMatch(s) ? s : '$s.');

  static String format(Map d, String style) {
    final a = _authors(d);
    final title = _s(d['title']);
    final source = _s(d['source']);
    final year = _s(d['year']);
    final vol = _s(d['volume']);
    final issue = _s(d['issue']);
    final pages = _s(d['pages']);
    final doi = _doi(d);
    final isArticle = const {'journal', 'magazine_article', 'newspaper_article', 'conference_proceedings'}.contains(d['type']);
    final publisher = _s(d['publisher']);
    switch (style) {
      case 'apa':
        final names = a.map((x) => [_s(x['last_name']), _initials(x['first_name'] as String?)].where((s) => s.isNotEmpty).join(', ')).toList();
        final au = names.length > 20
            ? '${names.take(19).join(', ')}, ... ${names.last}'
            : names.length < 2
                ? names.join()
                : '${names.sublist(0, names.length - 1).join(', ')}, & ${names.last}';
        final where = isArticle
            ? [source, [vol, if (issue.isNotEmpty) '($issue)'].join(''), pages].where((s) => s.isNotEmpty).join(', ')
            : publisher;
        return [
          if (au.isNotEmpty) _end(au),
          '(${year.isEmpty ? 'n.d.' : year}).',
          _end(title),
          if (where.isNotEmpty) _end(where),
          if (doi != null) 'https://doi.org/$doi',
        ].join(' ');
      case 'harvard':
        final names = a.map((x) => [_s(x['last_name']), _initials(x['first_name'] as String?, spaced: false)].where((s) => s.isNotEmpty).join(', ')).toList();
        return [
          _join(names, 'and', oxford: false),
          '(${year.isEmpty ? 'n.d.' : year})',
          isArticle ? "'$title'," : '$title.',
          if (isArticle && source.isNotEmpty) '$source${vol.isNotEmpty ? ', $vol' : ''}${issue.isNotEmpty ? '($issue)' : ''}${pages.isNotEmpty ? ', pp. $pages' : ''}.',
          if (!isArticle && publisher.isNotEmpty) '$publisher.',
          if (doi != null) 'doi:$doi.',
        ].where((s) => s.isNotEmpty).join(' ');
      case 'vancouver':
        final names = a.map((x) => '${_s(x['last_name'])} ${_initials(x['first_name'] as String?, dots: false, spaced: false)}'.trim()).toList();
        final au = names.length > 6 ? '${names.take(6).join(', ')}, et al' : names.join(', ');
        return [
          if (au.isNotEmpty) '$au.',
          _end(title),
          if (source.isNotEmpty) '$source.',
          '$year${vol.isNotEmpty ? ';$vol' : ''}${issue.isNotEmpty ? '($issue)' : ''}${pages.isNotEmpty ? ':$pages' : ''}.',
          if (doi != null) 'doi:$doi',
        ].join(' ');
      case 'ieee':
        final names = a.map((x) => '${_initials(x['first_name'] as String?)} ${_s(x['last_name'])}'.trim()).toList();
        final au = names.length > 6 ? '${names.first} et al.' : _join(names, 'and');
        return [
          if (au.isNotEmpty) '$au,',
          '"$title,"',
          if (source.isNotEmpty) '$source,',
          if (vol.isNotEmpty) 'vol. $vol,',
          if (issue.isNotEmpty) 'no. $issue,',
          if (pages.isNotEmpty) 'pp. $pages,',
          '$year${doi != null ? ',' : '.'}',
          if (doi != null) 'doi: $doi.',
        ].join(' ');
      case 'chicago':
        final names = <String>[
          for (var i = 0; i < a.length; i++)
            i == 0
                ? [_s(a[i]['last_name']), _s(a[i]['first_name'])].where((s) => s.isNotEmpty).join(', ')
                : '${_s(a[i]['first_name'])} ${_s(a[i]['last_name'])}'.trim(),
        ];
        final au = names.length > 10
            ? '${names.take(7).join(', ')}, et al'
            : names.length == 2
                ? '${names[0]}, and ${names[1]}' // the first name is inverted, so a comma comes before "and"
                : _join(names, 'and');
        return [
          if (au.isNotEmpty) _end(au),
          isArticle ? '"${_end(title)}"' : _end(title),
          if (isArticle && source.isNotEmpty) '$source $vol${issue.isNotEmpty ? ', no. $issue' : ''} ($year)${pages.isNotEmpty ? ': $pages' : ''}.',
          if (!isArticle) '${publisher.isNotEmpty ? '$publisher, ' : ''}$year.',
          if (doi != null) 'https://doi.org/$doi.',
        ].join(' ');
      case 'mla':
        final first = a.isEmpty ? '' : [_s(a[0]['last_name']), _s(a[0]['first_name'])].where((s) => s.isNotEmpty).join(', ');
        final au = a.length > 2
            ? '$first, et al'
            : a.length == 2
                ? '$first, and ${_s(a[1]['first_name'])} ${_s(a[1]['last_name'])}'.trim()
                : first;
        return [
          if (au.isNotEmpty) _end(au),
          isArticle ? '"${_end(title)}"' : _end(title),
          [
            if (source.isNotEmpty) source,
            if (vol.isNotEmpty) 'vol. $vol',
            if (issue.isNotEmpty) 'no. $issue',
            if (year.isNotEmpty) year,
            if (pages.isNotEmpty) 'pp. $pages',
          ].join(', ').let((s) => s.isEmpty ? '' : '$s.'),
          if (doi != null) 'https://doi.org/$doi.',
        ].where((s) => s.isNotEmpty).join(' ');
    }
    return title;
  }

  static String _key(Map d) {
    final last = _authors(d).firstOrNull?['last_name'] as String? ?? 'anon';
    final word = _s(d['title']).split(RegExp(r'\W+')).firstWhere((w) => w.length > 3, orElse: () => '');
    return '${last.replaceAll(RegExp(r'[^A-Za-z]'), '')}${_s(d['year'])}${word.toLowerCase()}';
  }

  static String _bibType(Object? t) => switch (t) {
        'journal' || 'magazine_article' || 'newspaper_article' => 'article',
        'book' => 'book',
        'book_section' => 'incollection',
        'conference_proceedings' => 'inproceedings',
        'thesis' => 'phdthesis',
        'report' || 'working_paper' => 'techreport',
        _ => 'misc',
      };

  static String bibtex(Map d) {
    String esc(String s) => s.replaceAll('{', r'\{').replaceAll('}', r'\}');
    final type = _bibType(d['type']);
    final fields = <String, String>{
      'author': _authors(d).map((x) => [_s(x['last_name']), _s(x['first_name'])].where((s) => s.isNotEmpty).join(', ')).join(' and '),
      'title': _s(d['title']),
      if (type == 'article') 'journal': _s(d['source']) else if (type == 'inproceedings' || type == 'incollection') 'booktitle': _s(d['source']),
      'year': _s(d['year']),
      'volume': _s(d['volume']),
      'number': _s(d['issue']),
      'pages': _s(d['pages']).replaceAll(RegExp(r'\s*[-–]\s*'), '--'),
      'publisher': _s(d['publisher']),
      'doi': _doi(d) ?? '',
      'abstract': _s(d['abstract']),
      'keywords': ((d['tags'] as List?) ?? const []).join(', '),
    }..removeWhere((k, v) => v.isEmpty);
    return '@$type{${_key(d)},\n${fields.entries.map((e) => '  ${e.key} = {${esc(e.value)}}').join(',\n')}\n}';
  }

  static String ris(Map d) {
    final ty = switch (d['type']) {
      'journal' => 'JOUR',
      'book' => 'BOOK',
      'book_section' => 'CHAP',
      'conference_proceedings' => 'CONF',
      'thesis' => 'THES',
      'report' || 'working_paper' => 'RPRT',
      'magazine_article' => 'MGZN',
      'newspaper_article' => 'NEWS',
      'web_page' => 'ELEC',
      'patent' => 'PAT',
      _ => 'GEN',
    };
    final pages = _s(d['pages']).split(RegExp(r'\s*[-–]+\s*'));
    final lines = <String>[
      'TY  - $ty',
      for (final a in _authors(d)) 'AU  - ${[_s(a['last_name']), _s(a['first_name'])].where((s) => s.isNotEmpty).join(', ')}',
      if (_s(d['title']).isNotEmpty) 'TI  - ${_s(d['title'])}',
      if (_s(d['source']).isNotEmpty) 'T2  - ${_s(d['source'])}',
      if (_s(d['year']).isNotEmpty) 'PY  - ${_s(d['year'])}',
      if (_s(d['volume']).isNotEmpty) 'VL  - ${_s(d['volume'])}',
      if (_s(d['issue']).isNotEmpty) 'IS  - ${_s(d['issue'])}',
      if (pages.first.isNotEmpty) 'SP  - ${pages.first}',
      if (pages.length > 1) 'EP  - ${pages.last}',
      if (_doi(d) != null) 'DO  - ${_doi(d)}',
      if (_s(d['abstract']).isNotEmpty) 'AB  - ${_s(d['abstract'])}',
      for (final t in (d['tags'] as List?) ?? const []) 'KW  - $t',
      'ER  - ',
    ];
    return lines.join('\n');
  }
}

extension _Let<T> on T {
  R let<R>(R Function(T) f) => f(this);
}
