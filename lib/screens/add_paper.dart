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
import '../services/demo.dart';
import '../services/pdf_finder.dart';
import '../services/rankings.dart';
import '../services/search_log.dart';
import '../l10n/strings.dart';
import 'scopus_filters_sheet.dart';

/// "Add paper": from a PDF on the tablet or by DOI. (Searching Mendeley and Scopus is in the main search box.)
Future<void> showAddPaper(BuildContext context, {String? folderId, String? groupId}) {
  final t = Strings.of(context);
  return showModalBottomSheet(
    context: context,
    builder: (c) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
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
              showDialog(
                context: context,
                builder: (_) => _DoiDialog(folderId: folderId, groupId: groupId),
              );
            },
          ),
        ],
      ),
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
    final String id;
    if (lookupLater) {
      id = Library.instance.addDocument(
        {
          'title': _doi,
          'identifiers': {'doi': _doi},
        },
        folderId: widget.folderId,
        groupId: widget.groupId,
        lookupDoi: _doi,
      );
    } else {
      id = Library.instance.addDocument(_found!, folderId: widget.folderId, groupId: widget.groupId);
    }
    final page = Navigator.of(context).context;
    Navigator.pop(context);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t['add.added'])));
    Sync.instance.run();
    findPdfFor(page, id, _doi);
  }

  @override
  Widget build(BuildContext context) {
    final t = Strings.of(context);
    return AlertDialog(
      title: Text(t['add.doi']),
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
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
                  subtitle: Text(
                    [
                      Db.authorsText(_found!),
                      _found!['source'],
                      _found!['year'],
                    ].where((x) => x != null && '$x'.isNotEmpty).join('\n'),
                  ),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(t['common.cancel'])),
        if (_found != null)
          FilledButton(onPressed: () => _add(lookupLater: false), child: Text(t['add.addToLibrary']))
        else if (_message == t['add.doiOffline'])
          FilledButton(onPressed: () => _add(lookupLater: true), child: Text(t['add.addLater']))
        else
          FilledButton(onPressed: _busy ? null : _lookUp, child: Text(_busy ? t['add.lookingUp'] : t['add.lookUp'])),
      ],
    );
  }
}

/// Online search results shown on the main screen in place of the paper list, for the main search
/// box when it is set to Mendeley or Scopus. Papers added go to the folder or group being viewed.
class OnlineSearchPane extends StatefulWidget {
  const OnlineSearchPane({super.key, required this.scopus, this.folderId, this.groupId});
  final bool scopus;
  final String? folderId;
  final String? groupId;
  @override
  State<OnlineSearchPane> createState() => OnlineSearchPaneState();
}

class OnlineSearchPaneState extends State<OnlineSearchPane> {
  String _query = '';
  int _quality = int.tryParse(Db.instance.meta('quality_min') ?? '') ?? -1;

  int _shownCount(List<Map<String, dynamic>> results) => results
      .where((r) =>
          (Rankings.best(Rankings.of(
                issns: [(r['identifiers'] as Map?)?['issn'] as String?, r['_eissn'] as String?],
                title: r['source'] as String?,
              )) ??
              -1) >=
          _quality)
      .length;
  List<Map<String, dynamic>>? _results;
  int _total = 0;
  bool _busy = false;
  bool _loadingMore = false;
  String? _error;
  ScopusFilters _filters = ScopusFilters.load();
  final _added = <int>{};
  late Set<String> _haveDois = _libraryDois();

  bool get _scopus => widget.scopus;

  Set<String> _libraryDois() => {
    for (final d in Db.instance.documents(view: widget.groupId == null ? 'all' : 'group:${widget.groupId}'))
      if ((d['identifiers'] as Map?)?['doi'] is String) ((d['identifiers'] as Map)['doi'] as String).toLowerCase(),
  };

  bool _inLibrary(Map<String, dynamic> r) {
    final doi = (r['identifiers'] as Map?)?['doi'];
    return doi is String && _haveDois.contains(doi.toLowerCase());
  }

