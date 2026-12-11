import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:uuid/uuid.dart';

/// Everything M2 knows, kept on the tablet so it works with no connection. Mendeley holds the
/// master copy; this is the offline copy plus a queue ("outbox") of changes still to send.
///
/// Papers and notes are kept in Mendeley's own JSON shape, with a few columns pulled out for
/// sorting and searching.
class Db extends ChangeNotifier {
  Db._();
  static final instance = Db._();

  late Database _db;
  late Directory pdfDir;
  bool hasFts = true;

  Future<void> open() async {
    final dir = await getApplicationSupportDirectory();
    pdfDir = Directory(p.join(dir.path, 'pdfs'))..createSync(recursive: true);
    _db = sqlite3.open(p.join(dir.path, 'm2.db'));
    _db.execute('PRAGMA journal_mode=WAL;');
    _db.execute('''
      CREATE TABLE IF NOT EXISTS documents(
        id TEXT PRIMARY KEY, group_id TEXT, json TEXT NOT NULL,
        title TEXT, year INTEGER, authors TEXT, source TEXT,
        read INTEGER DEFAULT 0, starred INTEGER DEFAULT 0, trashed INTEGER DEFAULT 0,
        created TEXT, last_modified TEXT);
      CREATE TABLE IF NOT EXISTS folders(
        id TEXT PRIMARY KEY, name TEXT, parent_id TEXT, group_id TEXT, offline INTEGER DEFAULT 0);
      CREATE TABLE IF NOT EXISTS doc_folders(document_id TEXT, folder_id TEXT, PRIMARY KEY(document_id, folder_id));
      CREATE TABLE IF NOT EXISTS groups(id TEXT PRIMARY KEY, name TEXT, offline INTEGER DEFAULT 0);
      CREATE TABLE IF NOT EXISTS files(
        id TEXT PRIMARY KEY, document_id TEXT, file_name TEXT, filehash TEXT, size INTEGER,
        local_path TEXT, indexed INTEGER DEFAULT 0);
      CREATE TABLE IF NOT EXISTS annotations(
        id TEXT PRIMARY KEY, document_id TEXT, type TEXT, json TEXT NOT NULL, last_modified TEXT);
      CREATE TABLE IF NOT EXISTS outbox(
        seq INTEGER PRIMARY KEY AUTOINCREMENT, kind TEXT NOT NULL, target TEXT NOT NULL,
        payload TEXT NOT NULL, created TEXT NOT NULL, attempts INTEGER DEFAULT 0, last_error TEXT);
      CREATE TABLE IF NOT EXISTS meta(key TEXT PRIMARY KEY, value TEXT);
      CREATE TABLE IF NOT EXISTS rankings(scheme TEXT, issn TEXT, title TEXT, rating TEXT);
      CREATE INDEX IF NOT EXISTS ix_rank_issn ON rankings(issn);
      CREATE INDEX IF NOT EXISTS ix_rank_title ON rankings(title);
      CREATE INDEX IF NOT EXISTS ix_ann_doc ON annotations(document_id);
      CREATE INDEX IF NOT EXISTS ix_files_doc ON files(document_id);
    ''');
    try {
      _db.execute('CREATE VIRTUAL TABLE IF NOT EXISTS pdf_text USING fts5(document_id UNINDEXED, page UNINDEXED, body)');
    } catch (_) {
      hasFts = false;
      _db.execute('CREATE TABLE IF NOT EXISTS pdf_text(document_id TEXT, page INTEGER, body TEXT)');
    }
  }

  void changed() => notifyListeners();

  // ---------- meta ----------
  String? meta(String key) => _db.select('SELECT value FROM meta WHERE key=?', [key]).firstOrNull?['value'] as String?;
  void setMeta(String key, String? value) => value == null
      ? _db.execute('DELETE FROM meta WHERE key=?', [key])
      : _db.execute('INSERT OR REPLACE INTO meta(key,value) VALUES(?,?)', [key, value]);

