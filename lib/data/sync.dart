import 'dart:convert';
import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart';

import '../api/auth.dart';
import '../api/mendeley.dart';
import '../services/demo.dart';
import 'db.dart';

enum SyncState { idle, syncing, offline, error, signedOut }

/// Two-way sync with Mendeley: first sends the changes made on the tablet (in the order they were
/// made), then brings the tablet's copy up to date, then downloads PDFs for offline reading.
class Sync extends ChangeNotifier {
  Sync._();
  static final instance = Sync._();

  Db get _db => Db.instance;
  Mendeley get _api => Mendeley.instance;

  SyncState state = SyncState.idle;
  String? message;
  int downloadDone = 0, downloadTotal = 0;
  Future<void>? _running;
  StreamSubscription<List<ConnectivityResult>>? _net;

  DateTime? get lastSync => DateTime.tryParse(_db.meta('last_sync') ?? '');

  Timer? _soon;
  int _lastPending = 0;

  void start() {
    _net ??= Connectivity().onConnectivityChanged.listen((r) {
      if (r.any((x) => x != ConnectivityResult.none)) run();
    });
    _db.removeListener(_onChange);
    _db.addListener(_onChange);
    run();
  }

  /// A change was made on the tablet: send it a few seconds later (several quick changes go together).
  void _onChange() {
    final pending = _db.pendingCount;
    if (pending > _lastPending && state != SyncState.offline) {
      _soon?.cancel();
      _soon = Timer(const Duration(seconds: 5), run);
    }
    _lastPending = pending;
  }

  Future<void> run() => _running ??= _run().whenComplete(() {
        _running = null;
        _scheduleRetry();
      });

  Timer? _retry;

  /// Changes still waiting after a failed try (connection dropping in and out, or a connection that
  /// came back before it really worked): try again shortly instead of waiting for the next change.
  void _scheduleRetry() {
    _retry?.cancel();
    if ((state == SyncState.offline || state == SyncState.error) && _db.pendingCount > 0) {
      _retry = Timer(const Duration(seconds: 20), run);
    }
  }

  void _set(SyncState s, [String? msg]) {
    state = s;
    message = msg;
    notifyListeners();
  }

  Future<void> _run() async {
    if (Demo.active) return _set(SyncState.idle); // sample library: nothing to sync
    if (!Auth.instance.isSignedIn) return _set(SyncState.signedOut);
    _set(SyncState.syncing);
    try {
      await _push();
      await _pull();
      _db.setMeta('last_sync', DateTime.now().toUtc().toIso8601String());
      _db.changed();
      await _downloadOffline();
      await _indexText();
      _set(SyncState.idle);
    } on AuthExpired {
      _set(SyncState.signedOut);
    } on SocketException {
      _set(SyncState.offline);
    } on TimeoutException {
      _set(SyncState.offline);
    } on http.ClientException {
      _set(SyncState.offline);
    } catch (e, st) {
      debugPrint('sync failed: $e\n$st');
      _set(_isNetwork(e) ? SyncState.offline : SyncState.error, e.toString());
    }
    _db.changed();
  }

  bool _isNetwork(Object e) => e.toString().contains('ClientException') || e.toString().contains('SocketException');