  @override
  void didUpdateWidget(OnlineSearchPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scopus != widget.scopus) {
      setState(() {
        _results = null;
        _error = null;
      });
      if (_query.isNotEmpty) search(_query);
    }
    if (oldWidget.groupId != widget.groupId) _haveDois = _libraryDois();
  }

  /// Runs a new search (called when Enter is pressed in the main search box).
  Future<void> search(String text) {
    _query = text.trim();
    return _run();
  }

  Future<void> _run({bool more = false}) async {
    if (_query.isEmpty && !(_scopus && _filters.count > 0)) return;
    final t = Strings.of(context);
    setState(() {
      more ? _loadingMore = true : _busy = true;
      _error = null;
    });
    try {
      if (!_scopus && Demo.active) {
        setState(() => _error = t['demo.noCatalogue']);
        return;
      }
      if (_scopus) {
        if (await Scopus.instance.key() == null) {
          setState(() => _error = t['scopus.noKey']);
          return;
        }
        final r = await Scopus.instance.search(_query, _filters, start: more ? _results!.length : 0);
        setState(() {
          _results = more ? [..._results!, ...r.results] : r.results;
          _total = r.total;
          if (!more) _added.clear();
        });
        if (!more) {
          SearchLog.search(
            database: 'Scopus',
            query: _filters.query(_query),
            filters: _filters.sort == 'relevancy' ? null : 'sort: ${_filters.sort}',
            results: r.total,
          );
        }
      } else {
        final r = await Mendeley.instance.searchCatalog(_query);
        setState(() {
          _results = r;
          _total = r.length;
          _added.clear();
        });
        SearchLog.search(database: 'Mendeley catalogue', query: _query, results: r.length);
      }
    } on ScopusError catch (e) {
      if (mounted) {
        setState(
          () => _error = switch (e.status) {
            401 || 403 => t['scopus.refused'],
            400 => t['scopus.badQuery'],
            429 => t['scopus.limit'],
            _ => t['scopus.failed'],
          },
        );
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
    final id = Library.instance.addDocument(
      r,
      folderId: widget.folderId,
      groupId: widget.groupId,
      lookupDoi: _scopus ? doi : null,
    );
    setState(() {
      _added.add(i);
      if (doi != null) _haveDois = {..._haveDois, doi.toLowerCase()};
    });
    SearchLog.found(
      id,
      database: _scopus ? 'Scopus' : 'Mendeley catalogue',
      query: _scopus ? _filters.query(_query) : _query,
      rank: i + 1,
      results: _total,
    );
    Sync.instance.run();
    if (doi != null) findPdfFor(context, id, doi);
  }

  @override
  Widget build(BuildContext context) {
    final t = Strings.of(context);
    final theme = Theme.of(context);
    final results = _results;

    final bar = Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: Row(
        children: [
          Text(_scopus ? 'Scopus' : t['src.mendeley'], style: theme.textTheme.titleSmall),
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
                  _run();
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
                _run();
              },
              items: [for (final v in ScopusFilters.sorts) DropdownMenuItem(value: v, child: Text(t['scSort.$v']))],
            ),
          ],
          if (Rankings.lists().isNotEmpty) ...[
            const SizedBox(width: 12),
            DropdownButton<int>(
              key: const Key('quality'),
              value: _quality,
              underline: const SizedBox(),
              onChanged: (v) {
                setState(() => _quality = v!);
                Db.instance.setMeta('quality_min', v! < 0 ? null : '$v');
              },
              items: [
                DropdownMenuItem(value: -1, child: Text(t['quality.any'])),
                for (var l = 0; l < Rankings.levels.length; l++)
                  DropdownMenuItem(
                    value: l,
                    child: Text(t.f('quality.atLeast', {'r': l == 4 ? '4*' : '${Rankings.levels[l]}+'})),
                  ),
              ],
            ),
          ],
          const Spacer(),
          if (_scopus && results != null && results.isNotEmpty)
            Text(
              [
                t.f('scopus.count', {'n': results.length, 'total': _total}),
                if (_quality >= 0) t.f('quality.shown', {'n': _shownCount(results)}),
              ].join(' · '),
              style: theme.textTheme.bodySmall,
            ),
        ],
      ),
    );

    Widget body;
    if (_busy) {
      body = Center(child: Text(t['common.loading']));
    } else if (_error != null) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(_error!, textAlign: TextAlign.center),
        ),
      );
    } else if (results == null) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            _scopus ? '${t['scopus.help']}\n\n${t['scopus.placeholder']}' : t['search.mendeleyHelp'],
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.outline),
          ),
        ),
      );
    } else if (results.isEmpty) {
      body = Center(child: Text(t['add.noResults']));
    } else {
      // Journal ratings from the person's imported lists, and the quality filter.
      final rated = [
        for (final r in results)
          Rankings.of(
            issns: [(r['identifiers'] as Map?)?['issn'] as String?, r['_eissn'] as String?],
            title: r['source'] as String?,
          ),
      ];
      final shown = [
        for (var i = 0; i < results.length; i++)
          if (_quality < 0 || (Rankings.best(rated[i]) ?? -1) >= _quality) i,
      ];
      body = ListView.separated(
        itemCount: shown.length + (_scopus && results.length < _total ? 1 : 0),
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (_, i) {
          if (i == shown.length) {
            return Padding(
              padding: const EdgeInsets.all(16),
              child: Center(
                child: OutlinedButton(
                  onPressed: _loadingMore ? null : () => _run(more: true),
                  child: Text(_loadingMore ? t['common.loading'] : t['scopus.more']),
                ),
              ),
            );
          }
          final idx = shown[i];
          final r = results[idx];
          final have = _inLibrary(r);
          final authors = Db.authorsText(r);
          final extras = [
            if (rated[idx].isNotEmpty) Rankings.label(rated[idx]),
            if (r['_cited_by'] != null) t.f('scopus.citedBy', {'n': r['_cited_by']}),
            if (r['_open_access'] == true) t['scopus.openAccess'],
          ].join(' · ');
          return ListTile(
            title: Text(r['title'] as String? ?? ''),
            subtitle: Text(
              [
                _scopus && authors.isNotEmpty ? '$authors et al.' : authors,
                [r['source'], r['year']].where((x) => x != null).join(' · '),
                extras,
              ].where((s) => s.isNotEmpty).join('\n'),
            ),
            isThreeLine: true,
            trailing: _added.contains(idx)
                ? const Icon(Icons.check)
                : have
                ? Text(t['scopus.inLibrary'], style: theme.textTheme.bodySmall)
                : FilledButton.tonal(onPressed: () => _add(idx), child: Text(t['add.add'])),
          );
        },
      );
    }
    return Column(
      children: [
        bar,
        const Divider(height: 1),
        Expanded(child: body),
      ],
    );
  }
}

