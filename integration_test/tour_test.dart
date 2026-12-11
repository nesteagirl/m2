// Screenshot tour of the main screens, in whatever language and light/dark mode the tablet is set
// to (for checking Chinese and dark mode by eye). Makes one test paper with an abstract and a PDF,
// removed at the end. Prints "M2TEST SHOT <name>" for the runner to take each screenshot.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:m2/api/mendeley.dart';
import 'package:m2/data/db.dart';
import 'package:m2/data/library.dart';
import 'package:m2/l10n/strings.dart';
import 'package:m2/main.dart' as app;
import 'package:m2/services/speaker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';

import 'app_test.dart' show pumpFor, waitFor, tap, syncNow, step;
import 'offline_test.dart' show tinyPdf;

const title = 'M2 TOUR TEST - safe to delete';

Future<void> shot(WidgetTester t, String name) async {
  debugPrint('M2TEST SHOT $name');
  await pumpFor(t, 3500);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('M2: screen tour', (t) async {
    app.main();
    await pumpFor(t, 3000);
    await waitFor(t, find.byKey(const Key('search-box')));
    addTearDown(() async {
      await Speaker.instance.stop();
      for (final d in await Mendeley.instance.getAll('/documents', docType)) {
        if (d['title'] == title) await Mendeley.instance.delete('/documents/${d['id']}');
      }
    });
    final s = Strings.of(t.element(find.byType(Scaffold).first));
    step('Language ${s.lang}, ${Theme.of(t.element(find.byType(Scaffold).first)).brightness.name} mode');
    await syncNow(t);

    final dir = await getTemporaryDirectory();
    final pdf = File('${dir.path}/m2-tour.pdf')..writeAsBytesSync(tinyPdf('M2 tour test page'));
    final local = await Library.instance.importPdf(pdf, title: title);
    Library.instance.updateDocument(local, {
      'abstract': 'This paper studies how firms choose between going direct and using local partners when entering '
          'foreign markets. It is a test abstract used to check the screens.',
    });
    await syncNow(t);
    final id = Db.instance.documents(view: 'all').firstWhere((d) => d['title'] == title)['id'] as String;
    await shot(t, 'library');

    final row = find.ancestor(of: find.text(title).first, matching: find.byType(Slidable));
    await t.drag(row.first, const Offset(-300, 0));
    await pumpFor(t, 800);
    await shot(t, 'swipeleft');
    await t.tapAt(const Offset(5, 300));
    await pumpFor(t, 800);
    await t.drag(row.first, const Offset(300, 0));
    await pumpFor(t, 800);
    await shot(t, 'swiperight');
    await t.tapAt(const Offset(5, 300));
    await pumpFor(t, 800);

    for (final item in ['menu.textSize', 'menu.scopus']) {
      await tap(t, find.byType(PopupMenuButton<String>).last);
      await tap(t, find.text(s[item]).last);
      await shot(t, item.replaceAll('.', '_'));
      await t.tapAt(const Offset(5, 5));
      await pumpFor(t, 800);
    }
    await tap(t, find.byType(PopupMenuButton<String>).last);
    await tap(t, find.text(s['menu.offline']).last);
    await shot(t, 'offline');
    await t.pageBack();
    await pumpFor(t);
    await tap(t, find.text(title).first);
    await shot(t, 'details');
    await tap(t, find.byKey(const Key('listen')));
    await pumpFor(t, 1500);
    await shot(t, 'listening');
    await Speaker.instance.stop();

    await tap(t, find.text(s['paper.read']).first, 300);
    await waitFor(t, find.byType(PdfViewer), seconds: 30);
    await pumpFor(t, 2000);
    await shot(t, 'reader');
    await t.pageBack();
    await pumpFor(t);
    if (find.byKey(const Key('search-box')).evaluate().isEmpty) {
      await t.pageBack();
      await pumpFor(t);
    }

    expect(t.takeException(), isNull);
    expect(Db.instance.document(id), isNotNull);
    step('TOUR DONE');
  }, timeout: const Timeout(Duration(minutes: 5)));
}
