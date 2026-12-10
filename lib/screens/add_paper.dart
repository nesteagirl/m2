import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';

import '../api/mendeley.dart';
import '../api/scopus.dart';
import '../api/scopus_filters.dart';
import '../data/db.dart';
import '../data/library.dart';
import '../data/sync.dart';
import '../l10n/strings.dart';
import 'scopus_filters_sheet.dart';

/// "Add paper": from a PDF on the tablet, by DOI, or by searching Mendeley's catalogue.
Future<void> showAddPaper(BuildContext context, {String? folderId, String? groupId}) {
  final t = Strings.of(context);
  return showModalBottomSheet(
    context: context,
    builder: (c) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(
          leading: const Icon(Icons.picture_as_pdf_outlined),
          title: Text(t['add.pdf']),
          subtitle: Text(t['add.pdfHint']),
          onTap: () {
            Navigator.pop(c);
            importPdfs(context, folderId: folderId, groupId: groupId);
          },
        ),
        ListTile(
          leading: const Icon(Icons.tag),
          title: Text(t['add.doi']),
          subtitle: Text(t['add.doiHint']),
          onTap: () {
            Navigator.pop(c);
            showDialog(context: context, builder: (_) => _DoiDialog(folderId: folderId, groupId: groupId));
          },
        ),
        ListTile(
          leading: const Icon(Icons.travel_explore),
          title: Text(t['add.search']),
          subtitle: Text(t['add.searchHint']),
          onTap: () {
            Navigator.pop(c);
            Navigator.of(context).push(MaterialPageRoute(builder: (_) => CatalogSearchScreen(folderId: folderId, groupId: groupId)));
          },
        ),
      ]),
    ),
  );
}

final _doiPattern = RegExp(r'\b(10\.\d{4,9}/[^\s"<>]+)', caseSensitive: false);

String? findDoi(String text) {
  final m = _doiPattern.firstMatch(text);
  return m?.group(1)?.replaceAll(RegExp(r'[.,;)\]]+$'), '');
}

/// Reads the first pages of a PDF for a title and a DOI, so an imported paper gets its details.
Future<({String? doi, String? title})> _sniffPdf(String path) async {
  try {
    final doc = await PdfDocument.openFile(path);
    var text = '';
    for (final page in doc.pages.take(2)) {
      text += '${(await page.loadText())?.fullText ?? ''}\n';
    }
    await doc.dispose();
    return (doi: findDoi(text), title: null);
  } catch (_) {
    return (doi: null, title: null);
  }
}

Future<void> importPdfs(BuildContext context, {String? folderId, String? groupId}) async {
  final t = Strings.of(context);
  final picked = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['pdf']);
  var n = 0;
  for (final f in picked) {
    if (f.path == null) continue;
    final sniff = await _sniffPdf(f.path!);
    await Library.instance.importPdf(File(f.path!), folderId: folderId, groupId: groupId, doi: sniff.doi);
    n++;
  }
  if (n > 0 && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t.f('add.imported', {'n': n}))));
    Sync.instance.run();
  }
}

class _DoiDialog extends StatefulWidget {
  const _DoiDialog({this.folderId, this.groupId});
  final String? folderId;
  final String? groupId;
  @override
  State<_DoiDialog> createState() => _DoiDialogState();
}

class _DoiDialogState extends State<_DoiDialog> {
  final _ctl = TextEditingController();
  bool _busy = false;
  String? _message;
  Map<String, dynamic>? _found;

  String get _doi => findDoi(_ctl.text) ?? _ctl.text.trim();

  Future<void> _lookUp() async {
    final t = Strings.of(context);
    setState(() {
      _busy = true;
      _message = null;
      _found = null;
    });
    try {
      final r = await Mendeley.instance.lookupDoi(_doi);
      setState(() => r == null ? _message = t['add.doiNotFound'] : _found = r);
    } catch (_) {
      setState(() => _message = t['add.doiOffline']);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _add({required bool lookupLater}) {
    final t = Strings.of(context);
    if (lookupLater) {
      Library.instance.addDocument({'title': _doi, 'identifiers': {'doi': _doi}}, folderId: widget.folderId, groupId: widget.groupId, lookupDoi: _doi);
    } else {
      Library.instance.addDocument(_found!, folderId: widget.folderId, groupId: widget.groupId);
    }
    Navigator.pop(context);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t['add.added'])));
    Sync.instance.run();
  }

  @override
  Widget build(BuildContext context) {
    final t = Strings.of(context);
    return AlertDialog(
      title: Text(t['add.doi']),
      content: SizedBox(
        width: 480,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          TextField(
            controller: _ctl,
            autofocus: true,
            decoration: const InputDecoration(hintText: '10.1038/nature14539', border: OutlineInputBorder()),
            onSubmitted: (_) => _lookUp(),
          ),
          if (_message != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_message!)),
          if (_found != null)
            Card(
              margin: const EdgeInsets.only(top: 12),
              child: ListTile(
                title: Text(_found!['title'] as String? ?? ''),
                subtitle: Text([Db.authorsText(_found!), _found!['source'], _found!['year']].where((x) => x != null && '$x'.isNotEmpty).join('\n')),
              ),
            ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(t['common.cancel'])),
        if (_found != null)
          FilledButton(onPressed: () => _add(lookupLater: false), child: Text(t['add.addToLibrary']))
        else if (_message == t['add.doiOffline'])
          FilledButton(onPressed: () => _add(lookupLater: true), child: Text(t['add.addLater']))
        else
          FilledButton(
            onPressed: _busy ? null : _lookUp,
            child: Text(_busy ? t['add.lookingUp'] : t['add.lookUp']),
          ),
      ],
    );
  }
}

