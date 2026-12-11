// Swipe actions on papers (right: read; left: Archive / Delete for good), the side panel tab, folder
// counts and the upright layout. Only changes a test paper it makes itself, and the Archive folder
// if it had to make one. Run like app_test.dart, with the runner that turns the emulator on
// "M2TEST ROT <n> <0|1>".
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:m2/api/mendeley.dart';
import 'package:m2/data/db.dart';
import 'package:m2/data/library.dart';
import 'package:m2/main.dart' as app;
import 'package:path_provider/path_provider.dart';

import 'app_test.dart' show pumpFor, waitFor, tap, inDialog, syncNow, step, server;
import 'offline_test.dart' show tinyPdf;

const title = 'M2 SWIPE TEST paper - safe to delete';

var _rot = 0;
Future<void> rotate(WidgetTester t, int r) async {
  _rot++;
  debugPrint('M2TEST ROT $_rot $r');
  final want = r == 1 ? Orientation.portrait : Orientation.landscape;
  for (var i = 0; i < 120; i++) {
    await pumpFor(t, 500);
    final s = t.view.physicalSize;
    if ((s.height > s.width) == (want == Orientation.portrait)) return;
  }
  throw TestFailure('screen never turned');
}

Future<void> swipe(WidgetTester t, String text, double dx) async {
  await tap(t, find.text('All papers'));
  final f = find.text(text);
  await waitFor(t, f);
  await t.drag(f.first, Offset(dx, 0));
  await pumpFor(t, 800);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('M2: swipes, panel tab, folder counts', (t) async {
    app.main();
    await pumpFor(t, 3000);
    await waitFor(t, find.text('All papers'));
    await syncNow(t);
    final hadArchive = Db.instance.folders().any((f) => Library.archiveNames.contains((f['name'] as String).toLowerCase()));
    step('Archive folder already in Mendeley: $hadArchive');

    String? docId;
    addTearDown(() async {
      for (final d in await Mendeley.instance.getAll('/documents', docType)) {
        if (d['title'] == title) await Mendeley.instance.delete('/documents/${d['id']}');
      }
      if (!hadArchive) {
        for (final f in await Mendeley.instance.getAll('/folders', folderType)) {
          if (f['name'] == 'Archive') await Mendeley.instance.delete('/folders/${f['id']}');
        }
      }
    });

    step('Make a test paper');
    final dir = await getTemporaryDirectory();
    final pdf = File('${dir.path}/m2-swipe-test.pdf')..writeAsBytesSync(tinyPdf('M2 swipe test'));
    await Library.instance.importPdf(pdf, title: title);
    await syncNow(t);
    docId = Db.instance.documents(view: 'all').firstWhere((d) => d['title'] == title)['id'] as String;
    expect((await server(docId))['read'], isNot(true));

    step('Folder counts');
    final folder = Db.instance.folders().first;
    final n = Db.instance.folderTreeCount(folder['id'] as String);
    final row = find.ancestor(of: find.text(folder['name'] as String), matching: find.byType(ListTile));
    expect(find.descendant(of: row.first, matching: find.text('$n')), findsOneWidget);
    step('  "${folder['name']}" shows $n');
    debugPrint('M2TEST SHOT landscape');
    await pumpFor(t, 3000);

    step('Swipe right: mark as read, and back');
    await swipe(t, title, 300);
    debugPrint('M2TEST SHOT swiperight');
    await pumpFor(t, 3000);
    await tap(t, find.text('Mark as read').last);
    expect(Db.instance.document(docId)!['read'], isTrue);
    step('  a long swipe does it straight away');
    await tap(t, find.text('All papers'));
    await t.fling(find.text(title).first, const Offset(1200, 0), 3000);
    await pumpFor(t, 1500);
    expect(Db.instance.document(docId)!['read'], isFalse);
    await swipe(t, title, 300);
    await tap(t, find.text('Mark as read').last);
    await syncNow(t);
    expect((await server(docId))['read'], isTrue);

    step('Swipe left: Archive');
    await swipe(t, title, -300);
    debugPrint('M2TEST SHOT swipeleft');
    await pumpFor(t, 3000);
    await tap(t, find.text('Archive').last);
    await syncNow(t);
    final archive = Db.instance.meta('archive_folder')!;
    expect(archive.startsWith('local-'), isFalse);
    expect((await server(docId))['folder_uuids'], contains(archive));
    final serverFolders = await Mendeley.instance.getAll('/folders', folderType);
    expect(serverFolders.where((f) => f['id'] == archive).single['name'], hadArchive ? isNotNull : 'Archive');
    step('  in the Archive folder in Mendeley');

    step('Swipe left: Delete for good (asks first)');
    await swipe(t, title, -300);
    await tap(t, find.text('Delete').last);
    await tap(t, inDialog(find.text('Cancel')));
    expect(Db.instance.document(docId), isNotNull);
    await swipe(t, title, -300);
    await tap(t, find.text('Delete').last);
    await tap(t, inDialog(find.text('Delete for good')));
    expect(Db.instance.document(docId), isNull);
    await syncNow(t);
    final gone = await Mendeley.instance.getAll('/documents', docType);
    expect(gone.where((d) => d['id'] == docId), isEmpty);
    expect((await Mendeley.instance.getAll('/trash', docType)).where((d) => d['id'] == docId), isEmpty);
    step('  gone from Mendeley, not in its Trash');

    step('Side panel tab');
    await tap(t, find.byKey(const Key('panel-handle')));
    expect(find.text('Favourites'), findsNothing);
    debugPrint('M2TEST SHOT hidden');
    await pumpFor(t, 3000);
    await tap(t, find.byKey(const Key('panel-handle')));
    expect(find.text('Favourites'), findsOneWidget);

    step('Upright: panel about 40 %');
    await rotate(t, 1);
    final w = t.getSize(find.byKey(const Key('sidebar'))).width;
    final screen = t.view.physicalSize.width / t.view.devicePixelRatio;
    step('  panel ${w.round()} of ${screen.round()}');
    expect(w / screen, closeTo(0.4, 0.01));
    debugPrint('M2TEST SHOT portrait');
    await pumpFor(t, 3000);
    debugPrint('M2TEST ROT 99 0'); // back to landscape (the runner also does this at the end)

    step('SWIPE TEST PASSED');
  }, timeout: const Timeout(Duration(minutes: 8)));
}
