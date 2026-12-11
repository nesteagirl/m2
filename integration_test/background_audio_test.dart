// Listen keeps reading while M2 is in the background (screen locked / other app). The runner moves
// M2 to the background when the test prints "M2TEST BG <seconds>". Uses the sample library.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:m2/api/auth.dart';
import 'package:m2/data/db.dart';
import 'package:m2/main.dart' as app;
import 'package:m2/services/speaker.dart';
import 'package:pdfrx/pdfrx.dart';

import 'app_test.dart' show pumpFor, waitFor, tap, step;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('M2: Listen in the background', (t) async {
    await Db.instance.open();
    await Auth.instance.load();
    if (Auth.instance.isSignedIn) await Auth.instance.signOut();
    Db.instance.wipe();
    app.main();
    await pumpFor(t, 3000);
    await tap(t, find.byKey(const Key('try-demo')), 2000);
    await tap(t, find.text('Entering Foreign Markets: Going Direct or Using Partners').first);
    await tap(t, find.text('Read'), 300);
    await waitFor(t, find.byType(PdfViewer));
    Db.instance.setMeta('listen_rate', '2.0');
    await tap(t, find.byKey(const Key('listen-article')));
    await pumpFor(t, 4000);
    final s = Speaker.instance;
    final before = s.index;
    var spoken = 0; // parts finished while M2 was in the background
    var last = s.index;
    void count() {
      if (s.index != last) {
        spoken++;
        last = s.index;
      }
    }
    s.addListener(count);
    final watch = Stopwatch()..start();
    step('Reading part ${before + 1} of ${s.parts.length}; going to the background');
    debugPrint('M2TEST BG 50');
    // Frames stop while M2 is in the background; this returns once it is back in front.
    await pumpFor(t, 3000);
    while (watch.elapsed.inSeconds < 55) {
      await pumpFor(t, 1000);
    }
    step('Back after ${watch.elapsed.inSeconds} s: part ${s.index + 1} of ${s.parts.length}, still playing: ${s.playing}');
    s.removeListener(count);
    step('  parts finished while in the background: $spoken');
    expect(spoken, greaterThan(0), reason: 'reading did not continue in the background');
    await s.stop();
    Db.instance.wipe();
    step('BACKGROUND AUDIO PASSED');
  }, timeout: const Timeout(Duration(minutes: 4)));
}
