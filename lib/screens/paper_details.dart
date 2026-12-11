import '../services/rankings.dart';
import 'listen_bar.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/citations.dart';
import '../data/db.dart';
import '../data/library.dart';
import '../data/sync.dart';
import '../l10n/strings.dart';
import 'library_screen.dart' show confirm;
import 'reader_screen.dart';

/// One paper: its details, tags, folders, notes and highlights, and the actions on it.
class PaperDetails extends StatefulWidget {
  const PaperDetails({super.key, required this.docId});
  final String docId;
  @override
  State<PaperDetails> createState() => _PaperDetailsState();
}

class _PaperDetailsState extends State<PaperDetails> {
  final _db = Db.instance;
  final _lib = Library.instance;
  late final TextEditingController _note;
  Timer? _noteTimer;
  bool _opening = false;

  @override
  void initState() {
    super.initState();
    _note = TextEditingController(text: _lib.generalNote(widget.docId)?['text'] as String? ?? '');
    _db.addListener(_refresh);
  }

  @override
  void dispose() {
    _db.removeListener(_refresh);
    // Save after the screen has finished changing (saving tells every screen to refresh).
    final pending = _noteTimer?.isActive ?? false;
    _noteTimer?.cancel();
    final docId = widget.docId, text = _note.text;
    if (pending) Future(() => _db.document(docId) == null ? null : _lib.setGeneralNote(docId, text));
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  void _saveNote() {
    _noteTimer?.cancel();
    if (_db.document(widget.docId) == null) return;
    _lib.setGeneralNote(widget.docId, _note.text);
  }

  Future<void> _open() async {
    final t = Strings.of(context);
    final files = _db.files(widget.docId);
    if (files.isEmpty) return;
    final f = files.first;
    var path = f['local_path'] as String?;
    if (path == null) {
      setState(() => _opening = true);
      try {
        path = await Sync.instance.downloadFile(f);
      } catch (_) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t['paper.notDownloaded'])));
        return;
      } finally {
        if (mounted) setState(() => _opening = false);
      }
      unawaited(Sync.instance.indexFile({...f, 'local_path': path}));
    }
    if (!mounted) return;
    if (_db.document(widget.docId)?['read'] != true) _lib.setRead(widget.docId, true);
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ReaderScreen(docId: widget.docId, path: path!),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = Strings.of(context);
    final theme = Theme.of(context);
    final d = _db.document(widget.docId);
    if (d == null) return const SizedBox();
    final trashed = d['_trashed'] == true;
    final files = _db.files(widget.docId);
    final anns = _db.annotations(widget.docId).where((a) => a['type'] != 'note').toList()
      ..sort((a, b) => _page(a).compareTo(_page(b)));
    final folders = _db.allFolders();
    final docFolders = ((d['folder_uuids'] as List?) ?? const []).cast<String>();
    final tags = ((d['tags'] as List?) ?? const []).cast<String>();
    final ids = (d['identifiers'] as Map?) ?? const {};

    Widget field(String label, Object? value) => value == null || '$value'.isEmpty
        ? const SizedBox()
        : Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.outline)),
                SelectableText('$value'),
              ],
            ),
          );

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(d['title'] as String? ?? t['paper.untitled'], style: theme.textTheme.titleLarge),
        const SizedBox(height: 4),
        Text(Db.authorsText(d), style: theme.textTheme.bodyMedium),
        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: ListenBar(docId: widget.docId),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (files.isNotEmpty && !trashed)
              FilledButton.icon(
                onPressed: _opening ? null : _open,
                icon: _opening
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.menu_book),
                label: Text(_opening ? t['paper.downloading'] : t['paper.read']),
              ),
            if (!trashed && (d['abstract'] as String?)?.trim().isNotEmpty == true)
              ListenButton(docId: widget.docId),
            if (!trashed) ...[
              IconButton.outlined(
                tooltip: d['starred'] == true ? t['paper.unstar'] : t['paper.star'],
                onPressed: () => _lib.setStarred(widget.docId, d['starred'] != true),
                icon: Icon(
                  d['starred'] == true ? Icons.star : Icons.star_outline,
                  color: d['starred'] == true ? Colors.amber.shade700 : null,
                ),
              ),
              IconButton.outlined(
                tooltip: d['read'] == true ? t['paper.markUnread'] : t['paper.markRead'],
                onPressed: () => _lib.setRead(widget.docId, d['read'] != true),
                icon: Icon(d['read'] == true ? Icons.mark_email_unread_outlined : Icons.done_all),
              ),
              IconButton.outlined(
                tooltip: t['cite.title'],
                onPressed: () => showCite(context, [d]),
                icon: const Icon(Icons.format_quote),
              ),
              IconButton.outlined(
                tooltip: t['paper.edit'],
                onPressed: () => showDialog(
                  context: context,
                  builder: (_) => EditDetailsDialog(doc: d),
                ),
                icon: const Icon(Icons.edit_outlined),
              ),
              IconButton.outlined(
                tooltip: t['paper.trash'],
                onPressed: () async {
                  if (await confirm(context, t['paper.trashConfirm'])) _lib.trash(widget.docId);
                },
                icon: const Icon(Icons.delete_outline),
              ),
            ] else ...[
              OutlinedButton.icon(
                onPressed: () => _lib.restore(widget.docId),
                icon: const Icon(Icons.restore),
                label: Text(t['paper.restore']),
              ),
              OutlinedButton.icon(
                onPressed: () async {
                  if (await confirm(context, t['paper.deleteConfirm'], ok: t['paper.deleteForever']))
                    _lib.deleteForever(widget.docId);
                },
                icon: const Icon(Icons.delete_forever),
                label: Text(t['paper.deleteForever']),
              ),
            ],
          ],
        ),
        if (files.isNotEmpty && files.first['local_path'] == null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              t['paper.onlineOnly'],
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline),
            ),
          ),
        const SizedBox(height: 20),
        field(t['field.type'], t.typeName(d['type'] as String?)),
        field(t['field.source'], d['source']),
        field(t['field.year'], d['year']),
        field(
          t['field.volumeIssuePages'],
          [d['volume'], d['issue'], d['pages']].where((x) => x != null && '$x'.isNotEmpty).join(' · '),
        ),
        field('DOI', ids['doi']),
        if (Rankings.of(issns: [ids['issn'] as String?], title: d['source'] as String?) case final r when r.isNotEmpty)
          field(t['rank.field'], Rankings.label(r)),
        if ((d['abstract'] as String?)?.trim().isNotEmpty == true) _Abstract(text: d['abstract'] as String),
        const Divider(height: 32),
        Text(t['paper.tags'], style: theme.textTheme.titleSmall),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final tag in tags)
              InputChip(
                label: Text(tag),
                onDeleted: trashed ? null : () => _lib.setTags(widget.docId, tags.where((x) => x != tag).toList()),
              ),
            if (!trashed)
              ActionChip(
                avatar: const Icon(Icons.add, size: 18),
                label: Text(t['paper.addTag']),
                onPressed: () async {
                  final tag = await promptText(context, t['paper.addTag'], suggestions: _db.tags());
                  if (tag != null && tag.trim().isNotEmpty && !tags.contains(tag.trim())) {
                    _lib.setTags(widget.docId, [...tags, tag.trim()]);
                  }
                },
              ),
          ],
        ),
        if (d['group_id'] == null) ...[
          const SizedBox(height: 20),
          Text(t['paper.folders'], style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final f in folders.where((f) => docFolders.contains(f['id'])))
                InputChip(
                  avatar: const Icon(Icons.folder_outlined, size: 18),
                  label: Text(f['name'] as String),
                  onDeleted: trashed ? null : () => _lib.removeFromFolder(widget.docId, f['id'] as String),
                ),
              if (!trashed)
                ActionChip(
                  avatar: const Icon(Icons.add, size: 18),
                  label: Text(t['paper.addToFolder']),
                  onPressed: () async {
                    final id = await pickFolder(context, exclude: docFolders.toSet());
                    if (id != null) _lib.addToFolder(widget.docId, id);
                  },
                ),
            ],
          ),
        ],
        const Divider(height: 32),
        Text(t['paper.note'], style: theme.textTheme.titleSmall),
        const SizedBox(height: 8),
        TextField(
          controller: _note,
          enabled: !trashed,
          minLines: 3,
          maxLines: 12,
          decoration: InputDecoration(hintText: t['paper.noteHint'], border: const OutlineInputBorder()),
          onChanged: (_) {
            _noteTimer?.cancel();
            _noteTimer = Timer(const Duration(milliseconds: 800), _saveNote);
          },
        ),
        if (anns.isNotEmpty) ...[
          const Divider(height: 32),
          Text(t.f('paper.annotations', {'n': anns.length}), style: theme.textTheme.titleSmall),
          for (final a in anns)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                a['type'] == 'highlight' ? Icons.border_color : Icons.sticky_note_2_outlined,
                color: annotationColor(a, theme.brightness),
              ),
              title: Text(
                (a['text'] as String?)?.isNotEmpty == true ? a['text'] as String : t['ann.highlightNoText'],
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(t.f('ann.page', {'n': _page(a)})),
              onTap: files.isEmpty ? null : _open,
            ),
        ],
      ],
    );
  }

  static int _page(Map<String, dynamic> a) => ((a['positions'] as List?)?.firstOrNull as Map?)?['page'] as int? ?? 0;
}

