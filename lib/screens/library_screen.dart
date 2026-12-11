import 'package:flutter/material.dart';
import 'package:flutter_slidable/flutter_slidable.dart';

import '../api/auth.dart';
import '../data/db.dart';
import '../data/library.dart';
import '../data/sync.dart';
import '../l10n/strings.dart';
import '../services/appearance.dart';
import 'about.dart';
import 'duplicates_screen.dart';
import 'archive_reason.dart';
import 'themes_view.dart';
import '../services/themes.dart';
import 'rankings_dialog.dart';
import '../services/demo.dart';
import '../services/text_size.dart';
import 'add_paper.dart';
import 'offline_screen.dart';
import 'paper_details.dart';

/// The main screen: library views on the left, papers in the middle, the chosen paper on the right.
class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key, required this.onSignedOut});
  final VoidCallback onSignedOut;
  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  final _db = Db.instance;
  String _view = 'all';
  String _search = '';
  String _sort = 'added';
  // The left panel (views, folders, groups, tags) can be hidden for more room; remembered on the tablet.
  late bool _sidebar = _db.meta('sidebar_hidden') != '1';
  String? _selected;
  final _searchCtl = TextEditingController();
  final _online = GlobalKey<OnlineSearchPaneState>();

  /// What the search box searches: 'library' (as you type), 'mendeley' or 'scopus' (on Enter).
  late String _source = switch (_db.meta('search_source')) {
    'scopus' => 'scopus',
    'mendeley' => 'mendeley',
    _ => 'library',
  };

  void _setSource(String v) {
    setState(() {
      // Words typed for an online search mean nothing in the library: start the library afresh.
      if (v == 'library' && _source != 'library') _searchCtl.clear();
      _source = v;
      _search = v == 'library' ? _searchCtl.text : '';
    });
    _db.setMeta('search_source', v == 'library' ? null : v);
    if (v != 'library' && _searchCtl.text.trim().isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _online.currentState?.search(_searchCtl.text));
    }
  }

  @override
  void initState() {
    super.initState();
    _db.addListener(_refresh);
    Sync.instance.addListener(_refresh);
  }

  @override
  void dispose() {
    _db.removeListener(_refresh);
    Sync.instance.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  /// Room for a details column beside the list: only on a sideways tablet, and only if the paper
  /// list keeps a readable width (large iPads upright, or big text, open details on their own page).
  bool get _wide {
    final size = MediaQuery.sizeOf(context);
    if (size.height > size.width) return false;
    final side = _sidebar ? 260 * _grow + 15 : 15;
    return size.width - side - 420 * _grow >= 300;
  }

  // Side panes grow a little with the chosen text size so names stay readable.
  double get _grow => (MediaQuery.textScalerOf(context).scale(14) / 14).clamp(1.0, 1.4);

  /// Signs out (or leaves the sample library); everything on the tablet is cleared.
  Future<void> _signOut() async {
    final t = Strings.of(context);
    if (!await confirm(context, t[Demo.active ? 'demo.leaveConfirm' : 'signout.confirm'])) return;
    if (Demo.active) {
      Demo.end();
    } else {
      await Auth.instance.signOut();
      _db.wipe();
    }
    widget.onSignedOut();
  }

  @override
  Widget build(BuildContext context) {
    final t = Strings.of(context);
    final docs = _db.documents(view: _view, search: _search, sort: _sort);
    if (_selected != null && _db.document(_selected!) == null) _selected = null;

    final viewFolder = _view.startsWith('folder:') ? _view.substring(7) : null;
    final Widget list = _view.startsWith('theme:')
        ? ThemePassages(key: ValueKey(_view), theme: _view.substring(6))
        : _PaperList(
      docs: docs,
      selected: _selected,
      inTrash: _view == 'trash',
      onToggleRead: (id) => Library.instance.setRead(id, _db.document(id)?['read'] != true),
      // Archive is a folder in the personal library: not offered for group papers.
      onArchive: _view.startsWith('group:') || _view == 'trash'
          ? null
          : (id) async {
              final reason = await askArchiveReason(context);
              if (reason == null || !mounted) return;
              Library.instance.archive(id, folderName: t['paper.archive'], fromFolder: viewFolder);
              if (reason.isNotEmpty) {
                // The reason is kept as a tag, so it syncs and the Tags list counts it.
                final tags = ((_db.document(id)?['tags'] as List?) ?? const []).cast<String>();
                Library.instance.setTags(id, [...tags.where((x) => !x.startsWith(archivedTagPrefix)), '$archivedTagPrefix$reason']);
              }
              if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t['archive.done'])));
            },
      onDelete: (id) async {
        if (await confirm(context, t['paper.deleteConfirm'], ok: t['paper.deleteForever'])) {
          Library.instance.deleteForever(id);
        }
      },
      onTap: (id) {
        if (_wide) {
          setState(() => _selected = id);
        } else {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => Scaffold(
                appBar: AppBar(),
                body: PaperDetails(docId: id),
              ),
            ),
          );
        }
      },
    );

    // Side panel button: top left of the area beside the panel.
    void showSidebar(bool show) {
      setState(() => _sidebar = show);
      _db.setMeta('sidebar_hidden', show ? null : '1');
    }

    final panelHandle = _PanelHandle(
      open: _sidebar,
      tooltip: _sidebar ? t['sidebar.hide'] : t['sidebar.show'],
      onTap: () => showSidebar(!_sidebar),
    );
    // Upright tablet: the side panel takes about 40 % of the width, the papers the rest.
    final size = MediaQuery.sizeOf(context);
    final sideWidth = size.height > size.width ? size.width * 0.4 : 260 * _grow;

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            const Text('M2'),
            const SizedBox(width: 24),
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) {
                  // Show the source's name only when the box still leaves room to type.
                  final scale = MediaQuery.textScalerOf(context).scale(1);
                  final label = box.maxWidth >= 400 * scale;
                  String name(String s) => s == 'scopus' ? 'Scopus' : t['src.$s'];
                  const icons = {
                    'library': Icons.library_books_outlined,
                    'mendeley': Icons.public,
                    'scopus': Icons.travel_explore,
                  };
                  return TextField(
                    key: const Key('search-box'),
                    controller: _searchCtl,
                    textInputAction: TextInputAction.search,
                    style: Theme.of(context).textTheme.bodyLarge,
                    decoration: InputDecoration(
                      hintText: t['search.hint.$_source'],
                      prefixIconConstraints: const BoxConstraints(minHeight: 40),
                      prefixIcon: PopupMenuButton<String>(
                        key: const Key('search-source'),
                        tooltip: name(_source),
                        initialValue: _source,
                        onSelected: _setSource,
                        itemBuilder: (_) => [
                          for (final s in ['library', 'mendeley', 'scopus'])
                            PopupMenuItem(
                              value: s,
                              child: Row(children: [Icon(icons[s]), const SizedBox(width: 12), Text(name(s))]),
                            ),
                        ],
                        child: Padding(
                          padding: const EdgeInsets.only(left: 12, right: 6),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(icons[_source]),
                              if (label) ...[
                                const SizedBox(width: 6),
                                Text(name(_source), style: Theme.of(context).textTheme.bodyLarge),
                              ],
                              const Icon(Icons.arrow_drop_down),
                            ],
                          ),
                        ),
                      ),
                      suffixIcon: IconButton(
                        icon: Icon(_searchCtl.text.isEmpty ? Icons.search : Icons.close),
                        tooltip: _searchCtl.text.isEmpty ? null : t['common.clear'],
                        onPressed: () => _searchCtl.text.isEmpty
                            ? (_source == 'library' ? null : _online.currentState?.search(_searchCtl.text))
                            : setState(() {
                                _searchCtl.clear();
                                _search = '';
                              }),
                      ),
                      isDense: true,
                      border: const OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(24))),
                    ),
                    onChanged: (v) => setState(() {
                      if (_source == 'library') _search = v;
                    }),
                    onSubmitted: (v) {
                      if (_source != 'library') _online.currentState?.search(v);
                    },
                  );
                },
              ),
            ),
          ],
        ),
        actions: [
          const SizedBox(width: 8),
          if (_source == 'library')
            PopupMenuButton<String>(
              tooltip: t['library.sort'],
              icon: const Icon(Icons.sort),
              initialValue: _sort,
              onSelected: (v) => setState(() => _sort = v),
              itemBuilder: (_) => [
                for (final s in ['added', 'title', 'author', 'year'])
                  PopupMenuItem(value: s, child: Text(t['sort.$s'])),
              ],
            ),
          IconButton(
            tooltip: t['add.title'],
            icon: const Icon(Icons.add),
            onPressed: () => showAddPaper(
              context,
              folderId: _view.startsWith('folder:') ? _view.substring(7) : null,
              groupId: _view.startsWith('group:') ? _view.substring(6) : null,
            ),
          ),
          const _SyncButton(),
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'offline') {
                Navigator.of(context).push(MaterialPageRoute(builder: (_) => const OfflineScreen()));
              } else if (v == 'textSize') {
                showTextSizeDialog(context);
              } else if (v == 'display') {
                showAppearanceDialog(context);
              } else if (v == 'scopus') {
                showScopusKeyDialog(context);
              } else if (v == 'duplicates') {
                Navigator.of(context).push(MaterialPageRoute(builder: (_) => const DuplicatesScreen()));
              } else if (v == 'rankings') {
                showRankingsDialog(context);
              } else if (v == 'about') {
                showAbout(context);
              } else if (v == 'signout') {
                await _signOut();
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'offline', child: Text(t['menu.offline'])),
              PopupMenuItem(value: 'textSize', child: Text(t['menu.textSize'])),
              PopupMenuItem(value: 'display', child: Text(t['menu.display'])),
              PopupMenuItem(value: 'scopus', child: Text(t['menu.scopus'])),
              PopupMenuItem(value: 'rankings', child: Text(t['rank.title'])),
              PopupMenuItem(value: 'duplicates', child: Text(t['dup.title'])),
              PopupMenuItem(value: 'about', child: Text(t['menu.about'])),
              PopupMenuItem(value: 'signout', child: Text(t[Demo.active ? 'demo.leave' : 'menu.signout'])),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          if (Demo.active)
            Material(
              key: const Key('demo-banner'),
              color: Theme.of(context).colorScheme.tertiaryContainer,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: Row(
                  children: [
                    Icon(Icons.auto_stories_outlined, color: Theme.of(context).colorScheme.onTertiaryContainer),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        t['demo.banner'],
                        style: TextStyle(color: Theme.of(context).colorScheme.onTertiaryContainer),
                      ),
                    ),
                    TextButton(onPressed: _signOut, child: Text(t['demo.leave'])),
                  ],
                ),
              ),
            ),
          Expanded(
            child: Row(
              children: [
                if (_sidebar) ...[
                  // A left swipe on the panel hides it; the panel button brings it back.
                  GestureDetector(
                    key: const Key('sidebar'),
                    behavior: HitTestBehavior.translucent,
                    onHorizontalDragEnd: (d) {
                      if ((d.primaryVelocity ?? 0) < -200) showSidebar(false);
                    },
                    child: SizedBox(
                      width: sideWidth,
                      child: _Sidebar(
                        view: _view,
                        onView: (v) {
                          // Picking a library view goes back to searching the library.
                          if (_source != 'library') _setSource('library');
                          setState(() {
                            _view = v;
                            _selected = null;
                          });
                        },
                      ),
                    ),
                  ),
                ],
                panelHandle,
                if (_source != 'library')
                  Expanded(
                    child: OnlineSearchPane(
                      key: _online,
                      scopus: _source == 'scopus',
                      folderId: _view.startsWith('folder:') ? _view.substring(7) : null,
                      groupId: _view.startsWith('group:') ? _view.substring(6) : null,
                    ),
                  )
                else
                  Expanded(child: list),
                if (_wide && _source == 'library') ...[
                  const VerticalDivider(width: 1),
                  SizedBox(
                    width: 420 * _grow,
                    child: _selected == null
                        ? Center(
                            child: Text(
                              t['details.none'],
                              style: TextStyle(color: Theme.of(context).colorScheme.outline),
                            ),
                          )
                        : PaperDetails(key: ValueKey(_selected), docId: _selected!),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The line between the side panel and the papers, with a slim tab halfway down that hides or
/// shows the panel.
class _PanelHandle extends StatelessWidget {
  const _PanelHandle({required this.open, required this.tooltip, required this.onTap});
  final bool open;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: 14,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: Center(child: Container(width: 1, color: Theme.of(context).dividerColor)),
          ),
          Tooltip(
            message: tooltip,
            child: Material(
              color: scheme.surfaceContainerHighest,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(7),
                side: BorderSide(color: scheme.outlineVariant),
              ),
              child: InkWell(
                key: const Key('panel-handle'),
                borderRadius: BorderRadius.circular(7),
                onTap: onTap,
                child: SizedBox(
                  width: 14,
                  height: 64,
                  child: Icon(
                    open ? Icons.chevron_left : Icons.chevron_right,
                    size: 14,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Future<bool> confirm(BuildContext context, String message, {String? ok}) async {
  final t = Strings.of(context);
  return await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          content: Text(message),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t['common.cancel'])),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(ok ?? t['common.ok'])),
          ],
        ),
      ) ??
      false;
}

class _SyncButton extends StatelessWidget {
  const _SyncButton();
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([Sync.instance, Db.instance]),
    builder: (context, _) => _build(context),
  );

  Widget _build(BuildContext context) {
    final t = Strings.of(context);
    final s = Sync.instance;
    final pending = Db.instance.pendingCount;
    final (icon, tip) = switch (s.state) {
      SyncState.syncing => (
        null,
        s.downloadTotal > 0 ? t.f('sync.downloading', {'n': s.downloadDone, 'of': s.downloadTotal}) : t['sync.syncing'],
      ),
      SyncState.offline => (Icons.cloud_off, t['sync.offline']),
      SyncState.error => (Icons.sync_problem, t['sync.error']),
      SyncState.signedOut => (Icons.sync_problem, t['sync.signedOut']),
      SyncState.idle => (
        pending > 0 ? Icons.cloud_upload : Icons.cloud_done,
        pending > 0 ? t.f('sync.pending', {'n': pending}) : t['sync.done'],
      ),
    };
    return IconButton(
      tooltip: tip,
      onPressed: () {
        if (s.state == SyncState.idle || s.state == SyncState.offline) {
          s.run();
        } else {
          Navigator.of(context).push(MaterialPageRoute(builder: (_) => const OfflineScreen()));
        }
      },
      icon: icon == null
          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
          : Badge(
              isLabelVisible: pending > 0,
              label: Text('$pending'),
              // Green when everything is synced.
              child: Icon(icon, color: icon == Icons.cloud_done ? const Color(0xFF2E9B4F) : null),
            ),
    );
  }
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({required this.view, required this.onView});
  final String view;
  final ValueChanged<String> onView;

  @override
  Widget build(BuildContext context) {
    final t = Strings.of(context);
    final db = Db.instance;
    final folders = db.folders();
    final groups = db.groups();
    final tags = db.tags();
    final themes = Map.fromEntries(
        Themes.all().entries.toList()..sort((a, b) => a.key.toLowerCase().compareTo(b.key.toLowerCase())));

    Widget item(String v, IconData icon, String label, {int? count, double indent = 0}) => ListTile(
      dense: true,
      selected: view == v,
      contentPadding: EdgeInsets.only(left: 16 + indent, right: 16),
      horizontalTitleGap: 10,
      minLeadingWidth: 20,
      visualDensity: const VisualDensity(vertical: -3),
      minVerticalPadding: 0,
      leading: Icon(icon, size: 20),
      title: Text(label, overflow: TextOverflow.ellipsis),
      trailing: count == null ? null : Text('$count', style: Theme.of(context).textTheme.labelSmall),
      onTap: () => onView(v),
    );

    List<Widget> tree(String? parent, double indent) => [
      for (final f in folders.where((f) => f['parent_id'] == parent)) ...[
        item(
          'folder:${f['id']}',
          f['offline'] == 1 ? Icons.folder_special : Icons.folder_outlined,
          f['name'] as String,
          count: db.folderTreeCount(f['id'] as String),
          indent: indent,
        ),
        ...tree(f['id'] as String, indent + 16),
      ],
    ];

    Widget header(String text, {Widget? action}) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 8, 4),
      child: Row(
        children: [
          Expanded(child: Text(text, style: Theme.of(context).textTheme.labelMedium)),
          ?action,
        ],
      ),
    );

    return ListView(
      children: [
        item('all', Icons.library_books_outlined, t['view.all']),
        item('recent', Icons.schedule, t['view.recent']),
        item('favourites', Icons.star_outline, t['view.favourites']),
        item('unread', Icons.mark_email_unread_outlined, t['view.unread']),
        item('trash', Icons.delete_outline, t['view.trash']),
        header(
          t['view.folders'],
          action: IconButton(
            icon: const Icon(Icons.create_new_folder_outlined, size: 20),
            tooltip: t['folder.new'],
            onPressed: () => newFolderDialog(context),
          ),
        ),
        ...tree(null, 0),
        if (groups.isNotEmpty) header(t['view.groups']),
        for (final g in groups) item('group:${g['id']}', Icons.group_outlined, g['name'] as String),
        if (themes.isNotEmpty) header(t['view.themes']),
        for (final e in themes.entries)
          item('theme:${e.key}', Icons.sell_outlined, e.key, count: e.value.length),
        if (tags.isNotEmpty) header(t['view.tags']),
        for (final tag in tags) item('tag:$tag', Icons.label_outline, tag, count: db.count('tag:$tag')),
      ],
    );
  }
}