/// "Scopus key" window: each person enters their own key; it stays on this tablet.
Future<void> showScopusKeyDialog(BuildContext context) async {
  final t = Strings.of(context);
  final current = await Scopus.instance.key();
  final token = await Scopus.instance.instToken();
  if (!context.mounted) return;
  final ctl = TextEditingController(text: current ?? '');
  final tokCtl = TextEditingController(text: token ?? '');
  var hidden = true;
  var checking = false;
  String? access = current == null ? null : Db.instance.meta('scopus_access');
  await showDialog(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) {
        InputDecoration deco(String label) => InputDecoration(
              border: const OutlineInputBorder(),
              labelText: label,
              suffixIcon: IconButton(
                icon: Icon(hidden ? Icons.visibility : Icons.visibility_off),
                onPressed: () => set(() => hidden = !hidden),
              ),
            );
        return AlertDialog(
          title: Text(t['scopus.keyTitle']),
          scrollable: true,
          content: SizedBox(
            width: 480,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(t['scopus.keyHelp']),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('scopus-key'),
                  controller: ctl,
                  obscureText: hidden,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: deco(t['scopus.keyTitle']),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('scopus-token'),
                  controller: tokCtl,
                  obscureText: hidden,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: deco(t['scopus.tokenLabel']),
                ),
                const SizedBox(height: 4),
                Text(t['scopus.tokenHelp'], style: Theme.of(c).textTheme.bodySmall),
                if (access != null) ...[
                  const SizedBox(height: 16),
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Icon(
                      access == 'full' ? Icons.verified : access == 'basic' ? Icons.check_circle_outline : Icons.error_outline,
                      color: access == 'full'
                          ? const Color(0xFF2E9B4F)
                          : access == 'basic'
                              ? Theme.of(c).colorScheme.primary
                              : Theme.of(c).colorScheme.error,
                    ),
                    const SizedBox(width: 8),
                    Expanded(child: Text(t['scopus.access.$access'], key: const Key('scopus-access'))),
                  ]),
                ],
              ],
            ),
          ),
          actions: [
            if (current != null)
              TextButton(
                onPressed: checking
                    ? null
                    : () async {
                        await Scopus.instance.setKey(null);
                        await Scopus.instance.setInstToken(null);
                        Db.instance.setMeta('scopus_access', null);
                        if (c.mounted) Navigator.pop(c);
                      },
                child: Text(t['scopus.removeKey']),
              ),
            TextButton(onPressed: checking ? null : () => Navigator.pop(c), child: Text(t['common.close'])),
            FilledButton(
              onPressed: checking
                  ? null
                  : () async {
                      set(() => checking = true);
                      await Scopus.instance.setKey(ctl.text);
                      await Scopus.instance.setInstToken(tokCtl.text);
                      final a = ctl.text.trim().isEmpty ? null : await Scopus.instance.checkAccess();
                      if (c.mounted) set(() {
                        checking = false;
                        access = a;
                      });
                    },
              child: Text(checking ? t['scopus.checking'] : t['scopus.saveCheck']),
            ),
          ],
        );
      },
    ),
  );
}


/// After adding a paper with a DOI: look for its PDF (Elsevier with the person's Scopus key, then a
/// free legal copy) and say what was found.
Future<void> findPdfFor(BuildContext context, String docId, String doi) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final t = Strings.of(context);
  final source = await PdfFinder.attachFor(docId, doi);
  messenger?.showSnackBar(SnackBar(content: Text(source == null ? t['pdf.none'] : t['pdf.found.$source'])));
  if (source != null) Sync.instance.run();
}
