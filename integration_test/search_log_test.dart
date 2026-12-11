// Shared search log: a Scopus search adds a line to the "Search log" entry's notes, and an added
// paper gets a "Found:" line. Everything this test makes is removed at the end. Run like
// app_test.dart with M2_TEST_SCOPUS_KEY.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:m2/api/mendeley.dart';
import 'package:m2/api/scopus.dart';
import 'package:m2/data/db.dart';
import 'package:m2/main.dart' as app;
import 'package:m2/services/search_log.dart';

import 'app_test.dart' show pumpFor, waitFor, tap, syncNow, step;

const scopusKey = String.fromEnvironment('M2_TEST_SCOPUS_KEY');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('M2: shared search log', (t) async {
    app.main();
    await pumpFor(t, 3000);
    await waitFor(t, find.byKey(const Key('search-box')));
    await syncNow(t);
    final before = Db.instance.documents(view: 'all').map((d) => d['id']).toSet();
    final hadLog = Db.instance.documents(view: 'tag:${SearchLog.tag}').isNotEmpty;
    addTearDown(() async {
      await Scopus.instance.setKey(null);
      for (final d in await Mendeley.instance.getAll('/documents', docType)) {
        final isNewLog = !hadLog && ((d['tags'] as List?) ?? const []).contains(SearchLog.tag);
        if (!before.contains(d['id']) || isNewLog) await Mendeley.instance.delete('/documents/${d['id']}');
      }
      Db.instance.setMeta('search_log_doc', null);
    });
    await Scopus.instance.setKey(scopusKey);

    step('Scopus search from the search box');
    await tap(t, find.byKey(const Key('search-source')));
    await tap(t, find.text('Scopus').last);
    await tap(t, find.byKey(const Key('search-box')));
    await t.enterText(find.byKey(const Key('search-box')), 'franchise internationalization');
    await t.testTextInput.receiveAction(TextInputAction.search);
    await waitFor(t, find.textContaining('Cited by'), seconds: 40);

    step('Add the first result');
    await tap(t, find.text('Add').first);
    await pumpFor(t, 2000);
    await syncNow(t);

    final logId = Db.instance.documents(view: 'tag:${SearchLog.tag}').single['id'] as String;
    final log = (await Mendeley.instance.getAll('/annotations', annType, {'document_id': logId}))
        .firstWhere((a) => a['type'] == 'note')['text'] as String;
    step('  log in Mendeley: ${log.split('\n').last}');
    expect(log, contains('| M2 | Scopus |'));
    expect(log, contains('franchise internationalization'));

    final added = Db.instance.documents(view: 'all').where((d) => !before.contains(d['id']) && d['id'] != logId).single;
    final found = (await Mendeley.instance.getAll('/annotations', annType, {'document_id': added['id'] as String}))
        .firstWhere((a) => a['type'] == 'note')['text'] as String;
    step('  paper note: $found');
    expect(found, startsWith('Found: '));
    expect(found, contains('1st of'));

    await tap(t, find.byKey(const Key('search-source')));
    await tap(t, find.text('My library').last);
    step('SEARCH LOG TEST PASSED');
  }, timeout: const Timeout(Duration(minutes: 4)));
}