  // ------------------------------------------------------------------ push
  Future<void> _push() async {
    for (final o in _db.outbox()) {
      // Re-read: an earlier step may have rewritten local ids in later entries.
      final fresh = _db.outbox().where((x) => x['seq'] == o['seq']).firstOrNull;
      if (fresh == null) continue;
      if ((fresh['attempts'] as int) >= 5) continue; // stuck: shown on the Sync screen, never silently dropped
      final seq = fresh['seq'] as int;
      final creates = _creates.contains(fresh['kind']);
      try {
        // A create whose answer never arrived (connection dropped mid-request) may already exist in
        // Mendeley: use that one instead of creating a duplicate.
        if (creates && _db.meta('sent:$seq') != null && await _adoptEarlier(fresh)) {
          _done(seq);
          continue;
        }
        // Keep the time of the first try: the item may date from then.
        if (creates && _db.meta('sent:$seq') == null) _db.setMeta('sent:$seq', DateTime.now().toUtc().toIso8601String());
        await _send(fresh);
        _done(seq);
      } on ApiError catch (e) {
        // Refused because the earlier, interrupted try did get through (Mendeley won't take the same
        // PDF twice): use that one.
        if (creates && e.status == 400 && _db.meta('sent:$seq') != null && await _adoptEarlier(fresh)) {
          _done(seq);
          continue;
        }
        if (creates && e.status < 500) _db.setMeta('sent:$seq', null); // refused: nothing was created
        if (e.status == 404 && _gone(fresh['kind'] as String)) {
          _db.outboxDone(fresh['seq'] as int);
        } else if (e.status == 401) {
          throw AuthExpired();
        } else if (e.status >= 500 || e.status == 429) {
          rethrow;
        } else {
          _db.outboxFailed(fresh['seq'] as int, 'Mendeley refused this change (${e.status}). ${e.body}');
        }
      }
    }
  }

  static const _creates = {'doc_create', 'folder_create', 'ann_create', 'file_upload'};

  void _done(int seq) {
    _db.outboxDone(seq);
    _db.setMeta('sent:$seq', null);
  }

  /// Looks in Mendeley for the item an interrupted create may have made, and adopts it.
  Future<bool> _adoptEarlier(Map<String, dynamic> o) async {
    final target = o['target'] as String;
    final payload = Map<String, dynamic>.from(o['payload'] as Map);
    final sentAt = DateTime.parse(_db.meta('sent:${o['seq']}')!).subtract(const Duration(minutes: 10));
    switch (o['kind']) {
      case 'doc_create':
        final local = _db.document(target);
        final doi = (payload['lookup_doi'] as String?)?.toLowerCase();
        final found = await _api.getAll('/documents', docType, {
          'view': 'all',
          'modified_since': sentAt.toIso8601String(),
          'group_id': ?payload['group_id'] as String?,
        });
        final match = found.where((d) => _db.document(d['id'] as String) == null).where((d) {
          final theirDoi = ((d['identifiers'] as Map?)?['doi'] as String?)?.toLowerCase();
          return doi != null ? theirDoi == doi : d['title'] == local?['title'];
        }).firstOrNull;
        if (match == null) return false;
        _db.replaceDocumentId(target, match);
      case 'folder_create':
        final found = await _api.getAll('/folders', folderType, {'group_id': ?payload['group_id'] as String?});
        final known = _db.allFolders().map((f) => f['id']).toSet();
        final match = found
            .where((f) => !known.contains(f['id']) && f['name'] == payload['name'] && f['parent_id'] == payload['parent_id'])
            .firstOrNull;
        if (match == null) return false;
        _db.replaceFolderId(target, match['id'] as String);
      case 'ann_create':
        final a = Map<String, dynamic>.from(payload['annotation'] as Map);
        final docId = a['document_id'] as String;
        if (docId.startsWith('local-')) return false;
        final known = _db.annotationIds().toSet();
        final found = await _api.getAll('/annotations', annType, {'document_id': docId});
        final match = found.where((x) => !known.contains(x['id']) && _sameAnnotation(x, a)).firstOrNull;
        if (match == null) return false;
        _db.replaceAnnotationId(target, match);
      case 'file_upload':
        final docId = payload['document_id'] as String;
        if (docId.startsWith('local-')) return false;
        final found = await _api.getAll('/files', fileType, {'document_id': docId});
        // Mendeley's own fingerprint can't be worked out on the tablet: match the size, uploaded
        // since the interrupted try.
        final size = _db.allFiles().where((f) => f['id'] == target).firstOrNull?['size'];
        final match = found.where((f) {
          final created = DateTime.tryParse('${f['created']}');
          return f['size'] == size && created != null && created.isAfter(sentAt);
        }).firstOrNull;
        if (match == null) return false;
        _db.adoptFile(target, match);
      default:
        return false;
    }
    return true;
  }

