import 'package:flutter/material.dart';

import '../data/db.dart';
import '../l10n/strings.dart';

/// Tags that record why a paper was archived look like "Archived: not empirical".
const archivedTagPrefix = 'Archived: ';

/// "Why archive?": one tap on a reason you used before, or type a new one; Skip archives without a
/// reason. Returns the reason, '' for Skip, or null if cancelled (nothing is archived).
Future<String?> askArchiveReason(BuildContext context) {
  final reasons = Db.instance.tags().where((t) => t.startsWith(archivedTagPrefix)).map((t) => t.substring(archivedTagPrefix.length)).toList()
    ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  final ctl = TextEditingController();
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (c) {
      final t = Strings.of(c);
      return Padding(
        padding: EdgeInsets.fromLTRB(24, 16, 24, 24 + MediaQuery.viewInsetsOf(c).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(t['archive.why'], style: Theme.of(c).textTheme.titleMedium),
          const SizedBox(height: 12),
          if (reasons.isNotEmpty)
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final r in reasons) ActionChip(label: Text(r), onPressed: () => Navigator.pop(c, r)),
            ]),
          const SizedBox(height: 12),
          TextField(
            key: const Key('archive-reason'),
            controller: ctl,
            decoration: InputDecoration(
              labelText: t['archive.newReason'],
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                icon: const Icon(Icons.check),
                onPressed: () => ctl.text.trim().isEmpty ? null : Navigator.pop(c, ctl.text.trim()),
              ),
            ),
            onSubmitted: (v) => v.trim().isEmpty ? null : Navigator.pop(c, v.trim()),
          ),
          const SizedBox(height: 12),
          Row(children: [
            TextButton(onPressed: () => Navigator.pop(c), child: Text(t['common.cancel'])),
            const Spacer(),
            TextButton(key: const Key('archive-skip'), onPressed: () => Navigator.pop(c, ''), child: Text(t['theme.skip'])),
          ]),
        ]),
      );
    },
  );
}
