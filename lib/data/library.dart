import 'dart:io';

import 'package:path/path.dart' as p;

import 'db.dart';

/// Every change the person makes. Each one is applied to the tablet's copy at once (so it works on
/// a plane) and queued to be sent to Mendeley at the next sync.
class Library {
  Library._();
  static final instance = Library._();
  Db get _db => Db.instance;

  String _now() => DateTime.now().toUtc().toIso8601String();

  // ---------- papers ----------
  void updateDocument(String id, Map<String, dynamic> fields) {
    final d = _db.document(id);
    if (d == null) return;
    d.remove('_trashed');
    _db.upsertDocument({...d, ...fields, 'last_modified': _now()});
    // Merge with a change to the same paper that is still waiting, so only the latest values are sent.
    final pending = _db.outbox().where((o) => o['kind'] == 'doc_patch' && o['target'] == id).toList();
    final merged = <String, dynamic>{};
    for (final o in pending) {
      merged.addAll((o['payload'] as Map)['fields'] as Map<String, dynamic>);
      _db.outboxDone(o['seq'] as int);
    }
    merged.addAll(fields);
    _db.queue('doc_patch', id, {'fields': merged});
    _db.changed();
  }

  void setRead(String id, bool v) => updateDocument(id, {'read': v});
  void setStarred(String id, bool v) => updateDocument(id, {'starred': v});
  void setTags(String id, List<String> tags) => updateDocument(id, {'tags': tags});

  void trash(String id) {
    final d = _db.document(id);
    if (d == null) return;
    d.remove('_trashed');
    _db.upsertDocument(d, trashed: true);
    _db.queue('doc_trash', id, {});
    _db.changed();
  }

  void restore(String id) {
    final d = _db.document(id);
    if (d == null) return;
    d.remove('_trashed');
    _db.upsertDocument(d);
    _db.queue('doc_restore', id, {});
    _db.changed();
  }

  static const archiveNames = {'archive', '归档', '歸檔'};

  /// Files a paper in the Archive folder (made the first time, then remembered by its id) and takes
  /// it out of the folder it was in when archived.
  void archive(String docId, {required String folderName, String? fromFolder}) {
    var archive = _db.meta('archive_folder');
    if (archive == null || !_db.allFolders().any((f) => f['id'] == archive)) {
      // First use: an Archive folder already in the person's Mendeley is used (Brian's request);
      // otherwise one is made. Either way it is remembered by its id from then on.
      archive = _db.folders()
              .where((f) => f['parent_id'] == null && archiveNames.contains((f['name'] as String).trim().toLowerCase()))
              .firstOrNull?['id'] as String? ??
          createFolder(folderName);
      _db.setMeta('archive_folder', archive);
    }
    addToFolder(docId, archive);
    if (fromFolder != null && fromFolder != archive) removeFromFolder(docId, fromFolder);
  }

  void deleteForever(String id) {
    _db.deleteDocumentLocal(id);
    _db.queue('doc_delete', id, {});
    _db.changed();
  }

  /// Adds a paper with the given details (from a DOI lookup, a search result, or typed in).
  String addDocument(Map<String, dynamic> fields, {String? groupId, String? folderId, String? lookupDoi}) {
    final id = Db.localId();
    final clean = Map<String, dynamic>.from(fields)
      ..removeWhere((k, v) => const {'id', 'profile_id', 'link', 'reader_count', 'reader_count_by_academic_status',
            'reader_count_by_subdiscipline', 'reader_count_by_country', 'group_count', 'has_pdf', 'score'}.contains(k) ||
          k.startsWith('_') ||
          v == null);
    clean['type'] ??= 'journal';
    final doc = {
      ...clean,
      'id': id,
      'group_id': ?groupId,
      'created': _now(),
      'last_modified': _now(),
      'folder_uuids': [?folderId],
    };
    _db.upsertDocument(doc);
    _db.queue('doc_create', id, {'fields': clean, 'group_id': ?groupId, 'lookup_doi': ?lookupDoi});
    if (folderId != null) _db.queue('folder_add', id, {'folder_id': folderId});
    _db.changed();
    return id;
  }

  /// Adds a PDF from the tablet. Works offline: the details are filled in from its DOI at the next
  /// sync if one is found in the text.
  Future<String> importPdf(File source, {String? folderId, String? groupId, String? doi, String? title}) async {
    final name = p.basename(source.path);
    final id = addDocument({'title': title ?? p.basenameWithoutExtension(name), 'type': 'journal'},
        folderId: folderId, groupId: groupId, lookupDoi: doi);
    await attachPdf(id, source, name);
    return id;
  }

