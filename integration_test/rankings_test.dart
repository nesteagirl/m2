// Ranking lists: reads real files if present (kept outside the public repo, in Brian's Dropbox
// Development\M2-test-data, copied to the device's /data/local/tmp by the runner), then checks the
// quality filter on a live Scopus search. Run like app_test.dart, with M2_TEST_SCOPUS_KEY.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:m2/api/scopus.dart';
import 'package:m2/data/db.dart';
import 'package:m2/main.dart' as app;
import 'package:m2/services/rankings.dart';

import 'app_test.dart' show pumpFor, waitFor, tap, step;

const scopusKey = String.fromEnvironment('M2_TEST_SCOPUS_KEY');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const dir = '/data/local/tmp';

  test('VHB list (Marketing area rating, converted to CSV)', () {
    final f = File('$dir/vhb_rating_2024_marketing.csv');
    if (!f.existsSync()) return markTestSkipped('no VHB test file');
    final p = Rankings.parse(f.readAsStringSync(), 'vhb_rating_2024_marketing.csv');
    expect(p.scheme, 'VHB');
    expect(p.rows.length, 157);
    final jm = p.rows.firstWhere((r) => r.title == 'Journal of Marketing');
    expect(jm.rating, 'A+');
    expect(jm.issns, ['15477185']);
    debugPrint('VHB: ${p.rows.length} journals; e.g. ${jm.title} ${jm.rating}');
  });

  test('AJG-style list (Print and Online ISSN columns, 4* ratings)', () {
    final f = File('$dir/ajg_sample.csv');
    if (!f.existsSync()) return markTestSkipped('no AJG test file');
    final p = Rankings.parse(f.readAsStringSync(), 'ajg_sample.csv');
    expect(p.scheme, 'AJG');
    final jm = p.rows.firstWhere((r) => r.title == 'Journal of Marketing');
    expect(jm.rating, '4*');
    expect(jm.issns, ['00222429', '15477185']);
    debugPrint('AJG: ${p.rows.length} journals');
  });

  test('semicolon-separated, quoted titles, unknown file name', () {
    const csv = 'Journal Title;ISSN;Rating\n"Journal of Retailing; special";0022-4359;A\n"Plain Journal";1234-5679;C\n';
    final p = Rankings.parse(csv, 'list.csv');
    expect(p.scheme, 'VHB');
    expect(p.rows.first.title, 'Journal of Retailing; special');
  });

  test('common scale and labels', () {
    expect(Rankings.level('VHB', 'A+'), 4);
    expect(Rankings.level('AJG', '4*'), 4);
    expect(Rankings.level('VHB', 'B'), Rankings.level('AJG', '3'));
    expect(Rankings.best({'AJG': '3', 'VHB': 'A'}), 3);
    expect(Rankings.label({'VHB': 'A', 'AJG': '4'}), 'AJG 4 · VHB A');
    expect(Rankings.normTitle('The Journal of Marketing & Sales'), 'journalofmarketingandsales');
  });

  test('a file without rating column is refused plainly', () {
    expect(() => Rankings.parse('Name,Year\nX,2020\n', 'x.csv'), throwsFormatException);
  });

  testWidgets('M2: import lists, ratings on Scopus results, quality filter', (t) async {
    app.main();
    await pumpFor(t, 3000);
    await waitFor(t, find.byKey(const Key('search-box')));
    addTearDown(() async {
      Rankings.remove('VHB');
      Rankings.remove('AJG');
      Db.instance.setMeta('quality_min', null);
      await Scopus.instance.setKey(null);
    });
    final vhb = Rankings.import(File('$dir/vhb_rating_2024_marketing.csv').readAsStringSync(), 'vhb_rating_2024_marketing.csv');
    final ajg = Rankings.import(File('$dir/ajg_sample.csv').readAsStringSync(), 'ajg_sample.csv');
    step('Imported ${vhb.scheme} ${vhb.count}, ${ajg.scheme} ${ajg.count}');
    expect(Rankings.of(issns: ['0022-2429'], title: 'Journal of Marketing'), {'AJG': '4*', 'VHB': 'A+'});
    expect(Rankings.of(title: 'The Journal of Marketing'), containsPair('VHB', 'A+'));

    step('Menu: Journal rankings shows both lists');
    await tap(t, find.byType(PopupMenuButton<String>).last);
    await tap(t, find.text('Journal rankings').last);
    expect(find.textContaining('VHB: 157 journals'), findsOneWidget);
    debugPrint('M2TEST SHOT rankings');
    await pumpFor(t, 3000);
    await tap(t, find.text('Close').last);

    if (scopusKey.isEmpty) return;
    step('Scopus: ratings on results, filter to rated B/3+');
    await Scopus.instance.setKey(scopusKey);
    await tap(t, find.byKey(const Key('search-source')));
    await tap(t, find.text('Scopus').last);
    await tap(t, find.byKey(const Key('search-box')));
    await t.enterText(find.byKey(const Key('search-box')), 'brand equity');
    await t.testTextInput.receiveAction(TextInputAction.search);
    await waitFor(t, find.textContaining('Cited by'), seconds: 40);
    final before = find.textContaining('Cited by').evaluate().length;
    await tap(t, find.byKey(const Key('quality')));
    await tap(t, find.text('Rated 3+').last);
    await pumpFor(t, 1000);
    final rated = find.textContaining(RegExp(r'(AJG|VHB) ')).evaluate().length;
    step('  $before results shown before, $rated rated results shown after filtering');
    expect(find.textContaining('shown'), findsWidgets);
    debugPrint('M2TEST SHOT quality');
    await pumpFor(t, 3000);
    await tap(t, find.byKey(const Key('quality')));
    await tap(t, find.text('Any journal').last);
    await tap(t, find.byKey(const Key('search-source')));
    await tap(t, find.text('My library').last);
    step('RANKINGS TEST PASSED');
  }, timeout: const Timeout(Duration(minutes: 4)));
}
