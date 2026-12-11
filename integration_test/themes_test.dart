// Themes on passages, archive reasons, duplicate finder: all in the sample library (nothing is
// sent to Mendeley). Run like app_test.dart.
import 'package:flutter/material.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:m2/data/db.dart';
import 'package:m2/data/library.dart';
import 'package:m2/main.dart' as app;
import 'package:m2/screens/theme_picker.dart';
import 'package:m2/services/themes.dart';

import 'app_test.dart' show pumpFor, waitFor, tap, step, inDialog;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('M2: themes, archive reasons, duplicates', (t) async {
    app.main();
    await pumpFor(t, 3000);
    if (find.byKey(const Key('try-demo')).evaluate().isEmpty) {
      await tap(t, find.byType(PopupMenuButton<String>).last);
      await tap(t, find.text('Sign out').last);
      await tap(t, inDialog(find.text('OK')));
      await waitFor(t, find.byKey(const Key('try-demo')));
      await pumpFor(t, 1500);
    }
    await tap(t, find.byKey(const Key('try-demo')), 2000);
    await waitFor(t, find.byKey(const Key('demo-banner')));

    step('Theme picker: choose a new theme and a comment');
    final h = Db.instance.annotations('demo-paper-0').firstWhere((a) => a['type'] == 'highlight');
    final ctx = t.element(find.byKey(const Key('search-box')));
    final future = showThemePicker(ctx);
    await pumpFor(t);
    await t.enterText(find.byKey(const Key('new-theme')), 'Offline reading');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await pumpFor(t);
    await t.enterText(find.byKey(const Key('theme-comment')), 'Key motivation for M2');
    debugPrint('M2TEST SHOT picker');
    await pumpFor(t, 3000);
    await tap(t, find.byKey(const Key('theme-save')));
    final picked = await future;
    expect(picked!.themes, ['Offline reading']);
    Themes.set(h, picked.themes, picked.comment);
    await pumpFor(t);
    final note = Themes.noteFor(h, Db.instance.annotations('demo-paper-0'))!;
    expect(note['text'], '[Theme: Offline reading] Key motivation for M2');
    expect((Db.instance.document('demo-paper-0')!['tags'] as List), contains('Offline reading'));

    step('Themes in the side panel, and the passage with its quote and citation');
    await tap(t, find.text('Offline reading').first);
    await waitFor(t, find.textContaining('This sample paper describes'), seconds: 20);
    expect(find.textContaining('Sample & Example (2026), p. 1'), findsOneWidget);
    debugPrint('M2TEST SHOT themes');
    await pumpFor(t, 3000);

    step('Archive with a reason');
    await tap(t, find.text('All papers'));
    final row = find.ancestor(of: find.text('Why Some New Products Spread Faster Across Countries').first, matching: find.byType(Slidable));
    await t.drag(row.first, const Offset(-300, 0));
    await pumpFor(t, 800);
    await tap(t, find.text('Archive').last);
    await t.enterText(find.byKey(const Key('archive-reason')), 'not empirical');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await pumpFor(t, 1500);
    expect((Db.instance.document('demo-paper-2')!['tags'] as List), contains('Archived: not empirical'));
    final tagRow = find.ancestor(of: find.text('Archived: not empirical'), matching: find.byType(ListTile));
    expect(find.descendant(of: tagRow.first, matching: find.text('1')), findsOneWidget);
    step('  tagged "Archived: not empirical", counted 1 in Tags');
    debugPrint('M2TEST SHOT archived');
    await pumpFor(t, 3000);
    step('  next time the reason is one tap');
    await t.drag(find.ancestor(of: find.text('Entering Foreign Markets: Going Direct or Using Partners').first, matching: find.byType(Slidable)).first,
        const Offset(-300, 0));
    await pumpFor(t, 800);
    await tap(t, find.text('Archive').last);
    expect(find.widgetWithText(ActionChip, 'not empirical'), findsOneWidget);
    await tap(t, find.widgetWithText(ActionChip, 'not empirical'));
    expect((Db.instance.document('demo-paper-1')!['tags'] as List), contains('Archived: not empirical'));

    step('Find duplicates');
    Library.instance.addDocument({'title': 'Reading Research Papers Away from the Desk', 'type': 'journal', 'year': 2026});
    await pumpFor(t);
    await tap(t, find.byType(PopupMenuButton<String>).last);
    await tap(t, find.text('Find duplicates').last);
    await waitFor(t, find.textContaining('saved more than once'));
    expect(find.text('Move to Trash'), findsNWidgets(2));
    debugPrint('M2TEST SHOT duplicates');
    await pumpFor(t, 3000);
    await tap(t, find.text('Move to Trash').last);
    await tap(t, inDialog(find.text('Move to Trash')));
    expect(find.text('No duplicates found.'), findsOneWidget);
    await t.pageBack();
    await pumpFor(t);
    Db.instance.wipe();
    step('FEATURES TEST PASSED');
  }, timeout: const Timeout(Duration(minutes: 4)));
}
