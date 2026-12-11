import 'dart:convert';

import '../data/db.dart';

/// Journal-quality lists the person imports themselves (AJG/ABS and VHB, saved as CSV). They are
/// not included in M2: their publishers' terms apply. Kept on the tablet only.
///
/// Ratings are compared on one scale: 1, 2, 3, 4, 4* (AJG); VHB D, C, B, A, A+ count as 1 to 4*.
class Rankings {
  static const levels = ['1', '2', '3', '4', '4*'];
  static const _vhb = {'D': 0, 'C': 1, 'B': 2, 'A': 3, 'A+': 4};
  static const _ajg = {'1': 0, '2': 1, '3': 2, '4': 3, '4*': 4};

  /// Position on the common scale (0 = 1/D … 4 = 4*/A+), or null if not a rating.
  static int? level(String scheme, String rating) =>
      scheme == 'VHB' ? _vhb[rating.trim().toUpperCase()] : _ajg[rating.trim()];

  static String normIssn(String s) => s.replaceAll(RegExp(r'[^0-9Xx]'), '').toUpperCase();
  static String normTitle(String s) =>
      s.toLowerCase().replaceAll('&', 'and').replaceAll(RegExp(r'^the\s+'), '').replaceAll(RegExp(r'[^a-z0-9]'), '');

  /// Reads a ranking list. Finds the title, ISSN and rating columns by their names, and whether it
  /// is AJG or VHB from the file name, the column names or the ratings themselves. Throws
  /// FormatException with a plain reason if the file can't be used.
  static ({String scheme, List<({String title, List<String> issns, String rating})> rows}) parse(
      String content, String fileName) {
    final lines = const LineSplitter().convert(content.replaceFirst('﻿', '')).where((l) => l.trim().isNotEmpty).toList();
    if (lines.length < 2) throw const FormatException('empty');
    final sep = [',', ';', '\t'].reduce((a, b) => lines.first.split(a).length >= lines.first.split(b).length ? a : b);
    List<String> cells(String l) {
      final out = <String>[];
      final b = StringBuffer();
      var quoted = false;
      for (var i = 0; i < l.length; i++) {
        final c = l[i];
        if (c == '"') {
          if (quoted && i + 1 < l.length && l[i + 1] == '"') {
            b.write('"');
            i++;
          } else {
            quoted = !quoted;
          }
        } else if (c == sep && !quoted) {
          out.add(b.toString().trim());
          b.clear();
        } else {
          b.write(c);
        }
      }
      out.add(b.toString().trim());
      return out;
    }

    final head = cells(lines.first).map((h) => h.toLowerCase()).toList();
    int col(bool Function(String) test) => head.indexWhere(test);
    final titleCol = col((h) => h.contains('title') || h == 'journal' || h.contains('journal name'));
    final issnCols = [for (var i = 0; i < head.length; i++) if (head[i].contains('issn')) i];
    var ratingCol = col((h) => h.contains('ajg') || h.contains('rating') || h.contains('grade') || h == 'abs' || h.contains('ranking'));
    if (titleCol < 0 || ratingCol < 0) throw const FormatException('columns');
    final body = lines.skip(1).map(cells).where((c) => c.length > ratingCol && c.length > titleCol).toList();
    final ratings = body.map((c) => c[ratingCol].toUpperCase()).toSet();
    final vhb = fileName.toLowerCase().contains('vhb') ||
        head.any((h) => h.contains('vhb')) ||
        (ratings.any((r) => r == 'A+' || r == 'B' || r == 'C' || r == 'D') && !ratings.contains('4*'));
    final scheme = vhb ? 'VHB' : 'AJG';
    final rows = [
      for (final c in body)
        if (level(scheme, c[ratingCol]) != null)
          (
            title: c[titleCol],
            issns: [for (final i in issnCols) if (i < c.length && normIssn(c[i]).length == 8) normIssn(c[i])],
            rating: scheme == 'VHB' ? c[ratingCol].toUpperCase() : c[ratingCol],
          ),
    ];
    if (rows.isEmpty) throw const FormatException('ratings');
    return (scheme: scheme, rows: rows);
  }

  /// Imports a list, replacing any earlier list of the same kind. Returns (kind, journals).
  static ({String scheme, int count}) import(String content, String fileName) {
    final p = parse(content, fileName);
    Db.instance.replaceRankings(p.scheme, [
      for (final r in p.rows) (title: normTitle(r.title), issns: r.issns, rating: r.rating),
    ]);
    Db.instance.setMeta('rankings_${p.scheme}', '${p.rows.length}|$fileName');
    Db.instance.changed();
    return (scheme: p.scheme, count: p.rows.length);
  }

  static void remove(String scheme) {
    Db.instance.replaceRankings(scheme, const []);
    Db.instance.setMeta('rankings_$scheme', null);
    Db.instance.changed();
  }

  /// Imported lists: kind → (journals, file name).
  static Map<String, ({int count, String file})> lists() => {
        for (final s in ['AJG', 'VHB'])
          if (Db.instance.meta('rankings_$s') case final v?)
            s: (count: int.tryParse(v.split('|').first) ?? 0, file: v.split('|').skip(1).join('|')),
      };

  /// A journal's ratings by ISSN (any of them), else by title: kind → rating.
  static Map<String, String> of({List<String?> issns = const [], String? title}) =>
      Db.instance.rankingFor([for (final i in issns) if (i != null && normIssn(i).length == 8) normIssn(i)],
          title == null ? null : normTitle(title));

  /// Highest position on the common scale among a journal's ratings (null if unrated).
  static int? best(Map<String, String> r) =>
      r.entries.map((e) => level(e.key, e.value)).whereType<int>().fold<int?>(null, (a, b) => a == null || b > a ? b : a);

  /// "AJG 4* · VHB A"
  static String label(Map<String, String> r) => [for (final s in ['AJG', 'VHB']) if (r[s] != null) '$s ${r[s]}'].join(' · ');
}