Color annotationColor(Map<String, dynamic> a, Brightness b) {
  final c = a['color'] as Map?;
  if (c == null) return a['type'] == 'highlight' ? const Color(0xFFFFF5AD) : const Color(0xFFBAE2FF);
  return Color.fromARGB(255, c['r'] as int? ?? 255, c['g'] as int? ?? 245, c['b'] as int? ?? 173);
}

Future<String?> promptText(
  BuildContext context,
  String title, {
  String initial = '',
  List<String> suggestions = const [],
}) {
  final t = Strings.of(context);
  final ctl = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      scrollable: true, // many suggestions must not overflow when the keyboard is up
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: ctl, autofocus: true, onSubmitted: (v) => Navigator.pop(c, v)),
            if (suggestions.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final s in suggestions.take(20))
                      ActionChip(label: Text(s), onPressed: () => Navigator.pop(c, s)),
                  ],
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: Text(t['common.cancel'])),
        FilledButton(onPressed: () => Navigator.pop(c, ctl.text), child: Text(t['common.ok'])),
      ],
    ),
  );
}

Future<String?> newFolderDialog(BuildContext context, {String? parentId}) async {
  final t = Strings.of(context);
  final name = await promptText(context, t['folder.new']);
  if (name == null || name.trim().isEmpty) return null;
  return Library.instance.createFolder(name.trim(), parentId: parentId);
}

