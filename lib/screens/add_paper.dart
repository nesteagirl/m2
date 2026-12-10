import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';

import '../api/mendeley.dart';
import '../data/db.dart';
import '../data/library.dart';
import '../data/sync.dart';
import '../l10n/strings.dart';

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
  bool _busy = false;
  String? _error;
  final _added = <int>{};

  Future<void> _search() async {
    if (_ctl.text.trim().isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await Mendeley.instance.searchCatalog(_ctl.text.trim());
      setState(() {
        _results = r;
        _added.clear();
      });
    } catch (_) {
      if (mounted) setState(() => _error = Strings.of(context)['add.searchOffline']);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Strings.of(context);
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _ctl,
          autofocus: true,
          decoration: InputDecoration(hintText: t['add.searchPlaceholder'], border: InputBorder.none),
          onSubmitted: (_) => _search(),
        ),
        actions: [IconButton(icon: const Icon(Icons.search), onPressed: _search)],
      ),
      body: _busy
          ? Center(child: Text(t['common.loading']))
          : _error != null
              ? Center(child: Text(_error!))
              : _results == null
                  ? const SizedBox()
                  : _results!.isEmpty
                      ? Center(child: Text(t['add.noResults']))
                      : ListView.separated(
                          itemCount: _results!.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (_, i) {
                            final r = _results![i];
                            return ListTile(
                              title: Text(r['title'] as String? ?? ''),
                              subtitle: Text([Db.authorsText(r), [r['source'], r['year']].where((x) => x != null).join(' · ')]
                                  .where((s) => s.isNotEmpty)
                                  .join('\n')),
                              isThreeLine: true,
                              trailing: _added.contains(i)
                                  ? const Icon(Icons.check)
                                  : FilledButton.tonal(
                                      onPressed: () {
                                        Library.instance.addDocument(r, folderId: widget.folderId, groupId: widget.groupId);
                                        setState(() => _added.add(i));
                                        Sync.instance.run();
                                      },
                                      child: Text(t['add.add']),
                                    ),
                            );
                          },
                        ),
    );
  }
}
