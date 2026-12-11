// Full on-device test of M2's screens and functions against the real Mendeley API.
//
// It only ever changes things it creates itself: test papers (added by DOI / search) and one test
// folder. Everything it creates is removed at the end. Run on the tablet emulator with a test sign-in:
//
//   flutter test integration_test/app_test.dart -d emulator-5554 `
//     --dart-define=M2_CLIENT_ID=… --dart-define=M2_CLIENT_SECRET=… --dart-define=M2_DEV_REFRESH_TOKEN=…
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:m2/api/mendeley.dart';
import 'package:m2/data/db.dart';
import 'package:m2/data/sync.dart';
import 'package:m2/main.dart' as app;

const testDoi = '10.1126/science.1127647'; // Hinton & Salakhutdinov 2006
const testTitle = 'M2 TEST paper - safe to delete';
const testFolder = 'M2 TEST folder - safe to delete';
const testTag = 'm2-test-tag';

final _log = <String>[];
void step(String s) {
  _log.add(s);
  debugPrint('M2TEST ▶ $s');
}

Future<void> pumpFor(WidgetTester t, [int ms = 600]) async {
  for (var i = 0; i < ms ~/ 100; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> waitFor(WidgetTester t, Finder f, {int seconds = 40}) async {
  for (var i = 0; i < seconds * 5; i++) {
    if (f.evaluate().isNotEmpty) return;
    await t.pump(const Duration(milliseconds: 200));
  }
  final visible = find.byType(Text).evaluate().map((e) => (e.widget as Text).data).whereType<String>().toList();
  throw TestFailure('Timed out waiting for $f\nOn screen: ${visible.take(60).join(' | ')}');
}

Future<void> waitGone(WidgetTester t, Finder f, {int seconds = 40}) async {
  for (var i = 0; i < seconds * 5; i++) {
    if (f.evaluate().isEmpty) return;
    await t.pump(const Duration(milliseconds: 200));
  }
  throw TestFailure('Still showing: $f');
}

Future<void> tap(WidgetTester t, Finder f, [int ms = 600]) async {
  // On iPad the on-screen keyboard moves dialogs while it slides; let it close first.
  if (t.view.viewInsets.bottom > 0) {
    FocusManager.instance.primaryFocus?.unfocus();
    await pumpFor(t, 800);
  }
  // Items in a long list may have been scrolled away (and not built): scroll lists back to the top.
  for (var i = 0; i < 10 && f.evaluate().isEmpty; i++) {
    for (final sc in find.byType(Scrollable).evaluate().toList()) {
      if (!sc.mounted) continue;
      final pos = (sc as StatefulElement).state is ScrollableState ? (sc.state as ScrollableState).position : null;
      if (pos != null && pos.pixels > 0) pos.jumpTo(0);
    }
    await t.pump(const Duration(milliseconds: 200));
  }
  // Still not built: walk each list down until it appears.
  for (final sc in find.byType(Scrollable).evaluate().toList()) {
    if (f.evaluate().isNotEmpty) break;
    if (!sc.mounted) continue;
    final st = (sc as StatefulElement).state;
    if (st is! ScrollableState) continue;
    final pos = st.position;
    while (f.evaluate().isEmpty && pos.pixels < pos.maxScrollExtent) {
      pos.jumpTo((pos.pixels + 250).clamp(0, pos.maxScrollExtent));
      await t.pump(const Duration(milliseconds: 100));
    }
    if (f.evaluate().isEmpty) pos.jumpTo(0);
  }
  await waitFor(t, f);
  if (!t.getRect(f.first).overlaps(Offset.zero & t.view.physicalSize / t.view.devicePixelRatio)) {
    await t.ensureVisible(f.first);
  }
  await t.pump();
  await t.tap(f.first, warnIfMissed: false);
  await pumpFor(t, ms);
}

Finder inDialog(Finder f) => find.descendant(of: find.byType(Dialog), matching: f);

/// Runs a full sync and waits for it, pumping frames meanwhile.
Future<void> syncNow(WidgetTester t) async {
  // Automatic syncs (5 s after a change) may overlap: keep going until everything is sent and idle.
  for (var round = 0; round < 6; round++) {
    var done = false;
    Sync.instance.run().whenComplete(() => done = true);
    for (var i = 0; i < 600 && !done; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    await pumpFor(t, 300);
    if (Sync.instance.state == SyncState.idle && Db.instance.pendingCount == 0) return;
    if (Sync.instance.state == SyncState.error || Sync.instance.state == SyncState.signedOut) break;
  }
  expect(Sync.instance.state, SyncState.idle, reason: 'sync ended in ${Sync.instance.state}: ${Sync.instance.message}');
  expect(Db.instance.pendingCount, 0, reason: 'changes still waiting: ${Db.instance.outbox()}');
}

Future<Map<String, dynamic>> server(String id) async =>
    (await Mendeley.instance.getJson('/documents/$id', docType, {'view': 'all'})) as Map<String, dynamic>;

String idByTitle(String title) =>
    Db.instance.documents(view: 'all').firstWhere((d) => d['title'] == title)['id'] as String;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('M2: every screen and function', (t) async {
    // Sideways, as on a desk (the tests expect the three-column layout).
    await SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    app.main();
    await pumpFor(t, 3000);

    // ------------------------------------------------------------------ library loads
    step('Library loads from Mendeley');
    await waitFor(t, find.text('All papers'));
    await syncNow(t);
    final startCount = Db.instance.documents(view: 'all').length;
    expect(startCount, greaterThan(0));
    final existingIds = Db.instance.documents(view: 'all').map((d) => d['id']).toSet();
    expect(Db.instance.documents(view: 'all').any((d) => (d['identifiers'] as Map?)?['doi'] == testDoi), isFalse,
        reason: 'test DOI already in the real library; pick another');

    // ------------------------------------------------------------------ views and sorting
    for (final v in ['Recently added', 'Favourites', 'Unread', 'Trash', 'All papers']) {
      step('View: $v');
      await tap(t, find.text(v));
      expect(t.takeException(), isNull);
    }
    for (final s in ['Title', 'Author', 'Year', 'Date added']) {
      step('Sort by $s');
      await tap(t, find.byTooltip('Sort'));
      await tap(t, find.text(s).last);
    }
    final firstFolder = Db.instance.folders().first['name'] as String;
    step('Folder view: $firstFolder');
    await tap(t, find.text(firstFolder));
    await tap(t, find.text('All papers'));

    // ------------------------------------------------------------------ search
    final someTitle = Db.instance.documents(view: 'all').first['title'] as String;
    final word = someTitle.split(' ').firstWhere((w) => w.length > 5, orElse: () => someTitle.split(' ').first);
    step('Search details for "$word"');
    await t.enterText(find.byType(TextField).first, word);
    await pumpFor(t);
    expect(find.text(someTitle, skipOffstage: false), findsWidgets);
    await tap(t, find.byIcon(Icons.close));

    // ------------------------------------------------------------------ add by DOI
    step('Add by DOI');
    await tap(t, find.byTooltip('Add paper'));
    await tap(t, find.text('Add by DOI'));
    await t.enterText(inDialog(find.byType(TextField)), testDoi);
    await tap(t, inDialog(find.text('Look up')), 300);
    await waitFor(t, inDialog(find.text('Add to library')));
    expect(inDialog(find.textContaining('Reducing the dimensionality')), findsOneWidget);
    await tap(t, inDialog(find.text('Add to library')));
    await syncNow(t);
    final added = Db.instance.documents(view: 'all').where((d) => !existingIds.contains(d['id'])).toList();
    expect(added.length, 1);
    var id = added.first['id'] as String;
    expect(id.startsWith('local-'), isFalse, reason: 'paper was not created in Mendeley');
    expect((await server(id))['title'], contains('Reducing the dimensionality'));

    // ------------------------------------------------------------------ details: edit
    step('Open details and edit them');
    await tap(t, find.textContaining('Reducing the dimensionality'));
    await tap(t, find.byTooltip('Edit details'));
    final titleField = inDialog(find.widgetWithText(TextField, 'Title'));
    await t.enterText(titleField, testTitle);
    await t.enterText(inDialog(find.widgetWithText(TextField, 'Pages')), '504-509');
    await tap(t, inDialog(find.text('Save')));
    expect(find.text(testTitle, skipOffstage: false), findsWidgets);

    step('Favourite, read/unread');
    await tap(t, find.byTooltip('Add to favourites'));
    await tap(t, find.byTooltip('Mark as read'));
    await tap(t, find.byTooltip('Mark as unread'));
    await tap(t, find.byTooltip('Mark as read'));

    step('Tags');
    await tap(t, find.text('Add tag'));
    await t.enterText(inDialog(find.byType(TextField)), testTag);
    await tap(t, inDialog(find.text('OK')));
    expect(find.text(testTag, skipOffstage: false), findsWidgets);

    step('New folder and add to it');
    await tap(t, find.text('Add to folder'));
    await tap(t, find.text('New folder').last);
    await t.enterText(inDialog(find.byType(TextField)), testFolder);
    await tap(t, inDialog(find.text('OK')), 1000);
    expect(Db.instance.folders().any((f) => f['name'] == testFolder), isTrue, reason: 'folder not created');
    await waitFor(t, find.text(testFolder, skipOffstage: false));

    step('General note');
    await tap(t, find.widgetWithText(TextField, 'Your notes on this paper'));
    await t.enterText(find.widgetWithText(TextField, 'Your notes on this paper'), 'Note written by the M2 test');
    await pumpFor(t, 1500);

    step('Sync and check every change in Mendeley');
    await syncNow(t);
    id = idByTitle(testTitle);
    var s = await server(id);
    expect(s['title'], testTitle);
    expect(s['pages'], '504-509');
    expect(s['starred'], isTrue);
    expect(s['read'], isTrue);
    expect(s['tags'], contains(testTag));
    final folderId = Db.instance.folders().firstWhere((f) => f['name'] == testFolder)['id'] as String;
    expect(folderId.startsWith('local-'), isFalse, reason: 'folder was not created in Mendeley');
    expect(s['folder_uuids'], contains(folderId));
    final notes = (await Mendeley.instance.getAll('/annotations', annType, {'document_id': id}))
        .where((a) => a['type'] == 'note')
        .toList();
    expect(notes.single['text'], 'Note written by the M2 test');

    // ------------------------------------------------------------------ views that should now show it
    step('Favourites / tag / folder views show the paper');
    await tap(t, find.text('Favourites'));
    expect(find.text(testTitle, skipOffstage: false), findsWidgets);
    await tap(t, find.text(testTag));
    expect(find.text(testTitle, skipOffstage: false), findsWidgets);
    await tap(t, find.text(testFolder));
    expect(find.text(testTitle, skipOffstage: false), findsWidgets);
    await tap(t, find.text('All papers'));

    step('Search finds the paper by its note');
    await t.enterText(find.byType(TextField).first, 'written by the M2');
    await pumpFor(t);
    expect(find.text(testTitle, skipOffstage: false), findsWidgets);
    await tap(t, find.byIcon(Icons.close));

    // ------------------------------------------------------------------ cite
    step('Cite in every style');
    await tap(t, find.text(testTitle));
    await tap(t, find.byTooltip('Cite'));
    final expectations = {
      'APA': 'Hinton, G. E., & Salakhutdinov, R. R. (2006).',
      'Harvard': 'Hinton, G.E. and Salakhutdinov, R.R. (2006)',
      'Vancouver': 'Hinton GE, Salakhutdinov RR.',
      'IEEE': 'G. E. Hinton and R. R. Salakhutdinov,',
      'Chicago': 'Hinton, G. E., and R. R. Salakhutdinov.',
      'MLA': 'Hinton, G. E., and R. R. Salakhutdinov.',
      'BibTeX': '@article{',
      'RIS': 'TY  - JOUR',
    };
    for (final e in expectations.entries) {
      await tap(t, inDialog(find.text(e.key)));
      final text = (t.widget<SelectableText>(inDialog(find.byType(SelectableText))).data) ?? '';
      step('  ${e.key}: ${text.split('\n').first}');
      expect(text, contains(e.value), reason: '${e.key} citation: $text');
      expect(text, contains('509'), reason: '${e.key} lacks the edited pages');
    }
    await tap(t, inDialog(find.text('Copy')));

    // ------------------------------------------------------------------ undo tags / folder
    step('Remove tag and folder');
    await tap(t, find.text(testTitle));
    final tagChip = find.widgetWithText(InputChip, testTag);
    await tap(t, find.descendant(of: tagChip, matching: find.byIcon(Icons.clear)));
    final folderChip = find.widgetWithText(InputChip, testFolder);
    await tap(t, find.descendant(of: folderChip, matching: find.byIcon(Icons.clear)));
    await syncNow(t);
    s = await server(id);
    expect((s['tags'] as List?) ?? const [], isNot(contains(testTag)));
    expect((s['folder_uuids'] as List?) ?? const [], isNot(contains(folderId)));

    // ------------------------------------------------------------------ search online
    step('Search online and add a result');
    final before = Db.instance.documents(view: 'all').map((d) => d['id']).toSet();
    await tap(t, find.byKey(const Key('search-source')));
    await tap(t, find.text('Mendeley catalogue').last);
    await tap(t, find.byType(TextField).first);
    await t.enterText(find.byType(TextField).first, 'learning representations by back-propagating errors');
    await t.testTextInput.receiveAction(TextInputAction.search);
    await waitFor(t, find.text('Add'), seconds: 30);
    await tap(t, find.text('Add').first);
    expect(find.byIcon(Icons.check), findsWidgets);
    await tap(t, find.text('All papers'));
    await pumpFor(t);
    await syncNow(t);
    final searchAdded = Db.instance.documents(view: 'all').where((d) => !before.contains(d['id'])).toList();
    expect(searchAdded.length, 1);
    final id2 = searchAdded.first['id'] as String;
    expect(id2.startsWith('local-'), isFalse);

    // ------------------------------------------------------------------ offline screen
    step('Offline reading screen');
    await tap(t, find.byType(PopupMenuButton<String>).last);
    await tap(t, find.text('Offline reading & sync'));
    await waitFor(t, find.text('Whole library'));
    expect(Db.instance.allOffline, isTrue, reason: 'whole library should be offline by default');
    await tap(t, find.widgetWithText(CheckboxListTile, 'Whole library'));
    expect(Db.instance.allOffline, isFalse);
    await tap(t, find.widgetWithText(CheckboxListTile, testFolder));
    expect(Db.instance.folders().firstWhere((f) => f['name'] == testFolder)['offline'], 1);
    await tap(t, find.widgetWithText(CheckboxListTile, testFolder));
    await tap(t, find.text('Remove other downloads'));
    await tap(t, inDialog(find.text('Cancel')));
    await waitGone(t, find.byType(Dialog));
    await pumpFor(t, 800);
    Db.instance.allOffline = true; // back to the default (the tick box itself was checked above)
    Db.instance.changed();
    await tap(t, find.text('Sync now'));
    await t.pageBack();
    await pumpFor(t);

    // ------------------------------------------------------------------ trash, restore, delete
    for (final (paperId, title) in [(id, testTitle), (id2, Db.instance.document(id2)!['title'] as String)]) {
      step('Trash → restore → trash → delete for good: $title');
      await tap(t, find.text('All papers'));
      await tap(t, find.text(title));
      await tap(t, find.byTooltip('Move to trash'));
      await tap(t, inDialog(find.text('OK')));
      await syncNow(t);
      await tap(t, find.text('Trash'));
      await tap(t, find.text(title));
      await tap(t, find.text('Restore'));
      await syncNow(t);
      expect(Db.instance.document(paperId)?['_trashed'], isFalse);
      await tap(t, find.text('All papers'));
      await tap(t, find.text(title));
      await tap(t, find.byTooltip('Move to trash'));
      await tap(t, inDialog(find.text('OK')));
      await tap(t, find.text('Trash'));
      await tap(t, find.text(title));
      await tap(t, find.text('Delete for good'));
      await tap(t, inDialog(find.text('Delete for good')));
      await syncNow(t);
      expect(Db.instance.document(paperId), isNull);
      await expectLater(server(paperId), throwsA(isA<ApiError>()), reason: '$title still exists in Mendeley');
    }

    // ------------------------------------------------------------------ clean up the test folder
    step('Remove test folder');
    await Mendeley.instance.delete('/folders/$folderId');
    await syncNow(t);
    expect(Db.instance.folders().any((f) => f['name'] == testFolder), isFalse);
    expect(Db.instance.documents(view: 'all').length, startCount, reason: 'library size changed');

    // ------------------------------------------------------------------ sign out
    step('Sign out');
    await tap(t, find.byType(PopupMenuButton<String>).last);
    await tap(t, find.text('Sign out'));
    await tap(t, inDialog(find.text('Cancel')));
    expect(find.text('All papers'), findsOneWidget);
    await tap(t, find.byType(PopupMenuButton<String>).last);
    await tap(t, find.text('Sign out'));
    await tap(t, inDialog(find.text('OK')));
    await waitFor(t, find.text('Sign in with Mendeley'));
    expect(Db.instance.documents(view: 'all'), isEmpty);

    step('ALL PASSED');
    debugPrint('M2TEST SUMMARY\n${_log.join('\n')}');
  }, timeout: const Timeout(Duration(minutes: 15)));
}