  static bool _sameAnnotation(Map<String, dynamic> x, Map<String, dynamic> a) {
    if (x['type'] != a['type'] || (x['text'] ?? '') != (a['text'] ?? '')) return false;
    final xp = (x['positions'] as List?) ?? const [], ap = (a['positions'] as List?) ?? const [];
    if (xp.length != ap.length) return false;
    for (var i = 0; i < xp.length; i++) {
      final p = xp[i] as Map, q = ap[i] as Map;
      if (p['page'] != q['page']) return false;
      for (final corner in ['top_left', 'bottom_right']) {
        final u = p[corner] as Map?, v = q[corner] as Map?;
        if (u == null || v == null) continue;
        if (((u['x'] as num) - (v['x'] as num)).abs() > 0.5 || ((u['y'] as num) - (v['y'] as num)).abs() > 0.5) return false;
      }
    }
    return true;
  }

  /// Changes that no longer matter once the item is gone on Mendeley's side.
  bool _gone(String kind) => const {'doc_patch', 'doc_trash', 'doc_delete', 'doc_restore', 'ann_delete', 'folder_remove'}
      .contains(kind);

  Future<void> _send(Map<String, dynamic> o) async {
    final target = o['target'] as String;
    final payload = Map<String, dynamic>.from(o['payload'] as Map);
    if (target.startsWith('local-') && o['kind'] != 'doc_create' && o['kind'] != 'ann_create' &&
        o['kind'] != 'folder_create' && o['kind'] != 'file_upload') {
      // Its item was never created on Mendeley (e.g. creation still refused); try later.
      throw ApiError(409, 'waiting for the item to be created first');
    }
    switch (o['kind']) {
      case 'doc_create':
        final fields = Map<String, dynamic>.from(payload['fields'] as Map);
        final doi = payload['lookup_doi'] as String?;
        if (doi != null) {
          final found = await _api.lookupDoi(doi);
          if (found != null) {
            for (final k in ['title', 'type', 'authors', 'year', 'source', 'identifiers', 'abstract', 'volume', 'issue', 'pages']) {
              if (found[k] != null) fields[k] = found[k];
            }
          }
        }
        final local = _db.document(target);
        for (final k in ['read', 'starred', 'tags', 'title']) {
          if (local?[k] != null && !(k == 'title' && doi != null)) fields[k] = local![k];
        }
        final created = await _api.post('/documents', docType, {...fields, 'group_id': ?payload['group_id']});
        _db.replaceDocumentId(target, created);
      case 'doc_patch':
        _db.upsertDocument(await _api.patch('/documents/$target', docType, Map<String, dynamic>.from(payload['fields'] as Map)));
      case 'doc_trash':
        await _api.postEmpty('/documents/$target/trash');
      case 'doc_restore':
        await _api.postEmpty('/trash/$target/restore');
      case 'doc_delete':
        await _api.delete('/trash/$target');
        await _api.delete('/documents/$target');
      case 'folder_add':
        await _api.addToFolder(payload['folder_id'] as String, target);
      case 'folder_remove':
        await _api.delete('/folders/${payload['folder_id']}/documents/$target');
      case 'folder_create':
        final f = await _api.post('/folders', folderType, {
          'name': payload['name'],
          'parent_id': ?payload['parent_id'],
          'group_id': ?payload['group_id'],
        });
        _db.replaceFolderId(target, f['id'] as String);
      case 'file_upload':
        final docId = payload['document_id'] as String;
        final local = _db.allFiles().firstWhere((f) => f['id'] == target);
        final server = await _api.uploadFile(docId, File(local['local_path'] as String), payload['file_name'] as String);
        _db.replaceFileId(target, server);
      case 'ann_create':
        final a = Map<String, dynamic>.from(payload['annotation'] as Map);
        _fillFileHash(a);
        try {
          _db.replaceAnnotationId(target, await _api.post('/annotations', annType, a));
        } on ApiError catch (e) {
          // Mendeley allows one general note per paper. If one appeared meanwhile, keep both texts in it.
          if (e.status != 409 || a['type'] != 'note') rethrow;
          await _mergeGeneralNote(target, a);
        }
      case 'ann_patch':
        await _patchAnnotation(target, payload);
      case 'ann_delete':
        await _api.delete('/annotations/$target');
    }
  }

