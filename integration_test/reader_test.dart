// Reader: open a PDF and show a highlight in the right place. Makes one test paper (removed at the
// end). Run like app_test.dart.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:m2/api/mendeley.dart';
import 'package:m2/data/db.dart';
import 'package:m2/data/library.dart';
import 'package:m2/main.dart' as app;
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';

import 'app_test.dart' show pumpFor, waitFor, tap, syncNow, step, server;
import 'offline_test.dart' show tinyPdf;

const title = 'M2 READER TEST - safe to delete';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('M2: reader and highlight', (t) async {
    app.main();
    await pumpFor(t, 3000);
    await waitFor(t, find.text('All papers'));
    addTearDown(() async {
      for (final d in await Mendeley.instance.getAll('/documents', docType)) {
        if (d['title'] == title) await Mendeley.instance.delete('/documents/${d['id']}');
      }
    });
    final dir = await getTemporaryDirectory();
    final pdf = File('${dir.path}/m2-reader-test.pdf')..writeAsBytesSync(tinyPdf('M2 reader test page'));
    await Library.instance.importPdf(pdf, title: title);
    await syncNow(t);
    final id = Db.instance.documents(view: 'all').firstWhere((d) => d['title'] == title)['id'] as String;
    step('Highlight over the line of text (sent to Mendeley)');
    Library.instance.addAnnotation({
      'document_id': id,
      'type': 'highlight',
      'positions': [
        {'top_left': {'x': 68.0, 'y': 724.0}, 'bottom_right': {'x': 300.0, 'y': 694.0}, 'page': 1},
      ],
      'color': {'r': 255, 'g': 245, 'b': 173},
    });
    await syncNow(t);
    final anns = await Mendeley.instance.getAll('/annotations', annType, {'document_id': id});
    expect(anns.where((a) => a['type'] == 'highlight').length, 1);
    expect((await server(id))['title'], title);
    step('Open it in the reader');
    await tap(t, find.text(title).first);
    await tap(t, find.text('Read'), 300);
    await waitFor(t, find.byType(PdfViewer), seconds: 30);
    await pumpFor(t, 3000);
    expect(t.takeException(), isNull);
    debugPrint('M2TEST SHOT reader');
    await pumpFor(t, 5000);
    step('READER TEST PASSED');
  }, timeout: const Timeout(Duration(minutes: 4)));
}