Future<String?> pickFolder(BuildContext context, {Set<String> exclude = const {}}) {
  final t = Strings.of(context);
  final folders = Db.instance.folders().where((f) => !exclude.contains(f['id'])).toList();
  return showDialog<String>(
    context: context,
    builder: (c) => SimpleDialog(
      title: Text(t['paper.addToFolder']),
      children: [
        for (final f in folders)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(c, f['id'] as String),
            child: Row(
              children: [const Icon(Icons.folder_outlined), const SizedBox(width: 12), Text(f['name'] as String)],
            ),
          ),
        SimpleDialogOption(
          onPressed: () async {
            final id = await newFolderDialog(c);
            if (c.mounted) Navigator.pop(c, id);
          },
          child: Row(
            children: [const Icon(Icons.create_new_folder_outlined), const SizedBox(width: 12), Text(t['folder.new'])],
          ),
        ),
      ],
    ),
  );
}

/// Edit a paper's details (title, authors, journal, year, etc.).
class EditDetailsDialog extends StatefulWidget {
  const EditDetailsDialog({super.key, required this.doc});
  final Map<String, dynamic> doc;
  @override
  State<EditDetailsDialog> createState() => _EditDetailsDialogState();
}

class _EditDetailsDialogState extends State<EditDetailsDialog> {
  late final Map<String, TextEditingController> _c;
  late String _type;

