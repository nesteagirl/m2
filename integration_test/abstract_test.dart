// Abstract size buttons. Makes one test paper (removed at the end). Run like app_test.dart.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:m2/api/mendeley.dart';
import 'package:m2/data/db.dart';
import 'package:m2/data/library.dart';
import 'package:m2/main.dart' as app;

import 'app_test.dart' show pumpFor, waitFor, tap, syncNow, step;

const title = 'M2 ABSTRACT TEST - safe to delete';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('M2: abstract size', (t) async {
    app.main();
    await pumpFor(t, 3000);
    await waitFor(t, find.text('All papers'));
    addTearDown(() async {
      Db.instance.setMeta('abstract_size', null);
      for (final d in await Mendeley.instance.getAll('/documents', docType)) {
        if (d['title'] == title) await Mendeley.instance.delete('/documents/${d['id']}');
      }
    });
    Library.instance.addDocument({
      'title': title,
      'type': 'journal',
      'abstract': 'This abstract checks that its text can be made larger and smaller on the details page.',
    });
    await syncNow(t);
    await tap(t, find.text(title).first);
    double size() => t.widget<SelectableText>(find.byKey(const Key('abstract-text'))).style!.fontSize!;
    final before = size();
    await tap(t, find.byKey(const Key('abstract-larger')));
    await tap(t, find.byKey(const Key('abstract-larger')));
    await tap(t, find.byKey(const Key('abstract-larger')));
    step('  abstract text $before → ${size()}');
    expect(size(), greaterThan(before * 1.5));
    debugPrint('M2TEST SHOT abstract');
    await pumpFor(t, 3000);
    await tap(t, find.byKey(const Key('abstract-smaller')));
    expect(size(), lessThan(before * 1.7));
    step('ABSTRACT TEST PASSED');
  }, timeout: const Timeout(Duration(minutes: 3)));
}
