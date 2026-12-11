import '../data/db.dart';
import '../data/library.dart';
import 'demo.dart';

/// A search log shared by M2 and Claude Code, kept in the person's Mendeley library so both write
/// to the same place: one entry titled "Search log" with the tag "search-log", whose Notes hold one
/// line per search:
///   • 2026-12-12 14:03 | M2 | Scopus | TITLE-ABS-KEY(brand equity) AND PUBYEAR > 2015 | sort: relevance | 6738 results
/// Papers added from a search also get, at the top of their own Notes:
///   Found: 2026-12-12 14:03 | M2 | Scopus | <search> | 3rd of 6738
/// The format is written down in CLAUDE.md for Claude Code. Not used in the sample library.
class SearchLog {
  static const tag = 'search-log';
  static const title = 'Search log';

  static String _stamp() {
    final n = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${n.year}-${two(n.month)}-${two(n.day)} ${two(n.hour)}:${two(n.minute)}';
  }

  /// The log entry: remembered by its id; found again by its tag (a fixed marker both tools use),
  /// or made the first time.
  static String _entry() {
    final db = Db.instance;
    final known = db.meta('search_log_doc');
    if (known != null && db.document(known) != null) return known;
    final found = db.documents(view: 'tag:$tag').where((d) => d['group_id'] == null).firstOrNull;
    final id = found?['id'] as String? ??
        Library.instance.addDocument({
          'title': title,
          'type': 'generic',
          'tags': [tag],
          'abstract': 'Every literature search made with M2 or Claude Code, one line each (date | tool | database | '
              'search | filters | results). Papers added from a search have a "Found:" line in their own notes.',
        });
    db.setMeta('search_log_doc', id);
    return id;
  }

  /// Adds a line for one search (a new search, not paging through its results).
  static void search({required String database, required String query, String? filters, required int results}) {
    if (Demo.active) return;
    final id = _entry();
    final line = '• ${_stamp()} | M2 | $database | $query${filters == null || filters.isEmpty ? '' : ' | $filters'} | $results results';
    final old = (Library.instance.generalNote(id)?['text'] as String?)?.trimRight() ?? '';
    Library.instance.setGeneralNote(id, old.isEmpty ? line : '$old\n$line');
  }

  /// Puts a "Found:" line at the top of a newly added paper's notes.
  static void found(String docId, {required String database, required String query, required int rank, required int results}) {
    if (Demo.active) return;
    final line = 'Found: ${_stamp()} | M2 | $database | $query | ${_ordinal(rank)} of $results';
    final old = (Library.instance.generalNote(docId)?['text'] as String?) ?? '';
    Library.instance.setGeneralNote(docId, old.trim().isEmpty ? line : '$line\n$old');
  }

  static String _ordinal(int n) {
    final s = (n % 100 >= 11 && n % 100 <= 13) ? 'th' : const {1: 'st', 2: 'nd', 3: 'rd'}[n % 10] ?? 'th';
    return '$n$s';
  }
}
