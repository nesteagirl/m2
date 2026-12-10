// Scopus search with filters, on the tablet emulator. The Scopus key is passed only at test time
// (--dart-define=M2_TEST_SCOPUS_KEY=…), never stored in the project. Adds one paper from Scopus and
// deletes it again; nothing else in Mendeley is touched.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:m2/api/mendeley.dart';
import 'package:m2/api/scopus.dart';
import 'package:m2/data/db.dart';
import 'package:m2/main.dart' as app;

import 'app_test.dart' show pumpFor, waitFor, tap, inDialog, syncNow, server, step;

const scopusKey = String.fromEnvironment('M2_TEST_SCOPUS_KEY');

int shownTotal(WidgetTester t) {
  final txt = find.textContaining(' of ').evaluate().map((e) => (e.widget as Text).data ?? '').firstWhere(
      (s) => RegExp(r'^\d+ of \d+$').hasMatch(s),
      orElse: () => '');
  return int.tryParse(txt.split(' of ').last) ?? -1;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('M2: Scopus search and filters', (t) async {
    expect(scopusKey, isNotEmpty, reason: 'pass M2_TEST_SCOPUS_KEY');
    app.main();
    await pumpFor(t, 3000);
    await waitFor(t, find.text('All papers'));
    await syncNow(t);
    await Scopus.instance.setKey(null);
    Db.instance.setMeta('scopus_filters', null);

    step('No key yet: Scopus asks for one');
    await tap(t, find.byTooltip('Add paper'));
    await tap(t, find.text('Search online'));
    await tap(t, find.text('Scopus'));
    await t.enterText(find.byType(TextField).first, 'market entry');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await waitFor(t, find.textContaining('Enter your Scopus key first'));
    await t.pageBack();
    await pumpFor(t);

    step('Menu → Scopus key');
    await tap(t, find.byType(PopupMenuButton<String>).last);
    await tap(t, find.text('Scopus key'));
    await t.enterText(inDialog(find.byType(TextField)), scopusKey);
    await tap(t, inDialog(find.text('Save')));
    expect(await Scopus.instance.key(), scopusKey);

    step('Plain search');
    await tap(t, find.byTooltip('Add paper'));
    await tap(t, find.text('Search online'));
    expect(find.text('Scopus'), findsOneWidget);
    await t.enterText(find.byType(TextField).first, 'market entry');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await waitFor(t, find.textContaining(RegExp(r'^25 of \d+$')), seconds: 40);
    final all = shownTotal(t);
    step('  total $all');
    expect(all, greaterThan(1000));

    step('More results');
    await tap(t, find.text('More results'), 300);
    await waitFor(t, find.text('50 of $all'), seconds: 40);

    step('Filters: 2016-2023, Article, Business, open access only');
    await tap(t, find.text('Filters'));
    await t.enterText(find.widgetWithText(TextField, 'From'), '2016');
    await t.enterText(find.widgetWithText(TextField, 'To'), '2023');
    await tap(t, find.widgetWithText(FilterChip, 'Article'));
    await tap(t, find.widgetWithText(FilterChip, 'Business, Management and Accounting'));
    await tap(t, find.text('Open access only'));
    expect(t.takeException(), isNull);
    debugPrint('M2TEST SHOT filters');
    await pumpFor(t, 5000);
    await tap(t, find.text('Apply'), 300);
    await waitFor(t, find.textContaining(' of '), seconds: 40);
    await pumpFor(t, 1000);
    final filtered = shownTotal(t);
    step('  filtered total $filtered');
    expect(filtered, inInclusiveRange(1, all - 1));
    expect(find.text('4'), findsWidgets); // the Filters badge: 4 filters in use

    step('Sort: most cited');
    await tap(t, find.text('Relevance'));
    await tap(t, find.text('Most cited').last, 300);
    await waitFor(t, find.textContaining('Cited by'), seconds: 40);
    await pumpFor(t, 1000);
    final cites = find
        .textContaining('Cited by')
        .evaluate()
        .map((e) => int.parse(RegExp(r'Cited by (\d+)').firstMatch((e.widget as Text).data!)!.group(1)!))
        .toList();
    step('  first citation counts: ${cites.take(5).join(', ')}');
    expect(cites.first, greaterThanOrEqualTo(cites[1]));
    debugPrint('M2TEST SHOT results');
    await pumpFor(t, 5000);

    step('Add the top result to Mendeley');
    final before = Db.instance.documents(view: 'all').map((d) => d['id']).toSet();
    final ticks = find.byIcon(Icons.check).evaluate().length;
    await tap(t, find.text('Add').first);
    expect(find.byIcon(Icons.check).evaluate().length, ticks + 1);
    await t.pageBack();
    await pumpFor(t);
    await syncNow(t);
    final added = Db.instance.documents(view: 'all').where((d) => !before.contains(d['id'])).single;
    final id = added['id'] as String;
    final s = await server(id);
    step('  in Mendeley: "${s['title']}" · ${(s['authors'] as List?)?.length ?? 0} authors · DOI ${(s['identifiers'] as Map?)?['doi']}');
    expect((s['identifiers'] as Map?)?['doi'], isNotNull);
    expect(s.keys.where((k) => k.startsWith('_')), isEmpty);

    step('Filters are remembered');
    await tap(t, find.byTooltip('Add paper'));
    await tap(t, find.text('Search online'));
    expect(find.text('4'), findsWidgets);
    await tap(t, find.text('Filters'));
    await tap(t, find.text('Clear all'));
    await tap(t, find.text('Apply'));
    expect(Db.instance.meta('scopus_filters'), contains('"docType":[]'));
    await t.pageBack();
    await pumpFor(t);

    step('Delete the test paper');
    await Mendeley.instance.delete('/documents/$id');
    await syncNow(t);
    expect(Db.instance.document(id), isNull);

    step('Remove key');
    await tap(t, find.byType(PopupMenuButton<String>).last);
    await tap(t, find.text('Scopus key'));
    await tap(t, inDialog(find.text('Remove key')));
    expect(await Scopus.instance.key(), isNull);
    Db.instance.setMeta('search_source', null);

    step('SCOPUS TEST PASSED');
  }, timeout: const Timeout(Duration(minutes: 8)));
}
