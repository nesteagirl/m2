// PDFs for added papers: Elsevier full text with the Scopus key, then Unpaywall. Makes one test
// paper (removed at the end). Run with M2_TEST_SCOPUS_KEY and, for the Unpaywall part,
// M2_UNPAYWALL_EMAIL (any contact address).
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:m2/api/mendeley.dart';
import 'package:m2/api/scopus.dart';
import 'package:m2/api/scopus_filters.dart';
import 'package:m2/data/db.dart';
import 'package:m2/data/library.dart';
import 'package:m2/main.dart' as app;
import 'package:m2/services/pdf_finder.dart';

import 'app_test.dart' show pumpFor, waitFor, syncNow, step;
import 'package:flutter/material.dart';

const scopusKey = String.fromEnvironment('M2_TEST_SCOPUS_KEY');
const title = 'M2 PDF TEST - safe to delete';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('M2: finding PDFs', (t) async {
    app.main();
    await pumpFor(t, 3000);
    await waitFor(t, find.byKey(const Key('search-box')));
    addTearDown(() async {
      await Scopus.instance.setKey(null);
      for (final d in await Mendeley.instance.getAll('/documents', docType)) {
        if (d['title'] == title) await Mendeley.instance.delete('/documents/${d['id']}');
      }
    });
    await Scopus.instance.setKey(scopusKey);

    step('Elsevier route: an open-access Elsevier journal article');
    final f = ScopusFilters()..openAccessOnly = true;
    f.sourceTitle = 'Journal of Business Research';
    final hits = await Scopus.instance.search('consumer', f);
    String? elsDoi;
    for (final r in hits.results) {
      final doi = (r['identifiers'] as Map?)?['doi'] as String?;
      if (doi == null || !doi.startsWith('10.1016/')) continue;
      final got = await PdfFinder.find(doi);
      step('  $doi -> ${got?.source ?? 'none'} ${got == null ? '' : '(${got.bytes.length ~/ 1024} KB)'}');
      if (got?.source == 'elsevier') {
        elsDoi = doi;
        break;
      }
      if (hits.results.indexOf(r) >= 4) break; // a few are enough
    }
    // A basic Scopus key (no institution token) is refused full text by Elsevier: the open-access
    // copy from Unpaywall is then used instead, which is what this checks without an InstToken.
    step('  Elsevier full text with this key: ${elsDoi == null ? 'refused (expected without an institution token)' : 'yes'}');

    step('Unpaywall route: a PLOS article (not Elsevier)');
    const plos = '10.1371/journal.pmed.0020124';
    final oa = await PdfFinder.find(plos);
    step('  $plos -> ${oa?.source ?? 'none'} ${oa == null ? '' : '(${oa.bytes.length ~/ 1024} KB)'}');
    expect(oa?.source, 'openaccess');

    step('Attached to a paper and uploaded to Mendeley');
    final id = Library.instance.addDocument({'title': title, 'type': 'journal', 'identifiers': {'doi': plos}});
    expect(await PdfFinder.attachFor(id, plos), 'openaccess');
    await syncNow(t);
    final real = Db.instance.documents(view: 'all').firstWhere((d) => d['title'] == title)['id'] as String;
    final files = await Mendeley.instance.getAll('/files', fileType, {'document_id': real});
    step('  files in Mendeley: ${files.length} (${files.firstOrNull?['size']} bytes)');
    expect(files.length, 1);
    step('PDF TEST PASSED');
  }, timeout: const Timeout(Duration(minutes: 5)));
}
