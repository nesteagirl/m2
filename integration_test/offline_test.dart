import 'dart:async';
// Offline use: airplane mode, no connection (Wi-Fi and mobile data off) and an intermittent
// connection, including answers lost mid-request. The computer running the test switches the
// emulator's network when the test prints "M2TEST NET <n> <mode>" (see CLAUDE.md, Offline test).
//
// It only changes things it creates itself (test papers and a test folder, removed at the end).
// Run like app_test.dart.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:m2/api/mendeley.dart';
import 'package:m2/config.dart';
import 'package:m2/data/db.dart';
import 'package:m2/data/library.dart';
import 'package:m2/data/sync.dart';
import 'package:m2/main.dart' as app;
import 'package:m2/services/update_service.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';

import 'app_test.dart' show pumpFor, waitFor, tap, syncNow, step, server;

const title1 = 'M2 OFFLINE TEST paper - safe to delete';
const folderName = 'M2 OFFLINE TEST folder - safe to delete';
const lostFolder = 'M2 OFFLINE TEST lost-reply folder - safe to delete';
const lostDoi = '10.1038/nature14539'; // LeCun, Bengio & Hinton 2015
const tag = 'm2-offline-test';

var _net = 0;

/// --dart-define=M2_SIM_NET=true (iPad simulator, which shares the Mac's connection): the network
/// is cut inside the app instead of by the computer. Every request is sent to a closed local port,
/// so it fails exactly as with no connection.
const _simNet = bool.fromEnvironment('M2_SIM_NET');
bool _simOffline = false;
Timer? _flap;

class _SimNet extends HttpOverrides {
  @override
  String findProxyFromEnvironment(Uri url, Map<String, String>? environment) =>
      _simOffline ? 'PROXY 127.0.0.1:9' : 'DIRECT';
}

/// Asks the computer to switch the emulator's network, then waits until the tablet sees it.
Future<void> network(WidgetTester t, String mode) async {
  _net++;
  debugPrint('M2TEST NET $_net $mode');
  if (_simNet) {
    _flap?.cancel();
    _simOffline = mode != 'on';
    if (mode == 'flap') _flap = Timer.periodic(const Duration(seconds: 3), (_) => _simOffline = !_simOffline);
  }
  final wantOnline = mode == 'on';
  for (var i = 0; i < 90; i++) {
    await pumpFor(t, 1000);
    if (mode == 'flap') return;
    if (await _reachable() == wantOnline) {
      step('  network: $mode');
      return;
    }
  }
  throw TestFailure('network never became $mode');
}

Future<bool> _reachable() async {
  try {
    final c = HttpClient()..connectionTimeout = const Duration(seconds: 3);
    final r = await (await c.getUrl(Uri.parse(Config.apiBase))).close().timeout(const Duration(seconds: 4));
    await r.drain<void>();
    c.close(force: true);
    return true;
  } catch (_) {
    return false;
  }
}

/// A one-page PDF with a line of text, built here so the test needs no files.
List<int> tinyPdf(String text) {
  final objs = [
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R /Resources << /Font << /F1 5 0 R >> >> >>',
    '',
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
  ];
  final stream = 'BT /F1 24 Tf 72 700 Td ($text) Tj ET';
  objs[3] = '<< /Length ${stream.length} >>\nstream\n$stream\nendstream';
  final b = StringBuffer('%PDF-1.4\n');
  final offsets = <int>[];
  for (var i = 0; i < objs.length; i++) {
    offsets.add(b.length);
    b.write('${i + 1} 0 obj\n${objs[i]}\nendobj\n');
  }
  final xref = b.length;
  b.write('xref\n0 ${objs.length + 1}\n0000000000 65535 f \n');
  for (final o in offsets) {
    b.write('${o.toString().padLeft(10, '0')} 00000 n \n');
  }
  b.write('trailer\n<< /Size ${objs.length + 1} /Root 1 0 R >>\nstartxref\n$xref\n%%EOF\n');
  return latin1.encode(b.toString());
}