  static String _authorsToText(List? authors) => (authors ?? const [])
      .map((a) => [(a as Map)['last_name'], a['first_name']].whereType<String>().join(', '))
      .join('\n');

  static List<Map<String, String>> _textToAuthors(String s) =>
      s.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).map((l) {
        final parts = l.split(',');
        return {
          'last_name': parts.first.trim(),
          if (parts.length > 1 && parts.sublist(1).join(',').trim().isNotEmpty)
            'first_name': parts.sublist(1).join(',').trim(),
        };
      }).toList();

  @override
  void initState() {
    super.initState();
    final d = widget.doc;
    _type = d['type'] as String? ?? 'journal';
    _c = {
      'title': TextEditingController(text: d['title'] as String? ?? ''),
      'authors': TextEditingController(text: _authorsToText(d['authors'] as List?)),
      'source': TextEditingController(text: d['source'] as String? ?? ''),
      'year': TextEditingController(text: d['year']?.toString() ?? ''),
      'volume': TextEditingController(text: d['volume'] as String? ?? ''),
      'issue': TextEditingController(text: d['issue'] as String? ?? ''),
      'pages': TextEditingController(text: d['pages'] as String? ?? ''),
      'doi': TextEditingController(text: ((d['identifiers'] as Map?)?['doi'] as String?) ?? ''),
      'abstract': TextEditingController(text: d['abstract'] as String? ?? ''),
    };
  }

  void _save() {
    final d = widget.doc;
    final fields = <String, dynamic>{};
    void set(String key, Object? value) {
      final old = d[key];
      if ('${old ?? ''}' != '${value ?? ''}') fields[key] = value;
    }

    set('title', _c['title']!.text.trim());
    set('source', _c['source']!.text.trim());
    set('volume', _c['volume']!.text.trim());
    set('issue', _c['issue']!.text.trim());
    set('pages', _c['pages']!.text.trim());
    set('abstract', _c['abstract']!.text.trim());
    set('type', _type);
    final year = int.tryParse(_c['year']!.text.trim());
    if (year != d['year']) fields['year'] = year;
    final authors = _textToAuthors(_c['authors']!.text);
    if (_authorsToText(authors) != _authorsToText(d['authors'] as List?)) fields['authors'] = authors;
    final doi = _c['doi']!.text.trim();
    final ids = Map<String, dynamic>.from((d['identifiers'] as Map?) ?? {});
    if ((ids['doi'] ?? '') != doi) {
      if (doi.isEmpty) {
        ids.remove('doi');
      } else {
        ids['doi'] = doi;
      }
      fields['identifiers'] = ids;
    }
    if (fields.isNotEmpty) Library.instance.updateDocument(d['id'] as String, fields);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final t = Strings.of(context);
    Widget tf(String key, String label, {int lines = 1, TextInputType? kb}) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: _c[key],
        minLines: lines,
        maxLines: lines == 1 ? 1 : lines + 4,
        keyboardType: kb,
        decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
      ),
    );
    return AlertDialog(
      title: Text(t['paper.edit']),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: DropdownButtonFormField<String>(
                  initialValue: _type,
                  decoration: InputDecoration(labelText: t['field.type'], border: const OutlineInputBorder()),
                  items: [for (final ty in documentTypes) DropdownMenuItem(value: ty, child: Text(t.typeName(ty)))],
                  onChanged: (v) => setState(() => _type = v ?? _type),
                ),
              ),
              tf('title', t['field.title'], lines: 2),
              tf('authors', t['field.authorsOnePerLine'], lines: 3),
              tf('source', t['field.source']),
              Row(
                children: [
                  Expanded(child: tf('year', t['field.year'], kb: TextInputType.number)),
                  const SizedBox(width: 8),
                  Expanded(child: tf('volume', t['field.volume'])),
                  const SizedBox(width: 8),
                  Expanded(child: tf('issue', t['field.issue'])),
                  const SizedBox(width: 8),
                  Expanded(child: tf('pages', t['field.pages'])),
                ],
              ),
              tf('doi', 'DOI'),
              tf('abstract', t['field.abstract'], lines: 4),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(t['common.cancel'])),
        FilledButton(onPressed: _save, child: Text(t['common.save'])),
      ],
    );
  }
}

