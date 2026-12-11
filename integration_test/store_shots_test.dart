// App Store screenshots in the sample library (no personal data). Run WITHOUT a dev sign-in, with
// M2_TEST_SCOPUS_KEY for the Scopus shot. The runner takes a screenshot at each "M2TEST SHOT".
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:m2/api/auth.dart';
import 'package:m2/api/scopus.dart';
import 'package:m2/data/db.dart';
import 'package:m2/main.dart' as app;
import 'package:m2/services/appearance.dart';
import 'package:m2/services/speaker.dart';
import 'package:pdfrx/pdfrx.dart';

import 'app_test.dart' show pumpFor, waitFor, tap, step;

const scopusKey = String.fromEnvironment('M2_TEST_SCOPUS_KEY');

Future<void> shot(WidgetTester t, String name) async {
  await pumpFor(t, 1500);
  debugPrint('M2TEST SHOT $name');
  await pumpFor(t, 4000);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('M2: store screenshots', (t) async {
    await Db.instance.open();
    await Auth.instance.load();
    if (Auth.instance.isSignedIn) await Auth.instance.signOut();
    Db.instance.wipe();
    app.main();
    await pumpFor(t, 3000);
    await shot(t, '0_welcome');
    await tap(t, find.byKey(const Key('try-demo')), 2000);
    await waitFor(t, find.byKey(const Key('demo-banner')));
    await tap(t, find.text('Reading Research Papers Away from the Desk').first);
    await shot(t, '1_library');
    await tap(t, find.text('Read'), 300);
    await waitFor(t, find.byType(PdfViewer));
    await shot(t, '2_reader');
    await tap(t, find.byKey(const Key('listen-article')));
    await shot(t, '3_listen');
    await Speaker.instance.stop();
    await t.pageBack();
    await pumpFor(t);
    if (find.byKey(const Key('search-box')).evaluate().isEmpty) {
      await t.pageBack();
      await pumpFor(t);
    }
    if (scopusKey.isNotEmpty) {
      await Scopus.instance.setKey(scopusKey);
      await Scopus.instance.checkAccess();
      await tap(t, find.byKey(const Key('search-source')));
      await tap(t, find.text('Scopus').last);
      await tap(t, find.byKey(const Key('search-box')));
      await t.enterText(find.byKey(const Key('search-box')), 'market entry');
      await t.testTextInput.receiveAction(TextInputAction.search);
      await waitFor(t, find.textContaining('Cited by'), seconds: 40);
      FocusManager.instance.primaryFocus?.unfocus();
      await shot(t, '4_scopus');
      await Scopus.instance.setKey(null);
      await tap(t, find.byKey(const Key('search-source')));
      await tap(t, find.text('My library').last);
    }
    Appearance.instance.set(ThemeMode.dark);
    AppLanguage.instance.set('zh-Hans');
    await pumpFor(t, 1500);
    await shot(t, '5_dark_chinese');
    Appearance.instance.set(ThemeMode.system);
    AppLanguage.instance.set(null);
    Db.instance.wipe();
    step('SCREENSHOTS DONE');
  }, timeout: const Timeout(Duration(minutes: 5)));
}
