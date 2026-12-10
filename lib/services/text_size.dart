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

/// "Text size" window: a slider with a live sample.
Future<void> showTextSizeDialog(BuildContext context) {
  final t = Strings.of(context);
  final size = TextSize.instance;
  final start = size.value;
  return showDialog(
    context: context,
    builder: (c) => ValueListenableBuilder<double>(
      valueListenable: size,
      builder: (c, v, _) => AlertDialog(
        title: Text(t['textSize.title']),
        scrollable: true,
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Text('A', style: TextStyle(fontSize: 14)),
              Expanded(
                child: Slider(
                  value: v,
                  min: TextSize.min,
                  max: TextSize.max,
                  divisions: 8,
                  label: '${(v * 100).round()}%',
                  onChanged: size.set,
                ),
              ),
              const Text('A', style: TextStyle(fontSize: 24)),
            ]),
            Center(child: Text('${(v * 100).round()}%', style: Theme.of(c).textTheme.labelLarge)),
            const SizedBox(height: 12),
            Text(t['textSize.sample'], style: Theme.of(c).textTheme.bodyMedium),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => size.set(1.0), child: Text(t['textSize.reset'])),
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
