import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../l10n/strings.dart';
import '../services/rankings.dart';

/// "Journal rankings": import the AJG (ABS) and VHB lists as CSV files, see and remove them.
Future<void> showRankingsDialog(BuildContext context) => showDialog(
      context: context,
      builder: (c) => const _RankingsDialog(),
    );

class _RankingsDialog extends StatefulWidget {
  const _RankingsDialog();
  @override
  State<_RankingsDialog> createState() => _RankingsDialogState();
}

class _RankingsDialogState extends State<_RankingsDialog> {
  String? _message;
  bool _busy = false;

  Future<void> _import() async {
    final t = Strings.of(context);
    final picked = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['csv', 'txt']);
    final f = picked.firstOrNull;
    if (f == null || f.path == null) return;
    setState(() => _busy = true);
    try {
      final bytes = await File(f.path!).readAsBytes();
      final r = Rankings.import(utf8.decode(bytes, allowMalformed: true), f.name);
      _message = t.f('rank.imported', {'kind': r.scheme, 'n': r.count});
    } on FormatException {
      _message = t['rank.unreadable'];
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Strings.of(context);
    final lists = Rankings.lists();
    return AlertDialog(
      title: Text(t['rank.title']),
      scrollable: true,
      content: SizedBox(
        width: 480,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(t['rank.help']),
          const SizedBox(height: 12),
          if (lists.isEmpty) Text(t['rank.none'], style: TextStyle(color: Theme.of(context).colorScheme.outline)),
          for (final e in lists.entries)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.workspace_premium_outlined),
              title: Text(t.f('rank.list', {'kind': e.key, 'n': e.value.count})),
              subtitle: Text(e.value.file),
              trailing: IconButton(
                tooltip: t['rank.remove'],
                icon: const Icon(Icons.delete_outline),
                onPressed: () => setState(() => Rankings.remove(e.key)),
              ),
            ),
          if (_message != null) ...[const SizedBox(height: 8), Text(_message!, key: const Key('rank-message'))],
        ]),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : _import,
          child: Text(_busy ? t['rank.importing'] : t['rank.import']),
        ),
        FilledButton(onPressed: () => Navigator.pop(context), child: Text(t['common.close'])),
      ],
    );
  }
}
