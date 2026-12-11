import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import '../data/db.dart';

/// "Try with sample papers": a small built-in library (three sample papers written for M2, with
/// PDFs, a folder, tags, a highlight and a note) so M2 can be tried, and reviewed, without a
/// Mendeley account. Nothing is sent anywhere while it is open; leaving it clears it.
class Demo {
  static bool get active => Db.instance.meta('demo') == '1';

  static Future<void> start({required String folderName, required String note}) async {
    final db = Db.instance;
    db.wipe();
    db.setMeta('demo', '1');
    final now = DateTime.now().toUtc().toIso8601String();
    db.upsertFolder({'id': 'demo-folder', 'name': folderName, 'parent_id': null, 'group_id': null});
    final samples = (jsonDecode(await rootBundle.loadString('assets/demo/samples.json')) as List).cast<Map>();
    for (var i = 0; i < samples.length; i++) {
      final s = samples[i];
      final id = 'demo-paper-$i';
      final authors = (s['authors'] as String).split(', ').map((a) {
        final parts = a.split(' ');
        return {'first_name': parts.first, 'last_name': parts.skip(1).join(' ')};
      }).toList();
      final journal = (s['journal'] as String).split(',').first;
      final year = int.tryParse(RegExp(r'(\d{4})$').firstMatch(s['journal'] as String)?.group(1) ?? '');
      db.upsertDocument({
        'id': id,
        'type': 'journal',
        'title': s['title'],
        'authors': authors,
        'source': journal,
        'year': year,
        'abstract': s['abstract'],
        'read': i == 2,
        'starred': i == 0,
        'tags': i == 0 ? ['sample'] : <String>[],
        'folder_uuids': i < 2 ? ['demo-folder'] : <String>[],
        'created': now,
        'last_modified': now,
      });
      final bytes = (await rootBundle.load('assets/demo/${s['file']}')).buffer.asUint8List();
      final path = '${db.pdfDir.path}/demo-file-$i.pdf';
      await File(path).writeAsBytes(bytes);
      db.upsertFile({'id': 'demo-file-$i', 'document_id': id, 'file_name': s['file'], 'filehash': 'demo-$i', 'size': bytes.length});
      db.setFilePath('demo-file-$i', path);
    }
    // A highlight on the first line of the first paper's abstract, and a note.
    final top = (samples.first['abstract_top'] as num).toDouble() - 16;
    db.upsertAnnotation({
      'id': 'demo-highlight',
      'document_id': 'demo-paper-0',
      'type': 'highlight',
      'positions': [
        {'top_left': {'x': 70.0, 'y': top + 12}, 'bottom_right': {'x': 525.0, 'y': top - 4}, 'page': 1},
      ],
      'color': {'r': 255, 'g': 245, 'b': 173},
      'last_modified': now,
    });
    db.upsertAnnotation({'id': 'demo-note', 'document_id': 'demo-paper-0', 'type': 'note', 'text': note, 'last_modified': now});
    db.changed();
  }

  /// Leaves the sample library: everything in it is removed.
  static void end() => Db.instance.wipe();
}
