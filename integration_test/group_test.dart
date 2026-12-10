// On-device test of group libraries against the real Mendeley API. Needs a private test group named
// "M2 TEST group - safe to delete" holding one paper with a PDF ("M2 TEST group paper - safe to delete").
// Only that group is touched. Run like app_test.dart.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:m2/api/mendeley.dart';
import 'package:m2/data/db.dart';
import 'package:m2/data/library.dart';
import 'package:m2/main.dart' as app;
import 'package:pdfrx/pdfrx.dart';

import 'app_test.dart' show pumpFor, waitFor, tap, inDialog, syncNow, server, step;

const groupName = 'M2 TEST group - safe to delete';
const groupPaper = 'M2 TEST group paper - safe to delete';
const testDoi = '10.1126/science.1127647';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('M2: group libraries', (t) async {
    app.main();
    await pumpFor(t, 3000);
    await waitFor(t, find.text('All papers'));
    await syncNow(t);

    step('Group shows in the sidebar, separate from my library');
    final g = Db.instance.groups().singleWhere((g) => g['name'] == groupName);
    final gid = g['id'] as String;
    expect(Db.instance.documents(view: 'all').any((d) => d['title'] == groupPaper), isFalse,
        reason: 'group paper leaked into my library');
    await tap(t, find.text(groupName));
    await waitFor(t, find.text(groupPaper));
    final paper = Db.instance.documents(view: 'group:$gid').singleWhere((d) => d['title'] == groupPaper);
    final pid = paper['id'] as String;

    step('Details: edit, tag, read, favourite, general note');
    await tap(t, find.text(groupPaper));
    await tap(t, find.byTooltip('Edit details'));
    await t.enterText(inDialog(find.widgetWithText(TextField, 'Pages')), '11-22');
    await tap(t, inDialog(find.text('Save')));
    await tap(t, find.text('Add tag'));
    await t.enterText(inDialog(find.byType(TextField)), 'm2-group-tag');
    await tap(t, inDialog(find.text('OK')));
    await tap(t, find.byTooltip('Mark as read'));
    await tap(t, find.byTooltip('Add to favourites'));
    await tap(t, find.widgetWithText(TextField, 'Your notes on this paper'));
    await t.enterText(find.widgetWithText(TextField, 'Your notes on this paper'), 'Group note from M2');
    await pumpFor(t, 1500);
    await syncNow(t);
    var s = await server(pid);
    expect(s['pages'], '11-22');
    expect(s['tags'], contains('m2-group-tag'));
    step('  server: read=${s['read']} starred=${s['starred']}');
    var anns = await Mendeley.instance.getAll('/annotations', annType, {'group_id': gid});
    expect(anns.where((a) => a['type'] == 'note' && a['document_id'] == pid).single['text'], 'Group note from M2');

    step('Open the PDF (downloads it)');
    await tap(t, find.text('Read'), 300);
    await waitFor(t, find.byType(PdfViewer), seconds: 60);
    await pumpFor(t, 3000);
    await t.pageBack();
    await pumpFor(t);
    expect(Db.instance.files(pid).first['local_path'], isNotNull);

    step('Highlight and page note in the group paper');
    final box = {'top_left': {'x': 100.0, 'y': 700.0}, 'bottom_right': {'x': 300.0, 'y': 680.0}, 'page': 1};
    Library.instance.addAnnotation(
        {'document_id': pid, 'type': 'highlight', 'positions': [box], 'color': {'r': 255, 'g': 245, 'b': 173}, 'group_id': gid});
    Library.instance.addAnnotation({
      'document_id': pid,
      'type': 'sticky_note',
      'text': 'Group page note from M2',
      'positions': [{'top_left': {'x': 150.0, 'y': 500.0}, 'bottom_right': {'x': 170.0, 'y': 480.0}, 'page': 1}],
      'color': {'r': 255, 'g': 245, 'b': 173},
      'group_id': gid,
    });
    await syncNow(t);
    anns = await Mendeley.instance.getAll('/annotations', annType, {'group_id': gid});
    final hl = anns.where((a) => a['type'] == 'highlight' && a['document_id'] == pid).single;
    expect((hl['positions'] as List).first['top_left']['x'], 100);
    final sn = anns.where((a) => a['type'] == 'sticky_note' && a['document_id'] == pid).single;
    expect(sn['text'], 'Group page note from M2');
    expect((sn['positions'] as List).first['top_left']['y'], 500);

    step('Offline: tick the group, its PDF is kept');
    await tap(t, find.byType(PopupMenuButton<String>).last);
    await tap(t, find.text('Offline reading & sync'));
    await tap(t, find.widgetWithText(CheckboxListTile, groupName));
    expect(Db.instance.groups().singleWhere((x) => x['id'] == gid)['offline'], 1);
    expect(Db.instance.offlineDocumentIds(), contains(pid));
    await tap(t, find.widgetWithText(CheckboxListTile, groupName));
    await t.pageBack();
    await pumpFor(t);

    step('Add a paper by DOI while viewing the group: it goes into the group');
    await tap(t, find.text(groupName));
    await tap(t, find.byTooltip('Add paper'));
    await tap(t, find.text('Add by DOI'));
    await t.enterText(inDialog(find.byType(TextField)), testDoi);
    await tap(t, inDialog(find.text('Look up')), 300);
    await waitFor(t, inDialog(find.text('Add to library')));
    await tap(t, inDialog(find.text('Add to library')));
    await syncNow(t);
    final added = Db.instance.documents(view: 'group:$gid').where((d) => d['id'] != pid).single;
    final aid = added['id'] as String;
    expect(aid.startsWith('local-'), isFalse);
    expect(Db.instance.documents(view: 'all').any((d) => d['id'] == aid), isFalse, reason: 'added to my library instead');
    final onServer = await Mendeley.instance.getAll('/documents', docType, {'group_id': gid});
    expect(onServer.any((d) => d['id'] == aid), isTrue);

    step('Trash and delete it for good');
    await tap(t, find.textContaining('Reducing the dimensionality'));
    await tap(t, find.byTooltip('Move to trash'));
    await tap(t, inDialog(find.text('OK')));
    await syncNow(t);
    await tap(t, find.text('Trash'));
    await tap(t, find.textContaining('Reducing the dimensionality'));
    await tap(t, find.text('Delete for good'));
    await tap(t, inDialog(find.text('Delete for good')));
    await syncNow(t);
    expect(Db.instance.document(aid), isNull);
    await expectLater(server(aid), throwsA(isA<ApiError>()));

    step('GROUP TEST PASSED');
  }, timeout: const Timeout(Duration(minutes: 10)));
}
