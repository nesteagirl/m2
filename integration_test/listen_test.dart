// Listen: read a test paper's whole article aloud with the tablet's speech engine. Makes one test
// paper (removed at the end). Run like app_test.dart.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:m2/api/mendeley.dart';
import 'package:m2/data/library.dart';
import 'package:m2/main.dart' as app;
import 'package:m2/services/speaker.dart';
import 'package:path_provider/path_provider.dart';

import 'app_test.dart' show pumpFor, waitFor, tap, syncNow, step;
import 'offline_test.dart' show tinyPdf;

const title = 'M2 LISTEN TEST - safe to delete';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('M2: listen', (t) async {
    app.main();
    await pumpFor(t, 3000);
    await waitFor(t, find.text('All papers'));
    addTearDown(() async {
      await Speaker.instance.stop();
      for (final d in await Mendeley.instance.getAll('/documents', docType)) {
        if (d['title'] == title) await Mendeley.instance.delete('/documents/${d['id']}');
      }
    });

    step('Text is cleaned for listening');
    final cleaned = Speaker.articleText(['Intro-\nduction to the\nstudy.', 'More text here.\nReferences\nSmith 2001.']);
    expect(cleaned, 'Introduction to the study. More text here.');
    expect(Speaker.split('One. Two. Three.', max: 10), ['One. Two.', 'Three.']);
    expect(Speaker.language('这是一个中文摘要的例子', 'zhHant'), 'zh-TW');

    step('Whole article of a test paper');
    final dir = await getTemporaryDirectory();
    final pdf = File('${dir.path}/m2-listen-test.pdf')..writeAsBytesSync(tinyPdf('This is the M2 listening test page'));
    await Library.instance.importPdf(pdf, title: title);
    await syncNow(t);
    await tap(t, find.text(title).first);
    expect(find.byKey(const Key('listen')), findsNothing, reason: 'no abstract, so no Listen on the details page');
    await tap(t, find.text('Read'), 300);
    await tap(t, find.byKey(const Key('listen-article')));
    await waitFor(t, find.byKey(const Key('listen-play')));
    final s = Speaker.instance;
    step('  parts ${s.parts.length}, problem ${s.problem}, playing ${s.playing}: "${s.parts.firstOrNull}"');
    expect(s.problem, isNull);
    expect(s.parts.single, contains('M2 listening test page'));
    debugPrint('M2TEST SHOT listening');
    await pumpFor(t, 3000);
    // Speaks to the end by itself.
    for (var i = 0; i < 30 && s.playing; i++) {
      await pumpFor(t, 500);
    }
    expect(s.playing, isFalse, reason: 'never finished speaking');
    step('LISTEN TEST PASSED');
  }, timeout: const Timeout(Duration(minutes: 4)));
}