  /// Highlights and notes on a page must name the PDF they belong to. Use Mendeley's own hash of
  /// the paper's PDF.
  void _fillFileHash(Map<String, dynamic> a) {
    if (a['positions'] == null) return;
    final files = _db.files(a['document_id'] as String);
    final hash = files.map((f) => f['filehash']).whereType<String>().firstOrNull;
    if (hash != null) a['filehash'] = hash;
    if (a['filehash'] == null) throw ApiError(409, 'waiting for the PDF to be uploaded first');
  }

  /// Sends an edited note. If it was also changed in Mendeley since the tablet last saw it, both
  /// versions are kept: Mendeley's stays, and the tablet's is added as a separate note.
  Future<void> _patchAnnotation(String id, Map<String, dynamic> payload) async {
    final fields = Map<String, dynamic>.from(payload['fields'] as Map);
    Map<String, dynamic>? server;
    try {
      server = (await _api.getJson('/annotations/$id', annType)) as Map<String, dynamic>;
    } on ApiError catch (e) {
      if (e.status != 404) rethrow;
    }
    final local = _db.annotation(id);
    if (server == null) {
      // Deleted in Mendeley meanwhile: keep the tablet's work as a new note.
      if (local == null) return;
      final copy = _copyFor(local, fields);
      _fillFileHash(copy);
      _db.replaceAnnotationId(id, await _api.post('/annotations', annType, copy));
      return;
    }
    // Changed in Mendeley since the tablet's edit began? Judge by the text the edit started from
    // (Mendeley's time stamps can differ in format between answers); older queued edits use the time.
    final bool changedElsewhere;
    // Texts this tablet already tried to send: a try whose answer was lost may have got through.
    final tried = ((jsonDecode(_db.meta('tried:$id') ?? '[]') as List)).cast<String>();
    if (payload.containsKey('base_text')) {
      final theirs = (server['text'] as String?) ?? '';
      changedElsewhere = theirs != (payload['base_text'] ?? '') && !tried.contains(theirs);
    } else {
      final a = DateTime.tryParse('${payload['base']}'), b = DateTime.tryParse('${server['last_modified']}');
      changedElsewhere = a != null && b != null && b.difference(a).inSeconds.abs() >= 1;
    }
    if (!changedElsewhere) {
      // Kept after success too: a slow earlier try can still arrive after a later one.
      if (fields['text'] is String) {
        final keep = {...tried, fields['text'] as String}.toList();
        _db.setMeta('tried:$id', jsonEncode(keep.sublist(keep.length > 20 ? keep.length - 20 : 0)));
      }
      _db.upsertAnnotation(await _api.patch('/annotations/$id', annType, fields));
      return;
    }
    if (!fields.containsKey('text') || (fields['text'] ?? '') == (server['text'] ?? '')) {
      // Only colour changed, or both sides wrote the same thing: nothing to lose.
      _db.upsertAnnotation(await _api.patch('/annotations/$id', annType, fields));
      return;
    }
    if (server['type'] == 'note') {
      // A paper has only one general note: keep both texts in it.
      final theirs = (server['text'] as String?) ?? '';
      final ours = (fields['text'] as String?) ?? '';
      _db.upsertAnnotation(theirs.contains(ours)
          ? server
          : await _api.patch('/annotations/$id', annType, {...fields, 'text': theirs.isEmpty ? ours : '$theirs\n\n$ours'}));
      return;
    }
    final copy = _copyFor(local ?? server, fields);
    _fillFileHash(copy);
    final created = await _api.post('/annotations', annType, copy);
    _db.upsertAnnotation(server);
    _db.upsertAnnotation(created);
  }