/// Citation dialog: choose a style, copy the formatted reference, or copy BibTeX / RIS.
Future<void> showCite(BuildContext context, List<Map<String, dynamic>> docs) {
  return showDialog(
    context: context,
    builder: (_) => _CiteDialog(docs: docs),
  );
}

class _CiteDialog extends StatefulWidget {
  const _CiteDialog({required this.docs});
  final List<Map<String, dynamic>> docs;
  @override
  State<_CiteDialog> createState() => _CiteDialogState();
}

class _CiteDialogState extends State<_CiteDialog> {
  String _style = Db.instance.meta('cite_style') ?? 'apa';

  @override
  Widget build(BuildContext context) {
    final t = Strings.of(context);
    final text = switch (_style) {
      'bibtex' => widget.docs.map(Citations.bibtex).join('\n\n'),
      'ris' => widget.docs.map(Citations.ris).join('\n'),
      _ => widget.docs.map((d) => Citations.format(d, _style)).join('\n\n'),
    };
    return AlertDialog(
      title: Text(t['cite.title']),
      content: SizedBox(
        width: 600,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final s in [...Citations.styles, 'bibtex', 'ris'])
                  ChoiceChip(
                    label: Text(t['cite.$s']),
                    selected: _style == s,
                    onSelected: (_) {
                      setState(() => _style = s);
                      Db.instance.setMeta('cite_style', s);
                    },
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              constraints: const BoxConstraints(maxHeight: 320),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
                borderRadius: BorderRadius.circular(8),
              ),
              child: SingleChildScrollView(
                child: SelectableText(
                  text,
                  style: _style == 'bibtex' || _style == 'ris'
                      ? const TextStyle(fontFamily: 'monospace', fontSize: 13)
                      : null,
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(t['common.close'])),
        FilledButton.icon(
          onPressed: () {
            Clipboard.setData(ClipboardData(text: text));
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t['cite.copied'])));
            Navigator.pop(context);
          },
          icon: const Icon(Icons.copy),
          label: Text(t['cite.copy']),
        ),
      ],
    );
  }
}


/// The abstract, with its own A− / A+ size buttons (kept on the tablet, on top of the app's text size).
class _Abstract extends StatefulWidget {
  const _Abstract({required this.text});
  final String text;
  @override
  State<_Abstract> createState() => _AbstractState();
}

class _AbstractState extends State<_Abstract> {
  static const _min = 0.8, _max = 2.4;
  double get _size => double.tryParse(Db.instance.meta('abstract_size') ?? '') ?? 1.0;

  void _change(double by) {
    final v = (_size + by).clamp(_min, _max);
    Db.instance.setMeta('abstract_size', (v - 1.0).abs() < 0.01 ? null : v.toStringAsFixed(1));
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final t = Strings.of(context);
    final theme = Theme.of(context);
    final base = theme.textTheme.bodyLarge!;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text(t['field.abstract'], style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.outline)),
          const Spacer(),
          IconButton(
            key: const Key('abstract-smaller'),
            tooltip: t['abstract.smaller'],
            visualDensity: VisualDensity.compact,
            onPressed: _size <= _min ? null : () => _change(-0.2),
            icon: const Icon(Icons.text_decrease),
          ),
          IconButton(
            key: const Key('abstract-larger'),
            tooltip: t['abstract.larger'],
            visualDensity: VisualDensity.compact,
            onPressed: _size >= _max ? null : () => _change(0.2),
            icon: const Icon(Icons.text_increase),
          ),
        ]),
        SelectableText(
          widget.text,
          key: const Key('abstract-text'),
          style: base.copyWith(fontSize: (base.fontSize ?? 16) * _size, height: 1.5),
        ),
      ]),
    );
  }
}