class _PaperList extends StatelessWidget {
  const _PaperList({
    required this.docs,
    required this.selected,
    required this.onTap,
    required this.inTrash,
    required this.onToggleRead,
    required this.onArchive,
    required this.onDelete,
  });
  final List<Map<String, dynamic>> docs;
  final String? selected;
  final ValueChanged<String> onTap;
  final bool inTrash;
  final ValueChanged<String> onToggleRead;
  final ValueChanged<String>? onArchive;
  final ValueChanged<String> onDelete;

  @override
  Widget build(BuildContext context) {
    final t = Strings.of(context);
    final theme = Theme.of(context);
    if (docs.isEmpty) {
      final loading = Sync.instance.state == SyncState.syncing && Sync.instance.lastSync == null;
      return Center(
        child: Text(
          loading ? t['common.loading'] : t['library.empty'],
          style: TextStyle(color: theme.colorScheme.outline),
        ),
      );
    }
    return SlidableAutoCloseBehavior(
      child: ListView.separated(
        itemCount: docs.length,
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (context, i) {
          final d = docs[i];
          final id = d['id'] as String;
          final unread = d['read'] != true;
          final meta = [d['source'], d['year']].where((x) => x != null && '$x'.isNotEmpty).join(' · ');
          // Swipe right: read / unread. Swipe left: Archive or Delete for good.
          return Slidable(
            key: ValueKey('paper-$id'),
            groupTag: 'papers',
            startActionPane: inTrash
                ? null
                : ActionPane(
                    motion: const DrawerMotion(),
                    extentRatio: 0.3,
                    dismissible: DismissiblePane(
                      closeOnCancel: true,
                      confirmDismiss: () async {
                        onToggleRead(id);
                        return false;
                      },
                      onDismissed: () {},
                    ),
                    children: [
                      SlidableAction(
                        onPressed: (_) => onToggleRead(id),
                        backgroundColor: theme.colorScheme.primary,
                        foregroundColor: theme.colorScheme.onPrimary,
                        icon: unread ? Icons.mark_email_read_outlined : Icons.mark_email_unread_outlined,
                        label: unread ? t['paper.markRead'] : t['paper.markUnread'],
                      ),
                    ],
                  ),
            endActionPane: ActionPane(
              motion: const DrawerMotion(),
              extentRatio: onArchive == null ? 0.3 : 0.55,
              children: [
                if (onArchive != null)
                  SlidableAction(
                    onPressed: (_) => onArchive!(id),
                    backgroundColor: theme.colorScheme.secondaryContainer,
                    foregroundColor: theme.colorScheme.onSecondaryContainer,
                    icon: Icons.archive_outlined,
                    label: t['paper.archive'],
                  ),
                SlidableAction(
                  onPressed: (_) => onDelete(id),
                  backgroundColor: const Color(0xFFC62828), // strong red in light and dark
                  foregroundColor: Colors.white,
                  icon: Icons.delete_forever_outlined,
                  label: t['common.delete'],
                ),
              ],
            ),
            child: ListTile(
              selected: id == selected,
              onTap: () => onTap(id),
              // Unread: bold dark title. Read: plain, greyed title.
              // PDF status: PDF icon with a green tick (on this tablet) or a cloud (only in Mendeley);
              // nothing when there is no PDF.
              leading: SizedBox(
                width: 32,
                child: !(d['_has_file'] as bool)
                    ? null
                    : Tooltip(
                        message: (d['_offline'] as bool) ? t['pdf.onTablet'] : t['pdf.inMendeley'],
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Icon(
                              (d['_offline'] as bool) ? Icons.picture_as_pdf : Icons.picture_as_pdf_outlined,
                              size: 28,
                              color: (d['_offline'] as bool) ? theme.colorScheme.primary : theme.colorScheme.outline,
                            ),
                            Positioned(
                              right: -4,
                              bottom: -4,
                              child: Container(
                                decoration: BoxDecoration(color: theme.colorScheme.surface, shape: BoxShape.circle),
                                padding: const EdgeInsets.all(1),
                                child: (d['_offline'] as bool)
                                    ? const Icon(Icons.check_circle, size: 14, color: Color(0xFF2E9B4F))
                                    : Icon(Icons.cloud, size: 14, color: theme.colorScheme.outline),
                              ),
                            ),
                          ],
                        ),
                      ),
              ),
              title: Text(
                (d['title'] as String?)?.trim().isNotEmpty == true ? d['title'] as String : t['paper.untitled'],
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: unread ? FontWeight.w800 : FontWeight.w400,
                  color: unread ? theme.colorScheme.onSurface : theme.colorScheme.onSurfaceVariant,
                ),
              ),
              subtitle: Text(
                [Db.authorsText(d), meta].where((s) => s.isNotEmpty).join('\n'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: d['starred'] == true ? Icon(Icons.star, color: Colors.amber.shade700, size: 20) : null,
            ),
          );
        },
      ),
    );
  }
}
