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

/// How much bigger article pages (PDFs) open in the reader than "fit to width". PDF text cannot
/// reflow, so this is a zoom. Kept on the tablet.
class PageZoom extends ValueNotifier<double> {
  PageZoom._() : super(double.tryParse(Db.instance.meta('page_zoom') ?? '') ?? 1.0);
  static final instance = PageZoom._();

  static const min = 1.0, max = 2.0;

  void set(double v) {
    value = v.clamp(min, max);
    Db.instance.setMeta('page_zoom', value == 1.0 ? null : value.toStringAsFixed(2));
  }
}

/// "Text size" window: one slider for the app's screens, one for article pages.
Future<void> showTextSizeDialog(BuildContext context) {
  final t = Strings.of(context);
  final size = TextSize.instance, zoom = PageZoom.instance;
  final start = size.value, startZoom = zoom.value;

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
      listenable: Listenable.merge([size, zoom]),
      builder: (c, _) => AlertDialog(
        title: Text(t['textSize.title']),
        scrollable: true,
        content: SizedBox(
          width: 460,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            slider(c, t['textSize.screens'], size, TextSize.min, TextSize.max, 8, size.set, const Key('size-screens')),
            Text(t['textSize.sample'], style: Theme.of(c).textTheme.bodyMedium),
            const SizedBox(height: 20),
            slider(c, t['textSize.pages'], zoom, PageZoom.min, PageZoom.max, 10, zoom.set, const Key('size-pages')),
            Text(t['textSize.pagesHint'], style: Theme.of(c).textTheme.bodySmall),
          ]),
        ),
        actions: [
          TextButton(
            onPressed: () {
              size.set(1.0);
              zoom.set(1.0);
            },
            child: Text(t['textSize.reset']),
          ),
          TextButton(
            onPressed: () {
              size.set(start);
              zoom.set(startZoom);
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