/// Syncs until the change whose answer is to be lost has been sent (a sync already under way
/// when the change was made does not include it).
Future<void> sendLosingReply() async {
  for (var i = 0; i < 5 && Mendeley.testLoseNextReply != null; i++) {
    await Sync.instance.run();
  }
  expect(Mendeley.testLoseNextReply, isNull, reason: 'the change was never sent');
}

String idByTitle(String title) =>
    Db.instance.documents(view: 'all').firstWhere((d) => d['title'] == title)['id'] as String;

/// Everything shown in the library should still be there and readable without a connection.
Future<void> checkReadingOffline(WidgetTester t, String label, int papers) async {
  step('$label: library, search and the downloaded PDF');
  await tap(t, find.text('All papers'));
  expect(Db.instance.documents(view: 'all').length, papers);
  await t.enterText(find.byKey(const Key('search-box')), 'OFFLINE TEST');
  await pumpFor(t);
  expect(find.text(title1), findsWidgets);
  await tap(t, find.text(title1).first);
  await tap(t, find.text('Read'), 300);
  await waitFor(t, find.byType(PdfViewer), seconds: 30);
  await pumpFor(t, 2500);
  expect(t.takeException(), isNull);
  debugPrint('M2TEST SHOT reader_$label');
  await pumpFor(t, 3000);
  await t.pageBack();
  await pumpFor(t);
  // Upright, details are on their own page: go back to the list too.
  if (find.byKey(const Key('search-box')).evaluate().isEmpty) {
    await t.pageBack();
    await pumpFor(t);
  }
  await t.enterText(find.byKey(const Key('search-box')), '');
  await pumpFor(t);

  step('$label: online searches say a connection is needed');
  await tap(t, find.byKey(const Key('search-source')));
  await tap(t, find.text('Mendeley catalogue').last);
  await tap(t, find.byKey(const Key('search-box')));
  await t.enterText(find.byKey(const Key('search-box')), 'diffusion');
  await t.testTextInput.receiveAction(TextInputAction.search);
  await waitFor(t, find.text('Searching needs a connection.'), seconds: 60);
  await tap(t, find.byKey(const Key('search-source')));
  await tap(t, find.text('My library').last);

  step('$label: the update check stays quiet');
  expect(await UpdateService.check(), isNull);
  expect(find.textContaining('Could not download the M2 update'), findsNothing);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('M2: offline', (t) async {
    if (_simNet) HttpOverrides.global = _SimNet();
    app.main();
    await pumpFor(t, 3000);
    await waitFor(t, find.text('All papers'));
    await network(t, 'on');
    await syncNow(t);

    step('Remove anything left by an earlier failed run (test names only)');
    for (final d in await Mendeley.instance.getAll('/documents', docType, {'view': 'all'})) {
      final ti = d['title'] as String? ?? '';
      if (ti.startsWith('M2 OFFLINE TEST')) {
        step('  removing "$ti"');
        await Mendeley.instance.delete('/documents/${d['id']}');
      }
    }
    for (final f in await Mendeley.instance.getAll('/folders', folderType)) {
      if ((f['name'] as String).startsWith('M2 OFFLINE TEST')) await Mendeley.instance.delete('/folders/${f['id']}');
    }
    await syncNow(t);

    // Whatever happens, remove what this test made (its own papers and folders only).
    final made = <String>{};
    addTearDown(() async {
      for (final d in await Mendeley.instance.getAll('/documents', docType)) {
        if ((d['title'] as String? ?? '').startsWith('M2 OFFLINE TEST')) made.add(d['id'] as String);
      }
      for (final d in made) {
        try {
          await Mendeley.instance.delete('/documents/$d');
        } catch (_) {}
      }
      for (final f in await Mendeley.instance.getAll('/folders', folderType)) {
        if ((f['name'] as String).startsWith('M2 OFFLINE TEST')) await Mendeley.instance.delete('/folders/${f['id']}');
      }
    });

    step('Online: make a test paper with a PDF');
    final dir = await getTemporaryDirectory();
    final pdf = File('${dir.path}/m2-offline-test.pdf')..writeAsBytesSync(tinyPdf('M2 offline test page'));
    await Library.instance.importPdf(pdf, title: title1);
    await syncNow(t);
    final id = idByTitle(title1);
    made.add(id);
    expect(id.startsWith('local-'), isFalse);
    expect(Db.instance.files(id).single['local_path'], isNotNull);
    final papers = Db.instance.documents(view: 'all').length;

    // ------------------------------------------------------------------ airplane mode
    await network(t, 'airplane');
    await checkReadingOffline(t, 'Airplane', papers);

    step('Airplane: changes are kept and waiting');
    Library.instance.updateDocument(id, {'pages': '1-9'});
    Library.instance.setStarred(id, true);
    Library.instance.setTags(id, [tag]);
    Library.instance.setGeneralNote(id, 'Written in airplane mode');
    Library.instance.addAnnotation({
      'document_id': id,
      'type': 'highlight',
      'positions': [
        {'top_left': {'x': 72.0, 'y': 724.0}, 'bottom_right': {'x': 330.0, 'y': 696.0}, 'page': 1},
      ],
      'color': {'r': 255, 'g': 245, 'b': 173},
    });
    await Sync.instance.run();
    await pumpFor(t);
    expect(Sync.instance.state, SyncState.offline);
    expect(Db.instance.pendingCount, greaterThan(0));
    expect(find.byTooltip('Offline: changes are saved on the tablet and sent later.'), findsWidgets);
    debugPrint('M2TEST SHOT airplane');
    await pumpFor(t, 3000);

    step('Airplane off: changes go to Mendeley by themselves');
    await network(t, 'on');
    for (var i = 0; i < 120 && (Db.instance.pendingCount > 0 || Sync.instance.state != SyncState.idle); i++) {
      await pumpFor(t, 500);
    }
    expect(Db.instance.pendingCount, 0, reason: 'did not send by itself: ${Db.instance.outbox()}');
    var s = await server(id);
    expect(s['pages'], '1-9');
    expect(s['starred'], isTrue);
    expect(s['tags'], [tag]);
    var anns = await Mendeley.instance.getAll('/annotations', annType, {'document_id': id});
    expect(anns.where((a) => a['type'] == 'note').single['text'], 'Written in airplane mode');
    expect(anns.where((a) => a['type'] == 'highlight').length, 1);

    // ------------------------------------------------------------------ no connection
    await network(t, 'none');
    await checkReadingOffline(t, 'NoConnection', papers);

    step('No connection: new folder, file the paper, edit the note');
    final folderId = Library.instance.createFolder(folderName);
    Library.instance.addToFolder(id, folderId);
    Library.instance.setGeneralNote(id, 'Written with no connection');
    Library.instance.updateDocument(id, {'pages': '2-10'});
    await Sync.instance.run();
    expect(Sync.instance.state, SyncState.offline);

    await network(t, 'on');
    for (var i = 0; i < 120 && (Db.instance.pendingCount > 0 || Sync.instance.state != SyncState.idle); i++) {
      await pumpFor(t, 500);
    }
    expect(Db.instance.pendingCount, 0, reason: 'state ${Sync.instance.state}; waiting: ${Db.instance.outbox()}');
    final realFolder = Db.instance.allFolders().firstWhere((f) => f['name'] == folderName)['id'] as String;
    s = await server(id);
    expect(s['pages'], '2-10');
    expect(s['folder_uuids'], contains(realFolder));
    anns = await Mendeley.instance.getAll('/annotations', annType, {'document_id': id});
    expect(anns.where((a) => a['type'] == 'note').single['text'], 'Written with no connection');

    // ------------------------------------------------------------------ intermittent
    step('Intermittent: connection drops in and out while changes are sent');
    await network(t, 'flap');
    for (var round = 0; round < 8; round++) {
      Library.instance.updateDocument(id, {'pages': '${round + 1}-${round + 20}'});
      Library.instance.setGeneralNote(id, 'Flaky connection note $round');
      Library.instance.setTags(id, [tag, 'flap-$round']);
      Sync.instance.run();
      await pumpFor(t, 4000);
    }
    await network(t, 'on');
    await syncNow(t);
    s = await server(id);
    expect(s['pages'], '8-27');
    expect(s['tags'], unorderedEquals([tag, 'flap-7']));
    anns = await Mendeley.instance.getAll('/annotations', annType, {'document_id': id});
    expect(anns.where((a) => a['type'] == 'note').single['text'], 'Flaky connection note 7');
    expect(anns.where((a) => a['type'] == 'highlight').length, 1);
    step('  server matches the last change, one note, one highlight');

    step('Intermittent: answers lost after Mendeley saved the change (no duplicates)');
    // Folder
    Mendeley.testLoseNextReply = 'post';
    Library.instance.createFolder(lostFolder);
    await sendLosingReply();
    expect(Sync.instance.state, SyncState.offline);
    await syncNow(t);
    final folders = await Mendeley.instance.getAll('/folders', folderType);
    expect(folders.where((f) => f['name'] == lostFolder).length, 1, reason: 'folder created twice');
    // Paper by DOI
    bool hasLostDoi(Map<String, dynamic> d) => ((d['identifiers'] as Map?)?['doi'] as String?)?.toLowerCase() == lostDoi;
    final already = (await Mendeley.instance.getAll('/documents', docType, {'view': 'all'})).where(hasLostDoi).map((d) => d['id']).toSet();
    Mendeley.testLoseNextReply = 'post';
    Library.instance.addDocument({'title': 'M2 OFFLINE TEST lost reply', 'type': 'journal'}, lookupDoi: lostDoi);
    await sendLosingReply();
    expect(Sync.instance.state, SyncState.offline);
    await syncNow(t);
    final mine = await Mendeley.instance.getAll('/documents', docType, {'view': 'all'});
    final byDoi = mine.where((d) => hasLostDoi(d) && !already.contains(d['id'])).toList();
    made.addAll(byDoi.map((d) => d['id'] as String));
    expect(byDoi.length, 1, reason: 'paper created twice');
    final lostId = byDoi.single['id'] as String;
    // Page note
    Mendeley.testLoseNextReply = 'post';
    Library.instance.addAnnotation({
      'document_id': id,
      'type': 'sticky_note',
      'text': 'Lost-reply page note',
      'positions': [
        {'top_left': {'x': 300.0, 'y': 600.0}, 'bottom_right': {'x': 320.0, 'y': 580.0}, 'page': 1},
      ],
    });
    await sendLosingReply();
    expect(Sync.instance.state, SyncState.offline);
    await syncNow(t);
    anns = await Mendeley.instance.getAll('/annotations', annType, {'document_id': id});
    expect(anns.where((a) => a['text'] == 'Lost-reply page note').length, 1, reason: 'page note created twice');
    // PDF upload with a new paper
    Mendeley.testLoseNextReply = 'upload';
    final pdf2 = File('${dir.path}/m2-offline-test-2.pdf')..writeAsBytesSync(tinyPdf('Second test page'));
    final id2local = await Library.instance.importPdf(pdf2, title: 'M2 OFFLINE TEST second - safe to delete');
    await sendLosingReply();
    expect(Sync.instance.state, SyncState.offline);
    await syncNow(t);
    final id2 = Db.instance.documents(view: 'all').firstWhere((d) => d['title'] == 'M2 OFFLINE TEST second - safe to delete')['id'] as String;
    made.add(id2);
    expect(id2 == id2local, isFalse);
    final files2 = await Mendeley.instance.getAll('/files', fileType, {'document_id': id2});
    expect(files2.length, 1, reason: 'PDF uploaded ${files2.length} times');
    step('  folder, paper, page note and PDF each exist once');

    step('Clean up');
    for (final d in [id, id2, lostId]) {
      await Mendeley.instance.delete('/documents/$d');
    }
    for (final f in folders.where((f) => f['name'] == lostFolder || f['name'] == folderName)) {
      await Mendeley.instance.delete('/folders/${f['id']}');
    }
    await Mendeley.instance.delete('/folders/$realFolder');
    await syncNow(t);
    expect((await Mendeley.instance.getAll('/documents', docType)).where((d) => (d['title'] as String? ?? '').startsWith('M2 OFFLINE TEST')), isEmpty);
    expect((await Mendeley.instance.getAll('/folders', folderType)).where((f) => (f['name'] as String).startsWith('M2 OFFLINE TEST')), isEmpty);

    step('OFFLINE TEST PASSED');
  }, timeout: const Timeout(Duration(minutes: 15)));
}
