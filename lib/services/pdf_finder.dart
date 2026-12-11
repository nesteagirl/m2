import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';

import '../api/scopus.dart';
import '../config.dart';
import '../data/library.dart';

/// Finds a PDF for a paper added from a search: first Elsevier's full text with the person's own
/// Scopus key (and institution token), then a free legal copy found by Unpaywall. Only fetched when
/// the person adds the paper, never in bulk.
class PdfFinder {
  /// Unpaywall asks every app to send a contact address with its requests. It identifies the app,
  /// not the person using it. Set at build time from Brian's Keys folder (m2-unpaywall-email.txt);
  /// without it, the Unpaywall step is skipped.
  static const _unpaywallContact = String.fromEnvironment('M2_UNPAYWALL_EMAIL');

  /// Attaches a PDF to the paper if one is found. Returns 'elsevier', 'openaccess' or null.
  static Future<String?> attachFor(String docId, String doi, {String? fileName}) async {
    final found = await find(doi);
    if (found == null) return null;
    final dir = await getTemporaryDirectory();
    final tmp = File('${dir.path}/m2-found-${DateTime.now().microsecondsSinceEpoch}.pdf');
    await tmp.writeAsBytes(found.bytes);
    await Library.instance.attachPdf(docId, tmp, fileName ?? '${doi.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_')}.pdf');
    await tmp.delete();
    return found.source;
  }

  static Future<({List<int> bytes, String source})?> find(String doi) async {
    try {
      final els = await Scopus.instance.fullTextPdf(doi);
      if (els != null && await _pages(els) > 1) return (bytes: els, source: 'elsevier');
    } catch (e) {
      debugPrint('Elsevier full text not available: $e');
    }
    if (_unpaywallContact.isEmpty) return null;
    try {
      final oa = await _unpaywall(doi);
      if (oa != null) return (bytes: oa, source: 'openaccess');
    } catch (e) {
      debugPrint('Unpaywall copy not available: $e');
    }
    return null;
  }

  static Future<List<int>?> _unpaywall(String doi) async {
    final uri = Uri.https('api.unpaywall.org', '/v2/$doi', {'email': _unpaywallContact});
    final r = await http.get(uri, headers: {'User-Agent': Config.userAgent}).timeout(const Duration(seconds: 20));
    if (r.statusCode != 200) return null;
    final j = jsonDecode(r.body) as Map<String, dynamic>;
    final urls = <String>{
      ?((j['best_oa_location'] as Map?)?['url_for_pdf'] as String?),
      for (final l in (j['oa_locations'] as List?) ?? const []) ?((l as Map)['url_for_pdf'] as String?),
    };
    for (final u in urls) {
      try {
        final pdf = await http.get(Uri.parse(u), headers: {'User-Agent': Config.userAgent}).timeout(const Duration(seconds: 60));
        final b = pdf.bodyBytes;
        if (pdf.statusCode == 200 && b.length > 10000 && String.fromCharCodes(b.take(4)) == '%PDF') return b;
      } catch (_) {}
    }
    return null;
  }

  static Future<int> _pages(List<int> bytes) async {
    final doc = await PdfDocument.openData(Uint8List.fromList(bytes));
    final n = doc.pages.length;
    await doc.dispose();
    return n;
  }
}
