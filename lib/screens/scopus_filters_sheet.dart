import 'package:flutter/material.dart';

import '../api/scopus_filters.dart';
import '../l10n/strings.dart';

/// Scopus "Refine results": opens over the search screen; returns the changed filters, or null.
Future<ScopusFilters?> showScopusFilters(BuildContext context, ScopusFilters current) =>
    Navigator.of(context).push<ScopusFilters>(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => _FiltersPage(start: current.copy()),
    ));

class _FiltersPage extends StatefulWidget {
  const _FiltersPage({required this.start});
  final ScopusFilters start;
  @override
  State<_FiltersPage> createState() => _FiltersPageState();
}

class _FiltersPageState extends State<_FiltersPage> {
  late ScopusFilters f = widget.start;
  late final _from = TextEditingController(text: f.yearFrom?.toString() ?? '');
  late final _to = TextEditingController(text: f.yearTo?.toString() ?? '');
  late final _text = {
    'sourceTitle': TextEditingController(text: f.sourceTitle),
    'author': TextEditingController(text: f.author),
    'affiliation': TextEditingController(text: f.affiliation),
    'country': TextEditingController(text: f.country),
    'keyword': TextEditingController(text: f.keyword),
    'funder': TextEditingController(text: f.funder),
  };

  ScopusFilters _collect() => f
    ..yearFrom = int.tryParse(_from.text.trim())
    ..yearTo = int.tryParse(_to.text.trim())
    ..sourceTitle = _text['sourceTitle']!.text.trim()
    ..author = _text['author']!.text.trim()
    ..affiliation = _text['affiliation']!.text.trim()
    ..country = _text['country']!.text.trim()
    ..keyword = _text['keyword']!.text.trim()
    ..funder = _text['funder']!.text.trim();

  void _clear() => setState(() {
        final keep = (f.searchIn, f.sort);
        f = ScopusFilters()
          ..searchIn = keep.$1
          ..sort = keep.$2;
        _from.clear();
        _to.clear();
        for (final c in _text.values) {
          c.clear();
        }
      });

  @override
  Widget build(BuildContext context) {
    final t = Strings.of(context);
    final theme = Theme.of(context);

    Widget section(String title, Widget child) => Padding(
          padding: const EdgeInsets.only(top: 20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            child,
          ]),
        );

    Widget chips(List<String> values, Set<String> selected, String prefix) => Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final v in values)
              FilterChip(
                label: Text(t['$prefix.$v']),
                selected: selected.contains(v),
                onSelected: (on) => setState(() => on ? selected.add(v) : selected.remove(v)),
              ),
          ],
        );

    Widget field(String key) => Padding(
          padding: const EdgeInsets.only(top: 12),
          child: TextField(
            controller: _text[key],
            decoration: InputDecoration(labelText: t['sf.$key'], border: const OutlineInputBorder(), isDense: true),
          ),
        );

    Widget year(TextEditingController c, String label) => SizedBox(
          width: 140,
          child: TextField(
            controller: c,
            keyboardType: TextInputType.number,
            maxLength: 4,
            decoration: InputDecoration(labelText: label, border: const OutlineInputBorder(), isDense: true, counterText: ''),
          ),
        );

    return Scaffold(
      appBar: AppBar(
        title: Text(t['sf.title']),
        actions: [
          TextButton(onPressed: _clear, child: Text(t['sf.clear'])),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: FilledButton(onPressed: () => Navigator.pop(context, _collect()), child: Text(t['sf.apply'])),
          ),
        ],
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(24, 4, 24, 40), children: [
        section(
          t['sf.searchIn'],
          DropdownButton<String>(
            value: f.searchIn,
            onChanged: (v) => setState(() => f.searchIn = v!),
            items: [
              for (final v in ScopusFilters.searchFields) DropdownMenuItem(value: v, child: Text(t['searchIn.$v'])),
            ],
          ),
        ),
        section(
          t['sf.sort'],
          DropdownButton<String>(
            value: f.sort,
            onChanged: (v) => setState(() => f.sort = v!),
            items: [for (final v in ScopusFilters.sorts) DropdownMenuItem(value: v, child: Text(t['scSort.$v']))],
          ),
        ),
        section(
          t['sf.years'],
          Row(children: [year(_from, t['sf.from']), const SizedBox(width: 12), year(_to, t['sf.to'])]),
        ),
        section(t['sf.docType'], chips(ScopusFilters.docTypes, f.docType, 'doctype')),
        section(t['sf.subject'], chips(ScopusFilters.subjects, f.subject, 'subj')),
        section(t['sf.sourceType'], chips(ScopusFilters.sourceTypes, f.sourceType, 'srctype')),
        section(t['sf.language'], chips(ScopusFilters.languages, f.language, 'lang')),
        section(
          t['sf.access'],
          Column(children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(t['sf.openAccessOnly']),
              value: f.openAccessOnly,
              onChanged: (v) => setState(() => f.openAccessOnly = v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(t['sf.finalOnly']),
              subtitle: Text(t['sf.finalHint']),
              value: f.finalOnly,
              onChanged: (v) => setState(() => f.finalOnly = v),
            ),
          ]),
        ),
        section(
          t['sf.more'],
          Column(children: [for (final k in _text.keys) field(k)]),
        ),
      ]),
    );
  }
}
