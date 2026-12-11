// Demo mode: "Try with sample papers" opens a built-in library with no account; leaving clears it.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:m2/data/db.dart';
import 'package:m2/main.dart' as app;
import 'package:pdfrx/pdfrx.dart';

import 'app_test.dart' show pumpFor, waitFor, tap, step, inDialog;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('M2: demo mode', (t) async {
    app.main();
    await pumpFor(t, 3000);
    if (find.byKey(const Key('try-demo')).evaluate().isEmpty) {
      step('Sign out first');
      await tap(t, find.byType(PopupMenuButton<String>).last);
      await tap(t, find.text('Sign out').last);
      await tap(t, inDialog(find.text('OK')));
      await waitFor(t, find.byKey(const Key('try-demo')));
    }
    await tap(t, find.byKey(const Key('try-demo')), 2000);
    await waitFor(t, find.byKey(const Key('demo-banner')));
    expect(Db.instance.documents(view: 'all').length, 3);
    step('Sample library: 3 papers');
    await tap(t, find.text('Reading Research Papers Away from the Desk').first);
    debugPrint('M2TEST SHOT demo');
    await pumpFor(t, 3000);
    await tap(t, find.text('Read'), 300);
    await waitFor(t, find.byType(PdfViewer));
    await pumpFor(t, 2500);
    debugPrint('M2TEST SHOT demoreader');
    await pumpFor(t, 3000);
    await t.pageBack();
    await pumpFor(t);
    expect(Db.instance.pendingCount, 0, reason: 'nothing queued for Mendeley in the sample library');
    step('Leave the sample library');
    await tap(t, find.text('Leave sample library').first);
    await tap(t, inDialog(find.text('OK')));
    await waitFor(t, find.byKey(const Key('try-demo')));
    expect(Db.instance.documents(view: 'all'), isEmpty);
    step('DEMO TEST PASSED');
  }, timeout: const Timeout(Duration(minutes: 3)));
}
