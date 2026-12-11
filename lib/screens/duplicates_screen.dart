import 'package:flutter/material.dart';

import '../data/db.dart';
import '../data/library.dart';
import '../l10n/strings.dart';
import 'library_screen.dart' show confirm;

/// Papers saved more than once: same DOI, or same title and year. Each copy shows what it has, so
/// the right one is kept; the others go to the Trash (recoverable), never deleted outright.
class DuplicatesScreen extends StatefulWidget {
  const DuplicatesScreen({super.key});
  @override
  State<DuplicatesScreen> createState() => _DuplicatesScreenState();
}

/// Groups of duplicate papers (each group has two or more).
List<List<Map<String, dynamic>>> findDuplicates() {
  String norm(String? s) => (s ?? '').toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
  final groups = <String, List<Map<String, dynamic>>>{};
  for (final d in Db.instance.documents(view: 'all')) {
    final doi = ((d['identifiers'] as Map?)?['doi'] as String?)?.trim().toLowerCase();
    final title = norm(d['title'] as String?);
    final key = doi != null && doi.isNotEmpty
        ? 'doi:$doi'
        : title.length >= 12
            ? 'title:$title:${d['year'] ?? ''}'
            : null;
    if (key != null) (groups[key] ??= []).add(d);
  }
  // A paper with a DOI and one without can still be the same: merge by title + year as well.
  final byTitle = <String, List<Map<String, dynamic>>>{};
  for (final g in groups.values) {
    for (final d in g) {
      final title = norm(d['title'] as String?);
      if (title.length >= 12) (byTitle['$title:${d['year'] ?? ''}'] ??= []).add(d);
    }
  }
  final seen = <String>{};
  final out = <List<Map<String, dynamic>>>[];
  for (final g in [...groups.values, ...byTitle.values]) {
    final ids = g.map((d) => d['id'] as String).toSet();
    if (ids.length < 2 || ids.every(seen.contains)) continue;
    seen.addAll(ids);
    out.add({for (final d in g) d['id']: d}.values.toList());
  }
  return out;
}

class _DuplicatesScreenState extends State<DuplicatesScreen> {
  @override
  Widget build(BuildContext context) {
    final t = Strings.of(context);
    final theme = Theme.of(context);
    final groups = findDuplicates();
    final anns = Db.instance.pageAnnotationsByDocument();
    return Scaffold(
      appBar: AppBar(title: Text(t['dup.title'])),
      body: groups.isEmpty
          ? Center(child: Text(t['dup.none'], style: TextStyle(color: theme.colorScheme.outline)))
          : ListView(padding: const EdgeInsets.all(16), children: [
              Text(t.f('dup.found', {'n': groups.length}), style: theme.textTheme.bodyMedium),
              const SizedBox(height: 12),
              for (final g in groups)
                Card(
                  margin: const EdgeInsets.only(bottom: 16),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      for (final d in g)
                        ListTile(
                          title: Text(d['title'] as String? ?? t['paper.untitled']),
                          subtitle: Text([
                            Db.authorsText(d),
                            [d['source'], d['year']].where((x) => x != null).join(' · '),
                            [
                              Db.instance.files(d['id'] as String).isNotEmpty ? t['dup.pdf'] : t['dup.noPdf'],
                              t.f('dup.marks', {'n': (anns[d['id']] ?? const []).length}),
                              t.f('dup.folders', {'n': ((d['folder_uuids'] as List?) ?? const []).length}),
                              t.f('dup.added', {'d': (d['created'] as String? ?? '').split('T').first}),
                            ].join(' · '),
                          ].where((s) => s.isNotEmpty).join('\n')),
                          isThreeLine: true,
                          trailing: OutlinedButton(
                            onPressed: () async {
                              if (!await confirm(context, t['dup.trashConfirm'], ok: t['dup.trash'])) return;
                              Library.instance.trash(d['id'] as String);
                              setState(() {});
                            },
                            child: Text(t['dup.trash']),
                          ),
                        ),
                    ]),
                  ),
                ),
            ]),
    );
  }
}