  // ---------- documents ----------
  static String authorsText(Map<String, dynamic> d) => ((d['authors'] as List?) ?? [])
      .map((a) => [(a as Map)['last_name'], a['first_name']].whereType<String>().join(', '))
      .join('; ');

  void upsertDocument(Map<String, dynamic> d, {bool trashed = false}) {
    _db.execute('''INSERT OR REPLACE INTO documents(id,group_id,json,title,year,authors,source,read,starred,trashed,created,last_modified)
                   VALUES(?,?,?,?,?,?,?,?,?,?,?,?)''', [
      d['id'], d['group_id'], jsonEncode(d), d['title'], d['year'], authorsText(d), d['source'],
      d['read'] == true ? 1 : 0, d['starred'] == true ? 1 : 0, trashed ? 1 : 0, d['created'], d['last_modified'],
    ]);
    _db.execute('DELETE FROM doc_folders WHERE document_id=?', [d['id']]);
    for (final f in (d['folder_uuids'] as List?) ?? const []) {
      _db.execute('INSERT OR IGNORE INTO doc_folders VALUES(?,?)', [d['id'], f]);
    }
  }

  Map<String, dynamic>? document(String id) {
    final r = _db.select('SELECT json, trashed FROM documents WHERE id=?', [id]).firstOrNull;
    if (r == null) return null;
    return {...jsonDecode(r['json'] as String) as Map<String, dynamic>, '_trashed': r['trashed'] == 1};
  }

  void deleteDocumentLocal(String id) {
    for (final f in files(id)) {
      final path = f['local_path'] as String?;
      if (path != null) File(path).deleteSync();
    }
    _db.execute('DELETE FROM documents WHERE id=?', [id]);
    _db.execute('DELETE FROM doc_folders WHERE document_id=?', [id]);
    _db.execute('DELETE FROM annotations WHERE document_id=?', [id]);
    _db.execute('DELETE FROM files WHERE document_id=?', [id]);
    _db.execute('DELETE FROM pdf_text WHERE document_id=?', [id]);
  }

  /// Papers for one view of the library. [view] is one of all, recent, favourites, unread, trash,
  /// `folder:ID`, `group:ID`, `tag:NAME`.
  List<Map<String, dynamic>> documents({required String view, String search = '', String sort = 'added'}) {
    final where = <String>[];
    final args = <Object?>[];
    if (view == 'trash') {
      where.add('d.trashed=1');
    } else {
      where.add('d.trashed=0');
      if (view.startsWith('group:')) {
        where.add('d.group_id=?');
        args.add(view.substring(6));
      } else {
        where.add('d.group_id IS NULL');
      }
    }
    if (view == 'favourites') where.add('d.starred=1');
    if (view == 'unread') where.add('d.read=0');
    if (view == 'recent') {
      where.add('d.created >= ?');
      args.add(DateTime.now().toUtc().subtract(const Duration(days: 30)).toIso8601String());
    }
    if (view.startsWith('folder:')) {
      where.add('d.id IN (SELECT document_id FROM doc_folders WHERE folder_id=?)');
      args.add(view.substring(7));
    }
    if (view.startsWith('tag:')) {
      where.add("EXISTS (SELECT 1 FROM json_each(d.json,'\$.tags') WHERE value=?)");
      args.add(view.substring(4));
    }
    if (search.trim().isNotEmpty) {
      final like = '%${search.trim()}%';
      where.add('''(d.title LIKE ? OR d.authors LIKE ? OR d.source LIKE ? OR CAST(d.year AS TEXT) LIKE ?
                    OR d.json LIKE ? OR d.id IN (SELECT document_id FROM annotations WHERE json LIKE ?)
                    OR d.id IN (${_textMatchSql()}))''');
      args.addAll([like, like, like, like, like, like, hasFts ? _ftsQuery(search) : like]);
    }
    final order = switch (sort) {
      'title' => 'd.title COLLATE NOCASE',
      'author' => 'd.authors COLLATE NOCASE',
      'year' => 'd.year DESC',
      _ => 'd.created DESC',
    };
    return _db
        .select('''SELECT d.json, d.trashed,
                     EXISTS(SELECT 1 FROM files f WHERE f.document_id=d.id) AS has_file,
                     EXISTS(SELECT 1 FROM files f WHERE f.document_id=d.id AND f.local_path IS NOT NULL) AS offline
                   FROM documents d WHERE ${where.join(' AND ')} ORDER BY $order''', args)
        .map((r) => {
              ...jsonDecode(r['json'] as String) as Map<String, dynamic>,
              '_has_file': r['has_file'] == 1,
              '_offline': r['offline'] == 1,
            })
        .toList();
  }

