// Text size: set it from the menu, check text grows, and visit every screen at the largest size
// without layout errors. Run like app_test.dart. Touches nothing in Mendeley.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:m2/data/db.dart';
import 'package:m2/main.dart' as app;
import 'package:m2/services/text_size.dart';
import 'package:m2/api/mendeley.dart';
import 'package:m2/data/library.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';
import 'dart:io';

import 'offline_test.dart' show tinyPdf;

import 'app_test.dart' show pumpFor, waitFor, tap, inDialog, syncNow, step;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('M2: text size', (t) async {
    app.main();
    await pumpFor(t, 3000);
    await waitFor(t, find.text('All papers'));
    await syncNow(t);
    TextSize.instance.set(1.0);
    await pumpFor(t);
    final normal = t.getSize(find.text('All papers')).height;

    step('Menu → Text size → largest');
    await tap(t, find.byType(PopupMenuButton<String>).last);
    await tap(t, find.text('Text size'));
    final slider = find.byKey(const Key('size-screens'));
    await t.drag(slider, const Offset(600, 0));
    await pumpFor(t);
    expect(TextSize.instance.value, TextSize.max);
    await tap(t, inDialog(find.text('OK')));
    final big = t.getSize(find.text('All papers')).height;
    step('  "All papers" line height $normal → $big');
    expect(big, greaterThan(normal * 1.4));
    expect(Db.instance.meta('text_scale'), '1.60');
    debugPrint('M2TEST SHOT library');
    await pumpFor(t, 6000);

    step('Search box at the largest size: ${t.getSize(find.byType(TextField).first).width} wide');
    await tap(t, find.byKey(const Key('search-source')));
    expect(find.text('Mendeley catalogue'), findsOneWidget);
    debugPrint('M2TEST SHOT sources');
    await pumpFor(t, 4000);
    await tap(t, find.text('My library').last);

    step('Every screen at the largest size');
    final title = Db.instance.documents(view: 'all').first['title'] as String;
    await tap(t, find.text(title).first);
    expect(t.takeException(), isNull);
    debugPrint('M2TEST SHOT details');
    await pumpFor(t, 6000);
    await tap(t, find.byTooltip('Cite'));
    expect(t.takeException(), isNull);
    await tap(t, inDialog(find.text('Close')));
    await tap(t, find.byTooltip('Edit details'));
    expect(t.takeException(), isNull);
    await tap(t, inDialog(find.text('Cancel')));
    await tap(t, find.byTooltip('Sort'));
    expect(t.takeException(), isNull);
    await t.tapAt(const Offset(5, 5));
    await pumpFor(t);
    await tap(t, find.byTooltip('Add paper'));
    expect(t.takeException(), isNull);
    await t.tapAt(const Offset(5, 5));
    await pumpFor(t);
    await tap(t, find.byType(PopupMenuButton<String>).last);
    await tap(t, find.text('Offline reading & sync'));
    await waitFor(t, find.text('Whole library'));
    expect(t.takeException(), isNull);
    debugPrint('M2TEST SHOT offline');
    await pumpFor(t, 6000);
    await t.pageBack();
    await pumpFor(t);

    step('Article pages: open 200 % larger');
    final dir = await getTemporaryDirectory();
    final pdf = File('${dir.path}/m2-textsize-test.pdf')..writeAsBytesSync(tinyPdf('M2 text size test page'));
    addTearDown(() async {
      for (final d in await Mendeley.instance.getAll('/documents', docType)) {
        if (d['title'] == 'M2 TEXTSIZE TEST - safe to delete') await Mendeley.instance.delete('/documents/${d['id']}');
      }
    });
    await Library.instance.importPdf(pdf, title: 'M2 TEXTSIZE TEST - safe to delete');
    await syncNow(t);
    await tap(t, find.text('M2 TEXTSIZE TEST - safe to delete').first);
    await tap(t, find.text('Read'), 300);
    await waitFor(t, find.byType(PdfViewer));
    await pumpFor(t, 2500);
    debugPrint('M2TEST SHOT page100');
    await pumpFor(t, 3000);
    await t.pageBack();
    await pumpFor(t);
    await tap(t, find.byType(PopupMenuButton<String>).last);
    await tap(t, find.text('Text size'));
    await t.drag(find.byKey(const Key('size-pages')), const Offset(600, 0));
    await pumpFor(t);
    expect(PageZoom.instance.value, PageZoom.max);
    await tap(t, inDialog(find.text('OK')));
    expect(Db.instance.meta('page_zoom'), '2.00');
    await tap(t, find.text('Read'), 300);
    await waitFor(t, find.byType(PdfViewer));
    await pumpFor(t, 2500);
    expect(t.takeException(), isNull);
    debugPrint('M2TEST SHOT page200');
    await pumpFor(t, 3000);
    await t.pageBack();
    await pumpFor(t);

    step('Cancel keeps the old size; Reset goes back to 100%');
    await tap(t, find.byType(PopupMenuButton<String>).last);
    await tap(t, find.text('Text size'));
    await tap(t, inDialog(find.text('Reset')));
    expect(TextSize.instance.value, 1.0);
    await tap(t, inDialog(find.text('Cancel')));
    expect(TextSize.instance.value, TextSize.max);
    await tap(t, find.byType(PopupMenuButton<String>).last);
    await tap(t, find.text('Text size'));
    await tap(t, inDialog(find.text('Reset')));
    await tap(t, inDialog(find.text('OK')));
    expect(TextSize.instance.value, 1.0);
    expect(Db.instance.meta('text_scale'), isNull);
    expect(Db.instance.meta('page_zoom'), isNull);

    step('TEXT SIZE TEST PASSED');
  }, timeout: const Timeout(Duration(minutes: 6)));
}
