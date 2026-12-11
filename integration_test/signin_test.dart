// Sign-in screen: "Sign in with Mendeley" opens Mendeley's real sign-in page. Run WITHOUT a dev
// sign-in. Stops before typing anything.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:m2/api/auth.dart';
import 'package:m2/data/db.dart';
import 'package:m2/main.dart' as app;

import 'app_test.dart' show pumpFor, waitFor, tap, step;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('M2: sign-in page opens', (t) async {
    // iOS keeps the saved sign-in even when the app is deleted: sign out first.
    await Db.instance.open();
    await Auth.instance.load();
    if (Auth.instance.isSignedIn) {
      await Auth.instance.signOut();
      Db.instance.wipe();
    }
    app.main();
    await pumpFor(t, 3000);
    await waitFor(t, find.text('Sign in with Mendeley'));
    debugPrint('M2TEST SHOT welcome');
    await pumpFor(t, 3000);
    await tap(t, find.text('Sign in with Mendeley'));
    await pumpFor(t, 12000);
    expect(t.takeException(), isNull);
    debugPrint('M2TEST SHOT signin');
    await pumpFor(t, 4000);
    step('SIGN-IN PAGE SHOWN');
  }, timeout: const Timeout(Duration(minutes: 3)));
}