  /// Attaches a PDF to a paper: kept on the tablet at once, uploaded to Mendeley at the next sync.
  Future<void> attachPdf(String docId, File source, String name) async {
    final fileId = Db.localId();
    final target = File(p.join(_db.pdfDir.path, '$fileId.pdf'));
    await source.copy(target.path);
    _db.upsertFile({'id': fileId, 'document_id': docId, 'file_name': name, 'filehash': null, 'size': await target.length()});
    _db.setFilePath(fileId, target.path);
    _db.queue('file_upload', fileId, {'document_id': docId, 'file_name': name});
    _db.changed();
  }

  // ---------- folders ----------
  void addToFolder(String docId, String folderId) {
    final d = _db.document(docId);
    if (d == null) return;
    d.remove('_trashed');
    final f = {...((d['folder_uuids'] as List?) ?? const []), folderId}.toList();
    _db.upsertDocument({...d, 'folder_uuids': f});
    _db.queue('folder_add', docId, {'folder_id': folderId});
    _db.changed();
  }

  void removeFromFolder(String docId, String folderId) {
    final d = _db.document(docId);
    if (d == null) return;
    d.remove('_trashed');
    final f = ((d['folder_uuids'] as List?) ?? const []).where((x) => x != folderId).toList();
    _db.upsertDocument({...d, 'folder_uuids': f});
    _db.queue('folder_remove', docId, {'folder_id': folderId});
    _db.changed();
  }

  String createFolder(String name, {String? parentId, String? groupId}) {
    final id = Db.localId();
    _db.upsertFolder({'id': id, 'name': name, 'parent_id': parentId, 'group_id': groupId});
    _db.queue('folder_create', id, {'name': name, 'parent_id': ?parentId, 'group_id': ?groupId});
    _db.changed();
    return id;
  }

  // ---------- notes and highlights ----------
  Map<String, dynamic> addAnnotation(Map<String, dynamic> a) {
    final id = Db.localId();
    final ann = {...a, 'id': id, 'created': _now(), 'last_modified': _now(), 'privacy_level': 'private'};
    _db.upsertAnnotation(ann);
    _db.queue('ann_create', id, {'annotation': a});
    _db.changed();
    return ann;
  }

  void updateAnnotation(String id, Map<String, dynamic> fields) {
    final a = _db.annotation(id);
    if (a == null) return;
    _db.upsertAnnotation({...a, ...fields, 'last_modified': _now()});
    if (id.startsWith('local-')) {
      // Not sent yet: fold the change into the waiting "create".
      for (final o in _db.outbox().where((o) => o['kind'] == 'ann_create' && o['target'] == id)) {
        final payload = Map<String, dynamic>.from(o['payload'] as Map);
        payload['annotation'] = {...payload['annotation'] as Map<String, dynamic>, ...fields};
        _db.outboxDone(o['seq'] as int);
        _db.queue('ann_create', id, payload);
      }
    } else {
      // Remember the version this edit was based on, to spot a change made in Mendeley meanwhile.
      final pending = _db.outbox().where((o) => o['kind'] == 'ann_patch' && o['target'] == id).toList();
      final base = pending.isNotEmpty ? (pending.first['payload'] as Map)['base'] : a['last_modified'];
      final baseText = pending.isNotEmpty ? (pending.first['payload'] as Map)['base_text'] : (a['text'] ?? '');
      final merged = <String, dynamic>{};
      for (final o in pending) {
        merged.addAll((o['payload'] as Map)['fields'] as Map<String, dynamic>);
        _db.outboxDone(o['seq'] as int);
      }
      merged.addAll(fields);
      _db.queue('ann_patch', id, {'fields': merged, 'base': base, 'base_text': ?baseText});
    }
    _db.changed();
  }

  void deleteAnnotation(String id) {
    _db.deleteAnnotationLocal(id);
    if (id.startsWith('local-')) {
      for (final o in _db.outbox().where((o) => o['target'] == id)) {
        _db.outboxDone(o['seq'] as int);
      }
    } else {
      _db.queue('ann_delete', id, {});
    }
    _db.changed();
  }

  /// The paper's general note (Mendeley keeps one per paper, with no place on the page).
  Map<String, dynamic>? generalNote(String docId) =>
      _db.annotations(docId).where((a) => a['type'] == 'note').firstOrNull;

  void setGeneralNote(String docId, String text) {
    final existing = generalNote(docId);
    if (existing == null) {
      if (text.trim().isEmpty) return;
      final d = _db.document(docId);
      addAnnotation({'document_id': docId, 'type': 'note', 'text': text, 'group_id': ?d?['group_id']});
    } else if (existing['text'] != text) {
      updateAnnotation(existing['id'] as String, {'text': text});
    }
  }
}
