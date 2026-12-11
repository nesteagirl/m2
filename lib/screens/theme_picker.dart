import 'package:flutter/material.dart';

import '../l10n/strings.dart';
import '../services/themes.dart';

/// Choose the themes of a highlighted passage (several allowed), and optionally a comment.
/// Returns null when skipped or cancelled.
Future<({List<String> themes, String comment})?> showThemePicker(
  BuildContext context, {
  List<String> selected = const [],
  String comment = '',
  bool focusComment = false,
}) =>
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (c) => _ThemePicker(selected: selected, comment: comment, focusComment: focusComment),
    );

class _ThemePicker extends StatefulWidget {
  const _ThemePicker({required this.selected, required this.comment, required this.focusComment});
  final List<String> selected;
  final String comment;
  final bool focusComment;
  @override
  State<_ThemePicker> createState() => _ThemePickerState();
}

class _ThemePickerState extends State<_ThemePicker> {
  late final _chosen = [...widget.selected];
  late final _choices = {...Themes.choices(), ...widget.selected}.toList();
  final _newCtl = TextEditingController();
  late final _commentCtl = TextEditingController(text: widget.comment);

  void _addNew() {
    final v = _newCtl.text.trim();
    if (v.isEmpty) return;
    setState(() {
      if (!_choices.contains(v)) _choices.insert(0, v);
      if (!_chosen.contains(v)) _chosen.add(v);
      _newCtl.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = Strings.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(24, 16, 24, 24 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(t['theme.title'], style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(t['theme.help'], style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final th in _choices)
              FilterChip(
                label: Text(th),
                selected: _chosen.contains(th),
                onSelected: (on) => setState(() => on ? _chosen.add(th) : _chosen.remove(th)),
              ),
          ]),
          const SizedBox(height: 12),
          TextField(
            key: const Key('new-theme'),
            controller: _newCtl,
            decoration: InputDecoration(
              labelText: t['theme.new'],
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(icon: const Icon(Icons.add), tooltip: t['theme.add'], onPressed: _addNew),
            ),
            onSubmitted: (_) => _addNew(),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('theme-comment'),
            controller: _commentCtl,
            autofocus: widget.focusComment,
            minLines: 1,
            maxLines: 5,
            decoration: InputDecoration(labelText: t['ann.addComment'], border: const OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          Row(children: [
            TextButton(onPressed: () => Navigator.pop(context), child: Text(t['theme.skip'])),
            const Spacer(),
            FilledButton(
              key: const Key('theme-save'),
              onPressed: () {
                _addNew();
                Navigator.pop(context, (themes: _chosen, comment: _commentCtl.text.trim()));
              },
              child: Text(t['common.save']),
            ),
          ]),
        ]),
      ),
    );
  }
}