  /// Adds the tablet's text to the paper's existing general note in Mendeley, so neither is lost.
  Future<void> _mergeGeneralNote(String localId, Map<String, dynamic> a) async {
    final existing = (await _api.getAll('/annotations', annType, {'document_id': a['document_id'] as String}))
        .where((x) => x['type'] == 'note')
        .firstOrNull;
    if (existing == null) throw ApiError(409, 'general note conflict');
    final theirs = (existing['text'] as String?) ?? '';
    final ours = (a['text'] as String?) ?? '';
    final merged = theirs.trim() == ours.trim() || theirs.contains(ours)
        ? existing
        : await _api.patch('/annotations/${existing['id']}', annType, {'text': theirs.isEmpty ? ours : '$theirs\n\n$ours'});
    _db.replaceAnnotationId(localId, merged);
  }

  Map<String, dynamic> _copyFor(Map<String, dynamic> a, Map<String, dynamic> fields) {
    final copy = <String, dynamic>{
      for (final k in ['document_id', 'type', 'text', 'color', 'positions', 'filehash', 'group_id'])
        if (a[k] != null) k: a[k],
      ...fields,
    };
    return copy;
  }

  // ------------------------------------------------------------------ pull
  Future<void> _pull() async {
    final groups = await _api.getAll('/groups/v2', groupType);
    _db.replaceGroups(groups);

    _db.replaceFolders(null, await _api.getAll('/folders', folderType));
    for (final g in groups) {
      _db.replaceFolders(g['id'] as String, await _api.getAll('/folders', folderType, {'group_id': g['id'] as String}));
    }

    final docs = <Map<String, dynamic>>[];
    final trash = <Map<String, dynamic>>[];
    final files = <Map<String, dynamic>>[];
    final anns = <Map<String, dynamic>>[];
    docs.addAll(await _api.getAll('/documents', docType, {'view': 'all'}));
    trash.addAll(await _api.getAll('/trash', docType, {'view': 'all'}));
    files.addAll(await _api.getAll('/files', fileType));
    anns.addAll(await _api.getAll('/annotations', annType));
    for (final g in groups) {
      final q = {'group_id': g['id'] as String};
      docs.addAll((await _api.getAll('/documents', docType, {...q, 'view': 'all'})).map((d) => {...d, 'group_id': g['id']}));
      trash.addAll((await _api.getAll('/trash', docType, {...q, 'view': 'all'})).map((d) => {...d, 'group_id': g['id']}));
      files.addAll(await _api.getAll('/files', fileType, q));
      anns.addAll((await _api.getAll('/annotations', annType, q)).map((a) => {...a, 'group_id': g['id']}));
    }

    final pendingTargets = {for (final o in _db.outbox()) o['target'] as String};
    final serverDocIds = <String>{};
    for (final d in docs) {
      serverDocIds.add(d['id'] as String);
      if (!pendingTargets.contains(d['id'])) _db.upsertDocument(d);
    }
    for (final d in trash) {
      serverDocIds.add(d['id'] as String);
      if (!pendingTargets.contains(d['id'])) _db.upsertDocument(d, trashed: true);
    }
    // Mendeley's lists lag a few seconds behind changes, so something missing from a list is only
    // removed from the tablet once Mendeley confirms, item by item, that it is really gone.
    for (final local in _db.documents(view: 'all') + _db.documents(view: 'trash') + _groupDocs(groups)) {
      final id = local['id'] as String;
      if (!id.startsWith('local-') && !serverDocIds.contains(id) && !pendingTargets.contains(id) &&
          await _isGone('/documents/$id', docType) && await _isGone('/trash/$id', docType)) {
        _db.deleteDocumentLocal(id);
      }
    }

    for (final f in files) {
      _db.upsertFile(f);
    }
    final serverFileIds = {for (final f in files) f['id'] as String};
    final goneFiles = <String>{};
    for (final f in _db.allFiles()) {
      final id = f['id'] as String;
      if (id.startsWith('local-') || serverFileIds.contains(id)) continue;
      final docFiles = await _api.getAll('/files', fileType, {'document_id': f['document_id'] as String});
      if (!docFiles.any((x) => x['id'] == id)) goneFiles.add(id);
    }
    _db.removeFiles(goneFiles);

    final serverAnnIds = <String>{};
    for (final a in anns) {
      serverAnnIds.add(a['id'] as String);
      if (!pendingTargets.contains(a['id'])) _db.upsertAnnotation(a);
    }
    for (final id in _db.annotationIds()) {
      if (!id.startsWith('local-') && !serverAnnIds.contains(id) && !pendingTargets.contains(id) &&
          await _isGone('/annotations/$id', annType)) {
        _db.deleteAnnotationLocal(id);
      }
    }
  }