  String _textMatchSql() =>
      hasFts ? 'SELECT document_id FROM pdf_text WHERE pdf_text MATCH ?' : 'SELECT document_id FROM pdf_text WHERE body LIKE ?';

  static String _ftsQuery(String s) =>
      s.trim().split(RegExp(r'\s+')).map((w) => '"${w.replaceAll('"', '')}"').join(' ');

  int count(String view) => documents(view: view).length;

  /// Papers in a folder and all its subfolders, each counted once (Trash left out).
  int folderTreeCount(String folderId) => _db.select('''
      WITH RECURSIVE tree(id) AS (
        SELECT ? UNION SELECT f.id FROM folders f JOIN tree t ON f.parent_id = t.id)
      SELECT COUNT(DISTINCT df.document_id) AS n FROM doc_folders df
        JOIN documents d ON d.id = df.document_id AND d.trashed = 0
      WHERE df.folder_id IN (SELECT id FROM tree)''', [folderId]).first['n'] as int;

  List<String> tags() => _db
      .select('''SELECT DISTINCT value FROM documents, json_each(documents.json,'\$.tags')
                 WHERE trashed=0 AND group_id IS NULL ORDER BY value COLLATE NOCASE''')
      .map((r) => r['value'] as String)
      .toList();

  // ---------- folders and groups ----------
  void replaceFolders(String? groupId, List<Map<String, dynamic>> folders) {
    final keepOffline = {
      for (final r in _db.select('SELECT id FROM folders WHERE offline=1')) r['id'] as String,
    };
    _db.execute(groupId == null ? 'DELETE FROM folders WHERE group_id IS NULL' : 'DELETE FROM folders WHERE group_id=?',
        [?groupId]);
    for (final f in folders) {
      _db.execute('INSERT OR REPLACE INTO folders(id,name,parent_id,group_id,offline) VALUES(?,?,?,?,?)',
          [f['id'], f['name'], f['parent_id'], groupId, keepOffline.contains(f['id']) ? 1 : 0]);
    }
  }

  void upsertFolder(Map<String, dynamic> f) => _db.execute(
      'INSERT OR REPLACE INTO folders(id,name,parent_id,group_id,offline) VALUES(?,?,?,?,COALESCE((SELECT offline FROM folders WHERE id=?),0))',
      [f['id'], f['name'], f['parent_id'], f['group_id'], f['id']]);

  List<Map<String, dynamic>> folders({String? groupId}) => _db
      .select(
          groupId == null
              ? 'SELECT * FROM folders WHERE group_id IS NULL ORDER BY name COLLATE NOCASE'
              : 'SELECT * FROM folders WHERE group_id=? ORDER BY name COLLATE NOCASE',
          [?groupId])
      .map((r) => Map<String, dynamic>.from(r))
      .toList();

  List<Map<String, dynamic>> allFolders() =>
      _db.select('SELECT * FROM folders ORDER BY name COLLATE NOCASE').map((r) => Map<String, dynamic>.from(r)).toList();

  void setFolderOffline(String id, bool on) => _db.execute('UPDATE folders SET offline=? WHERE id=?', [on ? 1 : 0, id]);

  void replaceFolderId(String oldId, String newId) {
    if (meta('archive_folder') == oldId) setMeta('archive_folder', newId);
    _db.execute('UPDATE folders SET id=? WHERE id=?', [newId, oldId]);
    _db.execute('UPDATE folders SET parent_id=? WHERE parent_id=?', [newId, oldId]);
    _db.execute('UPDATE doc_folders SET folder_id=? WHERE folder_id=?', [newId, oldId]);
    for (final r in _db.select('SELECT id, json FROM documents')) {
      final json = r['json'] as String;
      if (json.contains(oldId)) _db.execute('UPDATE documents SET json=? WHERE id=?', [json.replaceAll(oldId, newId), r['id']]);
    }
    _rewriteOutboxTarget(oldId, newId);
  }

  void replaceGroups(List<Map<String, dynamic>> groups) {
    final keep = {for (final r in _db.select('SELECT id FROM groups WHERE offline=1')) r['id'] as String};
    _db.execute('DELETE FROM groups');
    for (final g in groups) {
      _db.execute('INSERT INTO groups VALUES(?,?,?)', [g['id'], g['name'], keep.contains(g['id']) ? 1 : 0]);
    }
  }

  List<Map<String, dynamic>> groups() =>
      _db.select('SELECT * FROM groups ORDER BY name COLLATE NOCASE').map((r) => Map<String, dynamic>.from(r)).toList();

  void setGroupOffline(String id, bool on) => _db.execute('UPDATE groups SET offline=? WHERE id=?', [on ? 1 : 0, id]);

  /// Every paper is kept on the tablet unless the person untick "Whole library" (Brian's default).
  bool get allOffline => meta('offline_all') != '0';
  set allOffline(bool v) => setMeta('offline_all', v ? null : '0');

  /// Papers whose PDFs should be kept on the tablet: in a ticked folder or group, or everything.
  Set<String> offlineDocumentIds() {
    // A ticked folder includes its subfolders.
    final rows = _db.select('''
      WITH RECURSIVE chosen(id) AS (
        SELECT id FROM folders WHERE offline=1
        UNION SELECT f.id FROM folders f JOIN chosen c ON f.parent_id=c.id)
      SELECT id FROM documents WHERE trashed=0 AND (
        ? = 1
        OR id IN (SELECT document_id FROM doc_folders WHERE folder_id IN (SELECT id FROM chosen))
        OR group_id IN (SELECT id FROM groups WHERE offline=1))''', [allOffline ? 1 : 0]);
    return {for (final r in rows) r['id'] as String};
  }

  // ---------- files ----------
  void upsertFile(Map<String, dynamic> f) => _db.execute('''
      INSERT INTO files(id,document_id,file_name,filehash,size) VALUES(?,?,?,?,?)
      ON CONFLICT(id) DO UPDATE SET document_id=excluded.document_id, file_name=excluded.file_name,
        filehash=excluded.filehash, size=excluded.size''',
      [f['id'], f['document_id'], f['file_name'], f['filehash'], f['size']]);

  List<Map<String, dynamic>> files(String docId) => _db
      .select('SELECT * FROM files WHERE document_id=? ORDER BY file_name', [docId])
      .map((r) => Map<String, dynamic>.from(r))
      .toList();

  List<Map<String, dynamic>> allFiles() => _db.select('SELECT * FROM files').map((r) => Map<String, dynamic>.from(r)).toList();

  void setFilePath(String id, String? path) => _db.execute('UPDATE files SET local_path=? WHERE id=?', [path, id]);

  void removeFiles(Set<String> ids) {
    for (final f in allFiles().where((f) => ids.contains(f['id']))) {
      final path = f['local_path'] as String?;
      if (path != null && File(path).existsSync()) File(path).deleteSync();
      _db.execute('DELETE FROM files WHERE id=?', [f['id']]);
      _db.execute('DELETE FROM pdf_text WHERE document_id=?', [f['document_id']]);
    }
  }

  /// The tablet's not-yet-sent PDF turned out to be in Mendeley already (perhaps already fetched by
  /// a sync): keep Mendeley's record, pointing at the tablet's copy of the file.
  void adoptFile(String localId, Map<String, dynamic> server) {
    final path = _db.select('SELECT local_path FROM files WHERE id=?', [localId]).firstOrNull?['local_path'];
    _db.execute('DELETE FROM files WHERE id=?', [localId]);
    upsertFile(server);
    _db.execute('UPDATE files SET local_path=? WHERE id=?', [path, server['id']]);
  }

  void replaceFileId(String oldId, Map<String, dynamic> server) {
    _db.execute('UPDATE files SET id=?, filehash=?, size=? WHERE id=?', [server['id'], server['filehash'], server['size'], oldId]);
  }

  // ---------- journal rankings (lists the person imported) ----------
  void replaceRankings(String scheme, List<({String title, List<String> issns, String rating})> rows) {
    _db.execute('BEGIN');
    _db.execute('DELETE FROM rankings WHERE scheme=?', [scheme]);
    final st = _db.prepare('INSERT INTO rankings(scheme,issn,title,rating) VALUES(?,?,?,?)');
    for (final r in rows) {
      if (r.issns.isEmpty) {
        st.execute([scheme, null, r.title, r.rating]);
      } else {
        for (final i in r.issns) {
          st.execute([scheme, i, r.title, r.rating]);
        }
      }
    }
    st.close();
    _db.execute('COMMIT');
  }

  /// Ratings for a journal by any of its ISSNs, else by its (normalised) title: scheme → rating.
  Map<String, String> rankingFor(List<String> issns, String? title) {
    final out = <String, String>{};
    if (issns.isNotEmpty) {
      for (final r in _db.select(
          'SELECT scheme, rating FROM rankings WHERE issn IN (${List.filled(issns.length, '?').join(',')})', issns)) {
        out[r['scheme'] as String] = r['rating'] as String;
      }
    }
    if (title != null && title.isNotEmpty) {
      for (final r in _db.select('SELECT scheme, rating FROM rankings WHERE title=?', [title])) {
        out.putIfAbsent(r['scheme'] as String, () => r['rating'] as String);
      }
    }
    return out;
  }

  // ---------- full text ----------
  bool isIndexed(String fileId) => _db.select('SELECT indexed FROM files WHERE id=?', [fileId]).firstOrNull?['indexed'] == 1;

  /// The PDF text of a paper, one entry per page (empty if not read yet).
  List<String> pageTexts(String docId) => _db
      .select('SELECT body FROM pdf_text WHERE document_id=? ORDER BY page', [docId])
      .map((r) => r['body'] as String? ?? '')
      .toList();

  void saveText(String docId, String fileId, List<String> pages) {
    _db.execute('DELETE FROM pdf_text WHERE document_id=?', [docId]);
    final stmt = _db.prepare('INSERT INTO pdf_text(document_id,page,body) VALUES(?,?,?)');
    for (var i = 0; i < pages.length; i++) {
      stmt.execute([docId, i + 1, pages[i]]);
    }
    stmt.close();
    _db.execute('UPDATE files SET indexed=1 WHERE id=?', [fileId]);
  }

  // ---------- annotations ----------
  void upsertAnnotation(Map<String, dynamic> a) => _db.execute(
      'INSERT OR REPLACE INTO annotations(id,document_id,type,json,last_modified) VALUES(?,?,?,?,?)',
      [a['id'], a['document_id'], a['type'], jsonEncode(a), a['last_modified']]);

  void deleteAnnotationLocal(String id) => _db.execute('DELETE FROM annotations WHERE id=?', [id]);

  List<String> annotationIds() => _db.select('SELECT id FROM annotations').map((r) => r['id'] as String).toList();

  Map<String, dynamic>? annotation(String id) {
    final r = _db.select('SELECT json FROM annotations WHERE id=?', [id]).firstOrNull;
    return r == null ? null : jsonDecode(r['json'] as String) as Map<String, dynamic>;
  }

  /// Highlights and page notes of all papers not in the Trash, by paper (one query).
  Map<String, List<Map<String, dynamic>>> pageAnnotationsByDocument() {
    final out = <String, List<Map<String, dynamic>>>{};
    for (final r in _db.select('''SELECT a.document_id, a.json FROM annotations a JOIN documents d ON d.id = a.document_id
        WHERE d.trashed = 0 AND a.type IN ('highlight','sticky_note')''')) {
      (out[r['document_id'] as String] ??= []).add(jsonDecode(r['json'] as String) as Map<String, dynamic>);
    }
    return out;
  }

  List<Map<String, dynamic>> annotations(String docId) => _db
      .select('SELECT json FROM annotations WHERE document_id=? ORDER BY last_modified', [docId])
      .map((r) => jsonDecode(r['json'] as String) as Map<String, dynamic>)
      .toList();

  void replaceAnnotationId(String oldId, Map<String, dynamic> server) {
    _db.execute('DELETE FROM annotations WHERE id=?', [oldId]);
    upsertAnnotation(server);
    _rewriteOutboxTarget(oldId, server['id'] as String);
  }

  void replaceDocumentId(String oldId, Map<String, dynamic> server) {
    final old = document(oldId);
    _db.execute('UPDATE annotations SET document_id=? WHERE document_id=?', [server['id'], oldId]);
    for (final r in _db.select('SELECT id, json FROM annotations WHERE document_id=?', [server['id']])) {
      final a = jsonDecode(r['json'] as String) as Map<String, dynamic>..['document_id'] = server['id'];
      _db.execute('UPDATE annotations SET json=? WHERE id=?', [jsonEncode(a), r['id']]);
    }
    _db.execute('UPDATE files SET document_id=? WHERE document_id=?', [server['id'], oldId]);
    _db.execute('UPDATE pdf_text SET document_id=? WHERE document_id=?', [server['id'], oldId]);
    _db.execute('DELETE FROM documents WHERE id=?', [oldId]);
    _db.execute('DELETE FROM doc_folders WHERE document_id=?', [oldId]);
    upsertDocument({...server, 'folder_uuids': old?['folder_uuids'] ?? server['folder_uuids']});
    _rewriteOutboxTarget(oldId, server['id'] as String);
  }

  // ---------- outbox ----------
  static const _uuid = Uuid();
  static String localId() => 'local-${_uuid.v4()}';

  void queue(String kind, String target, Map<String, dynamic> payload) {
    if (meta('demo') == '1') return; // the sample library is never sent anywhere
    _db.execute('INSERT INTO outbox(kind,target,payload,created) VALUES(?,?,?,?)',
        [kind, target, jsonEncode(payload), DateTime.now().toUtc().toIso8601String()]);
  }

  List<Map<String, dynamic>> outbox() => _db
      .select('SELECT * FROM outbox ORDER BY seq')
      .map((r) => {...r, 'payload': jsonDecode(r['payload'] as String)})
      .toList();

  int get pendingCount => _db.select('SELECT COUNT(*) AS n FROM outbox').first['n'] as int;

  bool hasPending(String target) => _db.select('SELECT 1 FROM outbox WHERE target=? LIMIT 1', [target]).isNotEmpty;

  void outboxDone(int seq) => _db.execute('DELETE FROM outbox WHERE seq=?', [seq]);

  void outboxFailed(int seq, String error) =>
      _db.execute('UPDATE outbox SET attempts=attempts+1, last_error=? WHERE seq=?', [error, seq]);

  void _rewriteOutboxTarget(String oldId, String newId) {
    for (final r in _db.select('SELECT seq, target, payload FROM outbox')) {
      final payload = (r['payload'] as String).replaceAll(oldId, newId);
      final target = (r['target'] as String) == oldId ? newId : r['target'];
      _db.execute('UPDATE outbox SET target=?, payload=? WHERE seq=?', [target, payload, r['seq']]);
    }
  }

  /// Removes everything (used when signing out, so the next person starts clean).
  void wipe() {
    for (final t in ['documents', 'folders', 'doc_folders', 'groups', 'files', 'annotations', 'outbox', 'meta', 'pdf_text']) {
      _db.execute('DELETE FROM $t');
    }
    if (pdfDir.existsSync()) {
      pdfDir.deleteSync(recursive: true);
      pdfDir.createSync();
    }
    notifyListeners();
  }
}