class CatalogSearchScreen extends StatefulWidget {
  const CatalogSearchScreen({super.key, this.folderId, this.groupId});
  final String? folderId;
  final String? groupId;
  @override
  State<CatalogSearchScreen> createState() => _CatalogSearchScreenState();
}

class _CatalogSearchScreenState extends State<CatalogSearchScreen> {
  final _ctl = TextEditingController();
  List<Map<String, dynamic>>? _results;
  int _total = 0;
  bool _busy = false;
  bool _loadingMore = false;
  String? _error;
  bool _scopus = Db.instance.meta('search_source') == 'scopus';
  ScopusFilters _filters = ScopusFilters.load();
  final _added = <int>{};
  late Set<String> _haveDois = _libraryDois();

  Set<String> _libraryDois() => {
        for (final d in Db.instance.documents(view: widget.groupId == null ? 'all' : 'group:${widget.groupId}'))
          if ((d['identifiers'] as Map?)?['doi'] is String) ((d['identifiers'] as Map)['doi'] as String).toLowerCase(),
      };

  bool _inLibrary(Map<String, dynamic> r) {
    final doi = (r['identifiers'] as Map?)?['doi'];
    return doi is String && _haveDois.contains(doi.toLowerCase());
  }

  void _setSource(bool scopus) {
    setState(() {
      _scopus = scopus;
      _results = null;
      _error = null;
    });
    Db.instance.setMeta('search_source', scopus ? 'scopus' : null);
    if (_ctl.text.trim().isNotEmpty) _search();
  }

