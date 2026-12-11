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

/// Chooses what the main search box searches: 'My library', 'Mendeley catalogue' or 'Scopus'.
Future<void> pickSource(WidgetTester t, String from, String to) async {
  expect(find.byTooltip(from), findsOneWidget);
  await tap(t, find.byKey(const Key('search-source')));
  await tap(t, find.text(to).last);
}

Future<void> searchFor(WidgetTester t, String text) async {
  await tap(t, find.byType(TextField).first);
  await t.enterText(find.byType(TextField).first, text);
  await t.testTextInput.receiveAction(TextInputAction.search);
  await pumpFor(t, 300);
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
    expect(find.byTooltip('My library'), findsOneWidget);
    await pickSource(t, 'My library', 'Scopus');
    await searchFor(t, 'market entry');
    await waitFor(t, find.textContaining('Enter your Scopus key first'));

    step('Menu → Scopus key');
    await tap(t, find.byType(PopupMenuButton<String>).last);
    await tap(t, find.text('Scopus key'));
    await t.enterText(find.byKey(const Key('scopus-key')), scopusKey);
    await tap(t, inDialog(find.text('Save and check')));
    await waitFor(t, find.byKey(const Key('scopus-access')), seconds: 40);
    step('  ${t.widget<Text>(find.byKey(const Key('scopus-access'))).data}');
    expect(find.textContaining('Basic access'), findsOneWidget);
    debugPrint('M2TEST SHOT scopuskey');
    await pumpFor(t, 3000);
    await tap(t, inDialog(find.text('Close')));
    expect(await Scopus.instance.key(), scopusKey);

    step('Plain search');
    await searchFor(t, 'market entry');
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
    step('  chips selected: ${find.byType(FilterChip).evaluate().where((e) => (e.widget as FilterChip).selected).map((e) => ((e.widget as FilterChip).label as Text).data).toList()}');
    expect(t.takeException(), isNull);
    debugPrint('M2TEST SHOT filters');
    await pumpFor(t, 5000);
    await tap(t, find.text('Apply'), 300);
    // Wait for the filtered answer from Scopus (the old count stays on screen until it arrives).
    for (var i = 0; i < 200 && (shownTotal(t) == all || shownTotal(t) == -1); i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    final filtered = shownTotal(t);
    step('  filtered total $filtered; saved filters: ${Db.instance.meta('scopus_filters')}');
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
    await syncNow(t);
    final added = Db.instance.documents(view: 'all').where((d) => !before.contains(d['id'])).single;
    final id = added['id'] as String;
    final s = await server(id);
    step('  in Mendeley: "${s['title']}" · ${(s['authors'] as List?)?.length ?? 0} authors · DOI ${(s['identifiers'] as Map?)?['doi']}');
    expect((s['identifiers'] as Map?)?['doi'], isNotNull);
    expect(s.keys.where((k) => k.startsWith('_')), isEmpty);

    step('Filters are remembered');
    await pickSource(t, 'Scopus', 'Mendeley catalogue');
    await pickSource(t, 'Mendeley catalogue', 'Scopus');
    expect(find.text('4'), findsWidgets);
    await tap(t, find.text('Filters'));
    await tap(t, find.text('Clear all'));
    await tap(t, find.text('Apply'));
    expect(Db.instance.meta('scopus_filters'), contains('"docType":[]'));

    step('Mendeley search in the same box');
    await pickSource(t, 'Scopus', 'Mendeley catalogue');
    await searchFor(t, 'diffusion of innovations');
    await waitFor(t, find.text('Add'), seconds: 40);
    expect(find.text('Filters'), findsNothing);

    step('Back to My library: typing filters my papers again');
    await pickSource(t, 'Mendeley catalogue', 'My library');
    expect(find.text('No papers here.'), findsNothing, reason: 'old online search words still filtering the library');
    final mine = Db.instance.documents(view: 'all').first['title'] as String;
    final word = mine.split(' ').firstWhere((w) => w.length > 5, orElse: () => mine.split(' ').first);
    await tap(t, find.byType(TextField).first);
    await t.enterText(find.byType(TextField).first, word);
    await pumpFor(t);
    final fields = find.byType(TextField).evaluate().map((e) => (e.widget as TextField).controller?.text).toList();
    step('  word "$word"; text boxes: $fields; db finds ${Db.instance.documents(view: 'all', search: word).length}');
    await waitFor(t, find.text(mine.trim(), skipOffstage: false), seconds: 5);
    await tap(t, find.byIcon(Icons.close));

    step('Picking a folder or view returns to My library');
    await pickSource(t, 'My library', 'Scopus');
    await tap(t, find.text('Favourites'));
    expect(find.byTooltip('My library'), findsOneWidget);
    await tap(t, find.text('All papers'));

    step('Hide and show the side panel');
    await tap(t, find.byTooltip('Hide side panel'));
    expect(find.text('Favourites'), findsNothing);
    expect(Db.instance.meta('sidebar_hidden'), '1');
    debugPrint('M2TEST SHOT nosidebar');
    await pumpFor(t, 4000);
    await tap(t, find.byTooltip('Show side panel'));
    expect(find.text('Favourites'), findsOneWidget);
    expect(Db.instance.meta('sidebar_hidden'), isNull);
    step('  left swipe on the panel hides it');
    await t.fling(find.byKey(const Key('sidebar')), const Offset(-300, 0), 1500);
    await pumpFor(t);
    expect(find.text('Favourites'), findsNothing);
    await tap(t, find.byTooltip('Show side panel'));
    expect(find.text('Favourites'), findsOneWidget);
    step('  a vertical scroll of the panel does not hide it');
    await t.drag(find.byKey(const Key('sidebar')), const Offset(0, -300));
    await pumpFor(t);
    expect(Db.instance.meta('sidebar_hidden'), isNull);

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
