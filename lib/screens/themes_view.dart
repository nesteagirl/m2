import 'package:flutter/material.dart';

import '../data/db.dart';
import '../l10n/strings.dart';
import '../services/themes.dart';
import 'reader_screen.dart';

/// Every highlighted passage on one theme, from every paper, with its source and page. Tapping one
/// opens the PDF at that page.
class ThemePassages extends StatefulWidget {
  const ThemePassages({super.key, required this.theme});
  final String theme;
  @override
  State<ThemePassages> createState() => _ThemePassagesState();
}

class _ThemePassagesState extends State<ThemePassages> {
  String _sort = Db.instance.meta('theme_sort') ?? 'year';

  @override
  Widget build(BuildContext context) {
    final t = Strings.of(context);
    final theme = Theme.of(context);
    final passages = [...?Themes.all()[widget.theme]];
    final docs = {for (final p in passages) p.docId: Db.instance.document(p.docId) ?? const <String, dynamic>{}};
    int year(Passage p) => (docs[p.docId]?['year'] as int?) ?? 0;
    String author(Passage p) => Db.authorsText(docs[p.docId]!).toLowerCase();
    passages.sort((a, b) => switch (_sort) {
          'author' => author(a).compareTo(author(b)),
          'newest' => year(b).compareTo(year(a)),
          _ => year(a).compareTo(year(b)),
        } != 0
            ? switch (_sort) {
                'author' => author(a).compareTo(author(b)),
                'newest' => year(b).compareTo(year(a)),
                _ => year(a).compareTo(year(b)),
              }
            : a.page.compareTo(b.page));
    String cite(Passage p) {
      final d = docs[p.docId]!;
      final authors = (d['authors'] as List?)?.cast<Map>() ?? const [];
      final first = authors.isEmpty ? (d['title'] as String? ?? '') : authors.first['last_name'] as String? ?? '';
      final who = authors.length > 2 ? '$first et al.' : authors.length == 2 ? '$first & ${authors[1]['last_name']}' : first;
      return '$who (${d['year'] ?? 'n.d.'}), p. ${p.page}';
    }

    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        child: Row(children: [
          Icon(Icons.sell_outlined, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          Expanded(child: Text('${widget.theme} · ${t.f('theme.passages', {'n': passages.length})}', style: theme.textTheme.titleSmall)),
          DropdownButton<String>(
            value: _sort,
            underline: const SizedBox(),
            onChanged: (v) {
              setState(() => _sort = v!);
              Db.instance.setMeta('theme_sort', v);
            },
            items: [
              for (final s in ['year', 'newest', 'author']) DropdownMenuItem(value: s, child: Text(t['theme.sort.$s'])),
            ],
          ),
        ]),
      ),
      const Divider(height: 1),
      Expanded(
        child: passages.isEmpty
            ? Center(child: Text(t['theme.none'], style: TextStyle(color: theme.colorScheme.outline)))
            : ListView.separated(
                itemCount: passages.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, i) {
                  final p = passages[i];
                  final d = docs[p.docId]!;
                  final file = Db.instance.files(p.docId).where((f) => f['local_path'] != null).firstOrNull;
                  return ListTile(
                    key: ValueKey('passage-${p.highlight['id']}'),
                    onTap: file == null
                        ? null
                        : () => Navigator.of(context).push(MaterialPageRoute(
                            builder: (_) => ReaderScreen(docId: p.docId, path: file['local_path'] as String, page: p.page))),
                    title: FutureBuilder<String>(
                      future: Themes.quote(p),
                      builder: (_, snap) => Text(
                        snap.hasData ? (snap.data!.isEmpty ? t['theme.noText'] : '“${snap.data}”') : t['common.loading'],
                        style: TextStyle(fontStyle: snap.data?.isNotEmpty == true ? FontStyle.normal : FontStyle.italic),
                      ),
                    ),
                    subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const SizedBox(height: 4),
                      if (p.comment.isNotEmpty)
                        Text(p.comment, style: TextStyle(fontStyle: FontStyle.italic, color: theme.colorScheme.onSurface)),
                      Text('${cite(p)} · ${d['title'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis),
                      if (p.themes.length > 1)
                        Text(p.themes.where((x) => x != widget.theme).join(' · '),
                            style: TextStyle(color: theme.colorScheme.primary)),
                    ]),
                  );
                },
              ),
      ),
    ]);
  }
}
