import 'dart:io';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data/db.dart';
import '../data/sync.dart';
import '../l10n/strings.dart';
import 'library_screen.dart' show confirm;

/// "Offline reading": choose which folders and groups are downloaded to the tablet, see sync
/// status, and see any change Mendeley refused.
class OfflineScreen extends StatefulWidget {
  const OfflineScreen({super.key});
  @override
  State<OfflineScreen> createState() => _OfflineScreenState();
}

class _OfflineScreenState extends State<OfflineScreen> {
  final _db = Db.instance;

  @override
  void initState() {
    super.initState();
    _db.addListener(_refresh);
    Sync.instance.addListener(_refresh);
  }

  @override
  void dispose() {
    _db.removeListener(_refresh);
    Sync.instance.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  String _size(int bytes) => bytes > 1 << 30
      ? '${(bytes / (1 << 30)).toStringAsFixed(1)} GB'
      : '${(bytes / (1 << 20)).toStringAsFixed(bytes > 100 << 20 ? 0 : 1)} MB';

  @override
  Widget build(BuildContext context) {
    final t = Strings.of(context);
    final theme = Theme.of(context);
    final s = Sync.instance;
    final files = _db.allFiles();
    final local = files.where((f) => f['local_path'] != null && File(f['local_path'] as String).existsSync()).toList();
    final used = local.fold<int>(0, (n, f) => n + File(f['local_path'] as String).lengthSync());
    final wanted = _db.offlineDocumentIds();
    final wantedFiles = files.where((f) => wanted.contains(f['document_id'])).toList();
    final wantedSize = wantedFiles.fold<int>(0, (n, f) => n + ((f['size'] as int?) ?? 0));
    final missing = wantedFiles.where((f) => !local.contains(f)).length;
    final failed = _db.outbox().where((o) => o['last_error'] != null).toList();
    final last = s.lastSync;

    final statusText = switch (s.state) {
      SyncState.syncing => s.downloadTotal > 0 ? t.f('sync.downloading', {'n': s.downloadDone, 'of': s.downloadTotal}) : t['sync.syncing'],
      SyncState.offline => t['sync.offline'],
      SyncState.error => t['sync.error'],
      SyncState.signedOut => t['sync.signedOut'],
      SyncState.idle => t['sync.done'],
    };

    return Scaffold(
      appBar: AppBar(title: Text(t['menu.offline'])),
      body: ListView(padding: const EdgeInsets.symmetric(vertical: 8), children: [
        ListTile(
          leading: const Icon(Icons.sync),
          title: Text(statusText),
          subtitle: Text([
            if (last != null) t.f('sync.last', {'when': DateFormat('MM/dd/yyyy h:mm a').format(last.toLocal())}),
            if (_db.pendingCount > 0) t.f('sync.pending', {'n': _db.pendingCount}),
          ].join('\n')),
          trailing: FilledButton.tonal(
            onPressed: s.state == SyncState.syncing ? null : s.run,
            child: Text(s.state == SyncState.syncing ? t['sync.syncing'] : t['sync.now']),
          ),
        ),
        if (failed.isNotEmpty) ...[
          const Divider(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(t['sync.refused'], style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.error)),
          ),
          for (final o in failed)
            ListTile(
              dense: true,
              leading: Icon(Icons.error_outline, color: theme.colorScheme.error),
              title: Text(t['outbox.${o['kind']}']),
              subtitle: Text(o['last_error'] as String, maxLines: 3, overflow: TextOverflow.ellipsis),
            ),
        ],
        const Divider(),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Text(t['offline.explain'], style: theme.textTheme.bodyMedium),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Text(
            [
              t.f('offline.chosen', {'n': wantedFiles.length, 'size': _size(wantedSize)}),
              if (missing > 0) t.f('offline.missing', {'n': missing}),
              t.f('offline.used', {'size': _size(used)}),
            ].join(' · '),
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline),
          ),
        ),
        CheckboxListTile(
          value: _db.allOffline,
          title: Text(t['offline.all']),
          secondary: const Icon(Icons.library_books_outlined),
          onChanged: (v) {
            _db.allOffline = v ?? false;
            _db.changed();
          },
        ),
        for (final f in _db.folders())
          CheckboxListTile(
            value: _db.allOffline || f['offline'] == 1,
            title: Text(f['name'] as String),
            secondary: const Icon(Icons.folder_outlined),
            onChanged: _db.allOffline
                ? null
                : (v) {
                    _db.setFolderOffline(f['id'] as String, v ?? false);
                    _db.changed();
                  },
          ),
        for (final g in _db.groups()) ...[
          CheckboxListTile(
            value: g['offline'] == 1,
            title: Text(g['name'] as String),
            subtitle: Text(t['offline.group']),
            secondary: const Icon(Icons.group_outlined),
            onChanged: (v) {
              _db.setGroupOffline(g['id'] as String, v ?? false);
              _db.changed();
            },
          ),
        ],
        Padding(
          padding: const EdgeInsets.all(16),
          child: Wrap(spacing: 12, runSpacing: 12, children: [
            FilledButton.icon(
              onPressed: s.state == SyncState.syncing ? null : s.run,
              icon: const Icon(Icons.download),
              label: Text(t['offline.download']),
            ),
            OutlinedButton.icon(
              onPressed: () async {
                if (!await confirm(context, t['offline.removeConfirm'])) return;
                final n = s.removeUnneededDownloads();
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t.f('offline.removed', {'n': n}))));
                }
              },
              icon: const Icon(Icons.cleaning_services_outlined),
              label: Text(t['offline.remove']),
            ),
          ]),
        ),
      ]),
    );
  }
}
