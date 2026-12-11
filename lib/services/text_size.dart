import 'package:flutter/material.dart';

import '../data/db.dart';
import '../l10n/strings.dart';

/// The person's chosen text size for the app's own screens (lists, details, notes, menus), on top
/// of the tablet's own setting. Kept on the tablet. PDF pages are zoomed in the reader as before.
class TextSize extends ValueNotifier<double> {
  TextSize._() : super(double.tryParse(Db.instance.meta('text_scale') ?? '') ?? 1.0);
  static final instance = TextSize._();

  static const min = 0.8, max = 1.6;

  void set(double v) {
    value = v.clamp(min, max);
    Db.instance.setMeta('text_scale', value == 1.0 ? null : value.toStringAsFixed(2));
  }
}

/// "Text size" window: a slider for the app's screens with a live sample.
Future<void> showTextSizeDialog(BuildContext context) {
  final t = Strings.of(context);
  final size = TextSize.instance;
  final start = size.value;

  Widget slider(BuildContext c, String title, ValueNotifier<double> n, double min, double max, int steps,
          void Function(double) set, Key key) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: Theme.of(c).textTheme.titleSmall),
        Row(children: [
          const Text('A', style: TextStyle(fontSize: 14)),
          Expanded(
            child: Slider(
              key: key,
              value: n.value,
              min: min,
              max: max,
              divisions: steps,
              label: '${(n.value * 100).round()}%',
              onChanged: set,
            ),
          ),
          const Text('A', style: TextStyle(fontSize: 24)),
          SizedBox(width: 56, child: Text('${(n.value * 100).round()}%', textAlign: TextAlign.end)),
        ]),
      ]);

  return showDialog(
    context: context,
    builder: (c) => ListenableBuilder(
      listenable: size,
      builder: (c, _) => AlertDialog(
        title: Text(t['textSize.title']),
        scrollable: true,
        content: SizedBox(
          width: 460,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            slider(c, t['textSize.screens'], size, TextSize.min, TextSize.max, 8, size.set, const Key('size-screens')),
            Text(t['textSize.sample'], style: Theme.of(c).textTheme.bodyMedium),
          ]),
        ),
        actions: [
          TextButton(
            onPressed: () {
              size.set(1.0);
            },
            child: Text(t['textSize.reset']),
          ),
          TextButton(
            onPressed: () {
              size.set(start);
              Navigator.pop(c);
            },
            child: Text(t['common.cancel']),
          ),
          FilledButton(onPressed: () => Navigator.pop(c), child: Text(t['common.ok'])),
        ],
      ),
    ),
  );
}
