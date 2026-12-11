// Read-only: shows what Listen would read from each downloaded PDF (start, end, size), to check the
// clean-up on real articles. Opens nothing and changes nothing (no paper is marked read).
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:m2/data/db.dart';
import 'package:m2/main.dart' as app;
import 'package:m2/services/speaker.dart';

import 'app_test.dart' show pumpFor, step, syncNow;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('M2: listen text on real papers', (t) async {
    app.main();
    await pumpFor(t, 3000);
    await syncNow(t); // downloads and reads the PDFs if not done yet
    final docs = Db.instance.documents(view: 'all');
    var n = 0;
    for (final d in docs) {
      final pages = Db.instance.pageTexts(d['id'] as String);
      if (pages.every((p) => p.trim().isEmpty)) continue;
      final raw = pages.join('\n');
      final text = Speaker.articleText(pages);
      final parts = Speaker.split(text);
      final cut = raw.length - text.length;
      final pageNums = RegExp(r'(^|\n)\s*\d{1,4}\s*(\n|$)').allMatches(raw).length;
      final split = RegExp(r'\w-\s\w').allMatches(text).length;
      step('PAPER ${(d['title'] as String).substring(0, (d['title'] as String).length.clamp(0, 60))}');
      step('  ${pages.length} pages, ${raw.length} chars -> ${text.length} read (${parts.length} parts), '
          'refs cut: ${raw.length > 0 ? (100 * cut / raw.length).round() : 0}%, lone page numbers in raw: $pageNums, '
          'leftover "x- y" splits: $split');
      step('  START: ${text.substring(0, text.length.clamp(0, 260))}');
      step('  END: ${text.substring((text.length - 200).clamp(0, text.length))}');
      if (++n >= 12) break;
    }
    step('LISTEN QUALITY DONE ($n papers)');
  }, timeout: const Timeout(Duration(minutes: 5)));
}