  Future<void> _search({bool more = false}) async {
    if (_ctl.text.trim().isEmpty && !(_scopus && _filters.count > 0)) return;
    final t = Strings.of(context);
    setState(() {
      more ? _loadingMore = true : _busy = true;
      _error = null;
    });
    try {
      if (_scopus) {
        if (await Scopus.instance.key() == null) {
          setState(() => _error = t['scopus.noKey']);
          return;
        }
        final r = await Scopus.instance.search(_ctl.text, _filters, start: more ? _results!.length : 0);
        setState(() {
          _results = more ? [..._results!, ...r.results] : r.results;
          _total = r.total;
          if (!more) _added.clear();
        });
      } else {
        final r = await Mendeley.instance.searchCatalog(_ctl.text.trim());
        setState(() {
          _results = r;
          _total = r.length;
          _added.clear();
        });
      }
    } on ScopusError catch (e) {
      if (mounted) {
        setState(() => _error = switch (e.status) {
              401 || 403 => t['scopus.refused'],
              400 => t['scopus.badQuery'],
              429 => t['scopus.limit'],
              _ => t['scopus.failed'],
            });
      }
    } catch (_) {
      if (mounted) setState(() => _error = t['add.searchOffline']);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _loadingMore = false;
        });
      }
    }
  }

  void _add(int i) {
    final r = _results![i];
    final doi = (r['identifiers'] as Map?)?['doi'] as String?;
    // From Scopus only the first author is known: with a DOI, Mendeley fills in the full details.
    Library.instance.addDocument(r,
        folderId: widget.folderId, groupId: widget.groupId, lookupDoi: _scopus ? doi : null);
    setState(() {
      _added.add(i);
      if (doi != null) _haveDois = {..._haveDois, doi.toLowerCase()};
    });
    Sync.instance.run();
  }

  @override
  Widget build(BuildContext context) {
    final t = Strings.of(context);
    final theme = Theme.of(context);
    final results = _results;
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _ctl,
          autofocus: true,
          decoration: InputDecoration(
              hintText: _scopus ? t['scopus.placeholder'] : t['add.searchPlaceholder'], border: InputBorder.none),
          onSubmitted: (_) => _search(),
        ),
        actions: [IconButton(icon: const Icon(Icons.search), onPressed: _search)],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(56),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Row(children: [
              SegmentedButton<bool>(
                segments: [
                  ButtonSegment(value: false, label: Text(t['scopus.mendeley'])),
                  const ButtonSegment(value: true, label: Text('Scopus')),
                ],
                selected: {_scopus},
                onSelectionChanged: (v) => _setSource(v.first),
              ),
              const SizedBox(width: 16),
              if (_scopus) ...[
                Badge(
                  isLabelVisible: _filters.count > 0,
                  label: Text('${_filters.count}'),
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.tune),
                    label: Text(t['sf.title']),
                    onPressed: () async {
                      final f = await showScopusFilters(context, _filters);
                      if (f == null) return;
                      f.save();
                      setState(() => _filters = f);
                      _search();
                    },
                  ),
                ),
                const SizedBox(width: 12),
                DropdownButton<String>(
                  value: _filters.sort,
                  underline: const SizedBox(),
                  onChanged: (v) {
                    setState(() => _filters.sort = v!);
                    _filters.save();
                    _search();
                  },
                  items: [
                    for (final v in ScopusFilters.sorts) DropdownMenuItem(value: v, child: Text(t['scSort.$v'])),
                  ],
                ),
              ],
              const Spacer(),
              if (_scopus && results != null && results.isNotEmpty)
                Text(t.f('scopus.count', {'n': results.length, 'total': _total}), style: theme.textTheme.bodySmall),
            ]),
          ),
        ),
      ),
      body: _busy
          ? Center(child: Text(t['common.loading']))
          : _error != null
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)))
              : results == null
                  ? (_scopus
                      ? Center(
                          child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Text(t['scopus.help'], textAlign: TextAlign.center, style: theme.textTheme.bodySmall)))
                      : const SizedBox())
                  : results.isEmpty
                      ? Center(child: Text(t['add.noResults']))
                      : ListView.separated(
                          itemCount: results.length + (_scopus && results.length < _total ? 1 : 0),
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (_, i) {
                            if (i == results.length) {
                              return Padding(
                                padding: const EdgeInsets.all(16),
                                child: Center(
                                  child: OutlinedButton(
                                    onPressed: _loadingMore ? null : () => _search(more: true),
                                    child: Text(_loadingMore ? t['common.loading'] : t['scopus.more']),
                                  ),
                                ),
                              );
                            }
                            final r = results[i];
                            final have = _inLibrary(r);
                            final authors = Db.authorsText(r);
                            final extras = [
                              if (r['_cited_by'] != null) t.f('scopus.citedBy', {'n': r['_cited_by']}),
                              if (r['_open_access'] == true) t['scopus.openAccess'],
                            ].join(' · ');
                            return ListTile(
                              title: Text(r['title'] as String? ?? ''),
                              subtitle: Text([
                                _scopus && authors.isNotEmpty ? '$authors et al.' : authors,
                                [r['source'], r['year']].where((x) => x != null).join(' · '),
                                extras,
                              ].where((s) => s.isNotEmpty).join('\n')),
                              isThreeLine: true,
                              trailing: _added.contains(i)
                                  ? const Icon(Icons.check)
                                  : have
                                      ? Text(t['scopus.inLibrary'], style: theme.textTheme.bodySmall)
                                      : FilledButton.tonal(onPressed: () => _add(i), child: Text(t['add.add'])),
                            );
                          },
                        ),
    );
  }
}

/// "Scopus key" window: each person enters their own key; it stays on this tablet.
Future<void> showScopusKeyDialog(BuildContext context) async {
  final t = Strings.of(context);
  final current = await Scopus.instance.key();
  if (!context.mounted) return;
  final ctl = TextEditingController(text: current ?? '');
  var hidden = true;
  await showDialog(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        title: Text(t['scopus.keyTitle']),
        scrollable: true,
        content: SizedBox(
          width: 480,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(t['scopus.keyHelp']),
            const SizedBox(height: 12),
            TextField(
              controller: ctl,
              obscureText: hidden,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                labelText: t['scopus.keyTitle'],
                suffixIcon: IconButton(
                  icon: Icon(hidden ? Icons.visibility : Icons.visibility_off),
                  onPressed: () => set(() => hidden = !hidden),
                ),
              ),
            ),
          ]),
        ),
        actions: [
          if (current != null)
            TextButton(
              onPressed: () async {
                await Scopus.instance.setKey(null);
                if (c.mounted) Navigator.pop(c);
              },
              child: Text(t['scopus.removeKey']),
            ),
          TextButton(onPressed: () => Navigator.pop(c), child: Text(t['common.cancel'])),
          FilledButton(
            onPressed: () async {
              await Scopus.instance.setKey(ctl.text);
              if (c.mounted) Navigator.pop(c);
            },
            child: Text(t['common.save']),
          ),
        ],
      ),
    ),
  );
}
