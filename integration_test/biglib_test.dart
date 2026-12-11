// A big library: 3,000 made-up papers added to the tablet's own copy only (never sent to Mendeley;
// removed at the end), then list, search and folder-count speed are timed.
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:m2/data/db.dart';
import 'package:m2/main.dart' as app;

import 'app_test.dart' show pumpFor, waitFor, tap, syncNow, step;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('M2: big library', (t) async {
    app.main();
    await pumpFor(t, 3000);
    await waitFor(t, find.byKey(const Key('search-box')));
    await syncNow(t);
    final db = Db.instance;
    final folders = db.folders();
    final ids = <String>[];
    addTearDown(() {
      for (final id in ids) {
        db.deleteDocumentLocal(id);
      }
      db.changed();
    });
    final words = ['market', 'entry', 'diffusion', 'consumer', 'brand', 'partner', 'agent', 'export', 'culture',
        'innovation', 'distance', 'channel', 'franchise', 'retail', 'global'];
    var sw = Stopwatch()..start();
    for (var i = 0; i < 3000; i++) {
      final id = 'bigtest-$i';
      ids.add(id);
      db.upsertDocument({
        'id': id,
        'title': 'BIGTEST ${words[i % 15]} ${words[(i * 7) % 15]} study number $i',
        'authors': [{'last_name': 'Author$i', 'first_name': 'A.'}],
        'source': 'Journal ${i % 40}',
        'year': 1990 + i % 35,
        'read': i % 3 == 0,
        'folder_uuids': [if (folders.isNotEmpty) folders[i % folders.length]['id']],
        'created': '2026-01-01T00:00:00Z',
      });
    }
    step('Added 3000 papers in ${sw.elapsedMilliseconds} ms');
    db.changed();
    await pumpFor(t, 1500);
    sw = Stopwatch()..start();
    final all = db.documents(view: 'all');
    step('All papers: ${all.length} listed in ${sw.elapsedMilliseconds} ms');
    sw = Stopwatch()..start();
    final hits = db.documents(view: 'all', search: 'franchise');
    step('Search "franchise": ${hits.length} found in ${sw.elapsedMilliseconds} ms');
    sw = Stopwatch()..start();
    for (final f in folders) {
      db.folderTreeCount(f['id'] as String);
    }
    step('Folder counts for ${folders.length} folders in ${sw.elapsedMilliseconds} ms');
    sw = Stopwatch()..start();
    for (var i = 0; i < 20; i++) {
      db.documents(view: 'all', search: 'bigtest ${words[i % 15]}');
    }
    step('20 searches as you type: ${sw.elapsedMilliseconds} ms total');

    await tap(t, find.text('All papers'));
    final timings = <FrameTiming>[];
    void collect(List<FrameTiming> f) => timings.addAll(f);
    SchedulerBinding.instance.addTimingsCallback(collect);
    final list = find.descendant(of: find.byType(Expanded), matching: find.byType(Scrollable)).last;
    for (var i = 0; i < 6; i++) {
      await t.fling(list, const Offset(0, -2500), 4000);
      await pumpFor(t, 1500);
    }
    SchedulerBinding.instance.removeTimingsCallback(collect);
    final ms = timings.map((f) => f.totalSpan.inMicroseconds / 1000).toList()..sort();
    if (ms.isNotEmpty) {
      step('Scrolling: ${ms.length} frames, median ${ms[ms.length ~/ 2].toStringAsFixed(1)} ms, '
          '95% under ${ms[(ms.length * 0.95).floor().clamp(0, ms.length - 1)].toStringAsFixed(1)} ms, slowest ${ms.last.toStringAsFixed(1)} ms');
    }
    debugPrint('M2TEST SHOT biglib');
    await pumpFor(t, 3000);
    await t.enterText(find.byKey(const Key('search-box')), 'franchise');
    await pumpFor(t, 1000);
    expect(t.takeException(), isNull);
    step('BIG LIBRARY DONE');
  }, timeout: const Timeout(Duration(minutes: 6)));
}