  Future<bool> _isGone(String path, String type) async {
    try {
      await _api.getJson(path, type);
      return false;
    } on ApiError catch (e) {
      if (e.status == 404 || e.status == 410) return true;
      rethrow;
    }
  }

  List<Map<String, dynamic>> _groupDocs(List<Map<String, dynamic>> groups) =>
      [for (final g in groups) ..._db.documents(view: 'group:${g['id']}')];

  // ------------------------------------------------------------------ offline PDFs
  Future<void> _downloadOffline() async {
    final wanted = _db.offlineDocumentIds();
    final todo = _db.allFiles().where((f) => wanted.contains(f['document_id']) && !_isLocal(f)).toList();
    downloadTotal = todo.length;
    downloadDone = 0;
    notifyListeners();
    for (final f in todo) {
      await downloadFile(f);
      downloadDone++;
      notifyListeners();
    }
    downloadTotal = 0;
  }

  bool _isLocal(Map<String, dynamic> f) {
    final path = f['local_path'] as String?;
    return path != null && File(path).existsSync();
  }

  /// Downloads one PDF (also used when a paper is opened online but isn't kept offline).
  Future<String> downloadFile(Map<String, dynamic> f) async {
    if (_isLocal(f)) return f['local_path'] as String;
    final target = File(p.join(_db.pdfDir.path, '${f['id']}.pdf'));
    await _api.downloadFile(f['id'] as String, target);
    _db.setFilePath(f['id'] as String, target.path);
    _db.changed();
    return target.path;
  }

  /// Removes downloaded PDFs of papers that aren't in a ticked folder or group (frees space).
  int removeUnneededDownloads() {
    final wanted = _db.offlineDocumentIds();
    var n = 0;
    for (final f in _db.allFiles()) {
      final path = f['local_path'] as String?;
      if (path == null || wanted.contains(f['document_id']) || (f['id'] as String).startsWith('local-')) continue;
      final file = File(path);
      if (file.existsSync()) file.deleteSync();
      _db.setFilePath(f['id'] as String, null);
      n++;
    }
    _db.changed();
    return n;
  }

  // ------------------------------------------------------------------ full-text index
  Future<void> _indexText() async {
    for (final f in _db.allFiles()) {
      if (!_isLocal(f) || _db.isIndexed(f['id'] as String)) continue;
      await indexFile(f);
    }
  }

  Future<void> indexFile(Map<String, dynamic> f) async {
    try {
      final doc = await PdfDocument.openFile(f['local_path'] as String);
      final pages = <String>[];
      for (final page in doc.pages) {
        pages.add((await page.loadText())?.fullText ?? '');
      }
      await doc.dispose();
      _db.saveText(f['document_id'] as String, f['id'] as String, pages);
    } catch (e) {
      debugPrint('could not read text of ${f['file_name']}: $e');
      _db.saveText(f['document_id'] as String, f['id'] as String, const []);
    }
  }
}
