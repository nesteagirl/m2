import 'package:pdfrx/pdfrx.dart';

import '../data/db.dart';
import '../data/library.dart';
import '../data/page_geometry.dart';

/// A highlighted passage and what it is about.
class Passage {
  Passage({required this.docId, required this.highlight, required this.note, required this.themes, required this.comment});
  final String docId;
  final Map<String, dynamic> highlight;
  final Map<String, dynamic>? note;
  final List<String> themes;
  final String comment;
  int get page => ((highlight['positions'] as List).first as Map)['page'] as int;
}

/// Themes: labels on highlighted passages (not on whole papers). Mendeley keeps no text on a
/// highlight, so a passage's themes and comment are kept in a small note pinned where the
/// highlight starts, written "[Theme: Partner control] [Theme: Cost] comment". It syncs like any
/// note and reads naturally in Mendeley Desktop.
class Themes {
  static final _marker = RegExp(r'\[Theme:\s*([^\]]+)\]\s*');

  static List<String> parse(String? text) => _marker.allMatches(text ?? '').map((m) => m[1]!.trim()).toList();
  static String strip(String? text) => (text ?? '').replaceAll(_marker, '').trim();
  static String compose(List<String> themes, String comment) =>
      [...themes.map((t) => '[Theme: $t]'), if (comment.trim().isNotEmpty) comment.trim()].join(' ');

  static Map<String, dynamic>? _start(Map<String, dynamic> a) {
    final p = a['positions'] as List?;
    return p == null || p.isEmpty ? null : Map<String, dynamic>.from(p.first as Map);
  }

  /// The note pinned to a highlight's start (within a point), if any.
  static Map<String, dynamic>? noteFor(Map<String, dynamic> highlight, List<Map<String, dynamic>> anns) {
    final h = _start(highlight);
    if (h == null) return null;
    final hx = ((h['top_left'] as Map)['x'] as num).toDouble(), hy = ((h['top_left'] as Map)['y'] as num).toDouble();
    for (final a in anns) {
      if (a['type'] != 'sticky_note') continue;
      final s = _start(a);
      if (s == null || s['page'] != h['page']) continue;
      final x = ((s['top_left'] as Map)['x'] as num).toDouble(), y = ((s['top_left'] as Map)['y'] as num).toDouble();
      if ((x - hx).abs() <= 1 && (y - hy).abs() <= 1) return a;
    }
    return null;
  }

  /// Notes that belong to a highlight (shown with it, not as separate notes).
  static Set<String> attachedNoteIds(List<Map<String, dynamic>> anns) => {
        for (final h in anns.where((a) => a['type'] == 'highlight'))
          if (noteFor(h, anns)?['id'] case final String id) id,
      };

  /// Sets a highlight's themes and comment: updates, creates or removes its pinned note. Themes are
  /// also added to the paper's tags, so one list of names serves both.
  static void set(Map<String, dynamic> highlight, List<String> themes, String comment) {
    final lib = Library.instance;
    final docId = highlight['document_id'] as String;
    final anns = Db.instance.annotations(docId);
    final note = noteFor(highlight, anns);
    final text = compose(themes, comment);
    if (note != null) {
      text.isEmpty ? lib.deleteAnnotation(note['id'] as String) : lib.updateAnnotation(note['id'] as String, {'text': text});
    } else if (text.isNotEmpty) {
      final s = _start(highlight)!;
      final tl = s['top_left'] as Map;
      final x = (tl['x'] as num).toDouble(), y = (tl['y'] as num).toDouble();
      lib.addAnnotation({
        'document_id': docId,
        'type': 'sticky_note',
        'text': text,
        'color': highlight['color'],
        'positions': [
          {'top_left': {'x': x, 'y': y}, 'bottom_right': {'x': x + 20, 'y': y - 20}, 'page': s['page']},
        ],
        'group_id': ?Db.instance.document(docId)?['group_id'],
      });
    }
    final d = Db.instance.document(docId);
    final tags = ((d?['tags'] as List?) ?? const []).cast<String>();
    final missing = themes.where((t) => !tags.contains(t)).toList();
    if (missing.isNotEmpty) lib.setTags(docId, [...tags, ...missing]);
  }

  /// Every themed passage in the library: theme → passages.
  static Map<String, List<Passage>> all() {
    final out = <String, List<Passage>>{};
    for (final e in Db.instance.pageAnnotationsByDocument().entries) {
      final id = e.key;
      final anns = e.value;
      for (final h in anns.where((a) => a['type'] == 'highlight')) {
        final note = noteFor(h, anns);
        final themes = parse(note?['text'] as String?);
        for (final t in themes) {
          (out[t] ??= []).add(Passage(docId: id, highlight: h, note: note, themes: themes, comment: strip(note?['text'] as String?)));
        }
      }
    }
    return out;
  }

  /// Theme names in use, then the library's tags, for quick choices.
  static List<String> choices() {
    final used = all().keys.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    final tags = Db.instance.tags().where((t) => !used.contains(t) && !t.startsWith('Archived: '));
    return [...used, ...tags];
  }

  /// The words under a highlight, read from the paper's PDF on the tablet (Mendeley stores only the
  /// boxes). Empty if the PDF is not on the tablet.
  static final _quotes = <String, String>{};
  static Future<String> quote(Passage p) async {
    final key = p.highlight['id'] as String;
    if (_quotes[key] case final q?) return q;
    final file = Db.instance.files(p.docId).where((f) => f['local_path'] != null).firstOrNull;
    if (file == null) return '';
    final doc = await PdfDocument.openFile(file['local_path'] as String);
    final words = <String>[];
    try {
      for (final pos in (p.highlight['positions'] as List).cast<Map>()) {
        final n = pos['page'] as int;
        if (n < 1 || n > doc.pages.length) continue;
        final page = doc.pages[n - 1];
        final r = PageGeometry.fromMendeley(pos, page);
        final text = await page.loadStructuredText(ensureLoaded: true);
        final buf = StringBuffer();
        for (var i = 0; i < text.charRects.length && i < text.fullText.length; i++) {
          final c = text.charRects[i];
          final cx = (c.left + c.right) / 2, cy = (c.top + c.bottom) / 2;
          if (cx >= r.left && cx <= r.right && cy <= r.top && cy >= r.bottom) buf.write(text.fullText[i]);
        }
        if (buf.isNotEmpty) words.add(buf.toString().trim());
      }
    } finally {
      await doc.dispose();
    }
    return _quotes[key] = words.join(' ').replaceAll(RegExp(r'\s+'), ' ');
  }
}
