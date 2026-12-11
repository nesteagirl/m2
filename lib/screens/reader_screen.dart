import '../services/themes.dart';
import 'theme_picker.dart';
import 'listen_bar.dart';

import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';

import '../data/db.dart';
import '../data/library.dart';
import '../data/page_geometry.dart';
import '../l10n/strings.dart';
import 'paper_details.dart' show annotationColor, promptText;

/// Highlight colours offered in the reader (Mendeley's palette).
const highlightColours = <Map<String, int>>[
  {'r': 255, 'g': 245, 'b': 173}, // yellow
  {'r': 255, 'g': 181, 'b': 182}, // red
  {'r': 186, 'g': 226, 'b': 255}, // blue
  {'r': 201, 'g': 240, 'b': 185}, // green
  {'r': 222, 'g': 200, 'b': 255}, // purple
];

/// Reads one PDF: highlights in colour, notes on the page, night mode and search. Everything is
/// saved on the tablet straight away and sent to Mendeley at the next sync.
class ReaderScreen extends StatefulWidget {
  const ReaderScreen({super.key, required this.docId, required this.path, this.page});
  final String docId;
  final String path;
  /// Open at this page (from the Themes view).
  final int? page;
  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends State<ReaderScreen> {
  final _db = Db.instance;
  final _lib = Library.instance;
  final _controller = PdfViewerController();
  late final PdfTextSearcher _searcher = PdfTextSearcher(_controller)..addListener(_refresh);
  final _searchCtl = TextEditingController();
  bool _searching = false;
  bool _night = false;
  bool _placingNote = false;
  bool _showPanel = false;
  int _colour = 0;
  List<Map<String, dynamic>> _anns = [];

  @override
  void initState() {
    super.initState();
    _night = _db.meta('night_mode') == '1';
    _colour = int.tryParse(_db.meta('highlight_colour') ?? '') ?? 0;
    _load();
    _db.addListener(_load);
  }

  @override
  void dispose() {
    _db.removeListener(_load);
    _searcher.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  void _load() {
    _anns = _db.annotations(widget.docId).where((a) => a['positions'] != null).toList();
    if (mounted) {
      setState(() {});
      if (_controller.isReady) _controller.invalidate();
    }
    _loadQuotes();
  }

  /// The words under each highlight, read from the PDF (Mendeley stores only the boxes).
  final _quotes = <String, String>{};

  Future<void> _loadQuotes() async {
    if (!_controller.isReady) return;
    var changed = false;
    for (final a in _anns.where((a) => a['type'] == 'highlight' && !_quotes.containsKey(a['id']))) {
      final words = <String>[];
      for (final pos in (a['positions'] as List).cast<Map>()) {
        final page = _page(pos['page'] as int);
        if (page == null) continue;
        final r = PageGeometry.fromMendeley(pos, page);
        final text = await page.loadStructuredText(ensureLoaded: true);
        final buf = StringBuffer();
        for (var i = 0; i < text.charRects.length && i < text.fullText.length; i++) {
          final c = text.charRects[i];
          final cx = (c.left + c.right) / 2, cy = (c.top + c.bottom) / 2;
          if (cx >= r.left && cx <= r.right && cy <= r.top && cy >= r.bottom) buf.write(text.fullText[i]);
        }
        if (buf.isNotEmpty) words.add(buf.toString().trim());
      }
      _quotes[a['id'] as String] = words.join(' ').replaceAll(RegExp(r'\s+'), ' ');
      changed = true;
    }
    if (changed && mounted) setState(() {});
  }

  // ---------------------------------------------------------------- geometry
  PdfPage? _page(int pageNumber) {
    final pages = _controller.isReady ? _controller.document.pages : const <PdfPage>[];
    return pageNumber >= 1 && pageNumber <= pages.length ? pages[pageNumber - 1] : null;
  }

  /// Splits a selection into one box per line, so highlights hug the text like Mendeley's.
  List<Map<String, dynamic>> _lineBoxes(List<PdfPageTextRange> ranges) {
    final out = <Map<String, dynamic>>[];
    for (final range in ranges) {
      final page = _page(range.pageNumber);
      if (page == null) continue;
      Map<String, dynamic> pos(PdfRect r) => PageGeometry.toMendeley(r, page);
      final rects = range.pageText.charRects;
      PdfRect? line;
      for (var i = range.start; i < range.end && i < rects.length; i++) {
        final c = rects[i];
        if (c.width <= 0 || c.height <= 0) continue;
        if (line == null) {
          line = c;
          continue;
        }
        final overlap = (line.top < c.top ? line.top : c.top) - (line.bottom > c.bottom ? line.bottom : c.bottom);
        final minH = line.height < c.height ? line.height : c.height;
        if (overlap >= minH * 0.5) {
          line = line.merge(c);
        } else {
          out.add(pos(line));
          line = c;
        }
      }
      if (line != null) out.add(pos(line));
    }
    return out;
  }

  // ---------------------------------------------------------------- actions
  Future<void> _highlightSelection(PdfTextSelectionDelegate sel, {bool withNote = false}) async {
    final ranges = await sel.getSelectedTextRanges();
    final boxes = _lineBoxes(ranges);
    await sel.clearTextSelection();
    if (boxes.isEmpty) return;
    final doc = _db.document(widget.docId);
    final h = _lib.addAnnotation({
      'document_id': widget.docId,
      'type': 'highlight',
      'positions': boxes,
      'color': highlightColours[_colour],
      'group_id': ?doc?['group_id'],
    });
    // Themes and comment: Mendeley keeps no text on a highlight, so they go in a small note pinned
    // where the highlighted text starts (see Themes).
    if (!mounted) return;
    final picked = await showThemePicker(context, focusComment: withNote);
    if (picked != null && (picked.themes.isNotEmpty || picked.comment.isNotEmpty)) {
      Themes.set(h, picked.themes, picked.comment);
    }
  }

  Future<void> _addNoteAt(PdfPage page, PdfPoint p) async {
    final text = await promptText(context, Strings.of(context)['ann.newNote']);
    if (text == null || text.trim().isEmpty) return;
    final doc = _db.document(widget.docId);
    _lib.addAnnotation({
      'document_id': widget.docId,
      'type': 'sticky_note',
      'text': text.trim(),
      'color': highlightColours[2],
      'positions': [PageGeometry.noteAt(p, page)],
      'group_id': ?doc?['group_id'],
    });
  }

  Future<void> _editAnnotation(Map<String, dynamic> a) async {
    final t = Strings.of(context);
    final ctl = TextEditingController(text: a['text'] as String? ?? '');
    final isHighlight = a['type'] == 'highlight';
    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (c) => Padding(
        padding: EdgeInsets.fromLTRB(24, 16, 24, 24 + MediaQuery.viewInsetsOf(c).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(isHighlight ? t['ann.highlight'] : t['ann.note'], style: Theme.of(c).textTheme.titleMedium),
            const SizedBox(height: 12),
            if (isHighlight)
              Row(
                children: [
                  for (final col in highlightColours)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () {
                          _lib.updateAnnotation(a['id'] as String, {'color': col});
                          Navigator.pop(c, 'colour');
                        },
                        child: CircleAvatar(
                          radius: 18,
                          backgroundColor: Color.fromARGB(255, col['r']!, col['g']!, col['b']!),
                          child: _sameColour(a['color'] as Map?, col)
                              ? const Icon(Icons.check, color: Colors.black54)
                              : null,
                        ),
                      ),
                    ),
                ],
              ),
            if (isHighlight) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                key: const Key('edit-themes'),
                onPressed: () => Navigator.pop(c, 'themes'),
                icon: const Icon(Icons.sell_outlined),
                label: Text(() {
                  final th = Themes.parse(Themes.noteFor(a, _db.annotations(widget.docId))?['text'] as String?);
                  return th.isEmpty ? t['theme.title'] : th.join(' · ');
                }()),
              ),
            ],
            const SizedBox(height: 12),
            if (!isHighlight)
              TextField(
                controller: ctl,
                autofocus: true,
                minLines: 2,
                maxLines: 8,
                decoration: InputDecoration(
                  hintText: isHighlight ? t['ann.addComment'] : t['ann.newNote'],
                  border: const OutlineInputBorder(),
                ),
              ),
            const SizedBox(height: 12),
            Row(
              children: [
                TextButton.icon(
                  onPressed: () => Navigator.pop(c, 'delete'),
                  icon: const Icon(Icons.delete_outline),
                  label: Text(t['common.delete']),
                ),
                const Spacer(),
                TextButton(onPressed: () => Navigator.pop(c), child: Text(t['common.cancel'])),
                const SizedBox(width: 8),
                if (!isHighlight)
                  FilledButton(onPressed: () => Navigator.pop(c, 'save'), child: Text(t['common.save'])),
              ],
            ),
          ],
        ),
      ),
    );
    if (result == 'themes' && mounted) {
      final note = Themes.noteFor(a, _db.annotations(widget.docId));
      final picked = await showThemePicker(context,
          selected: Themes.parse(note?['text'] as String?), comment: Themes.strip(note?['text'] as String?));
      if (picked != null) Themes.set(a, picked.themes, picked.comment);
      return;
    }
    if (result == 'delete') {
      // A highlight's pinned theme/comment note goes with it.
      if (isHighlight) {
        final note = Themes.noteFor(a, _db.annotations(widget.docId));
        if (note != null) _lib.deleteAnnotation(note['id'] as String);
      }
      _lib.deleteAnnotation(a['id'] as String);
    } else if (!isHighlight && result == 'save' && ctl.text.trim() != (a['text'] ?? '')) {
      if (!isHighlight && ctl.text.trim().isEmpty) {
        _lib.deleteAnnotation(a['id'] as String);
      } else {
        _lib.updateAnnotation(a['id'] as String, {'text': ctl.text.trim()});
      }
    }
  }

  static bool _sameColour(Map? a, Map b) => a != null && a['r'] == b['r'] && a['g'] == b['g'] && a['b'] == b['b'];

  Map<String, dynamic>? _annotationAt(PdfPage page, PdfPoint p) {
    for (final a in _anns.reversed) {
      for (final pos in (a['positions'] as List).cast<Map>()) {
        if (pos['page'] != page.pageNumber) continue;
        if (a['type'] == 'sticky_note') {
          final c = PageGeometry.noteAnchor(pos, page);
          if ((p.x - c.x).abs() <= 12 && (p.y - c.y).abs() <= 12) return a;
          continue;
        }
        final r = PageGeometry.fromMendeley(pos, page);
        if (p.x >= r.left - 2 && p.x <= r.right + 2 && p.y <= r.top + 2 && p.y >= r.bottom - 2) return a;
      }
    }
    return null;
  }

  // ---------------------------------------------------------------- painting
  void _paintHighlights(ui.Canvas canvas, Rect pageRect, PdfPage page) {
    for (final a in _anns) {
      if (a['type'] != 'highlight') continue;
      final colour = annotationColor(a, Brightness.light);
      final paint = Paint()
        ..color = colour.withValues(alpha: _night ? 0.5 : 0.9)
        ..blendMode = _night ? BlendMode.screen : BlendMode.multiply;
      for (final pos in (a['positions'] as List).cast<Map>()) {
        if (pos['page'] != page.pageNumber) continue;
        final r = PageGeometry.fromMendeley(
          pos,
          page,
        ).toRect(page: page, scaledPageSize: pageRect.size).translate(pageRect.left, pageRect.top);
        canvas.drawRect(r, paint);
      }
      if ((a['text'] as String?)?.isNotEmpty == true) {
        // A small mark at the end of a highlight that has a comment.
        final last = (a['positions'] as List).cast<Map>().lastWhere(
          (p) => p['page'] == page.pageNumber,
          orElse: () => {},
        );
        if (last.isNotEmpty) {
          final r = PageGeometry.fromMendeley(
            last,
            page,
          ).toRect(page: page, scaledPageSize: pageRect.size).translate(pageRect.left, pageRect.top);
          canvas.drawCircle(r.topRight, 4, Paint()..color = Colors.orange.shade700);
        }
      }
    }
  }

  List<Widget> _noteOverlays(BuildContext context, Rect pageRect, PdfPage page) {
    final out = <Widget>[];
    for (final a in _anns) {
      if (a['type'] != 'sticky_note') continue;
      for (final pos in (a['positions'] as List).cast<Map>()) {
        if (pos['page'] != page.pageNumber) continue;
        // The icon is centred on the note's anchor point: correct on rotated pages too.
        final c = PageGeometry.noteAnchor(pos, page).toOffset(page: page, scaledPageSize: pageRect.size);
        out.add(
          Positioned(
            left: c.dx - 16,
            top: c.dy - 16,
            child: PdfOverlayInteractionRegion(
              onTap: (_) {
                _editAnnotation(a);
                return true;
              },
              child: Tooltip(
                message: a['text'] as String? ?? '',
                child: Icon(
                  Icons.sticky_note_2,
                  size: 32,
                  color: annotationColor(a, Brightness.light).withValues(alpha: 1),
                  shadows: const [Shadow(blurRadius: 2, color: Colors.black45)],
                ),
              ),
            ),
          ),
        );
        break;
      }
    }
    return out;
  }

  // ---------------------------------------------------------------- build
  @override
  Widget build(BuildContext context) {
    final t = Strings.of(context);
    final doc = _db.document(widget.docId);
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: _night ? const Color(0xFF1E1E1E) : null,
      appBar: AppBar(
        title: _searching
            ? TextField(
                controller: _searchCtl,
                autofocus: true,
                decoration: InputDecoration(hintText: t['reader.searchHint'], border: InputBorder.none),
                onSubmitted: (v) => _searcher.startTextSearch(v, caseInsensitive: true, goToFirstMatch: true),
              )
            : Text(doc?['title'] as String? ?? '', maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          if (!_searching) ListenArticleButton(docId: widget.docId),
          if (_searching) ...[
            if (_searcher.isSearching)
              const Padding(
                padding: EdgeInsets.all(12),
                child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
              )
            else if (_searchCtl.text.isNotEmpty)
              Center(
                child: Text(
                  _searcher.matches.isEmpty
                      ? t['reader.noMatches']
                      : '${(_searcher.currentIndex ?? 0) + 1} / ${_searcher.matches.length}',
                ),
              ),
            IconButton(
              icon: const Icon(Icons.keyboard_arrow_up),
              onPressed: _searcher.hasMatches ? _searcher.goToPrevMatch : null,
            ),
            IconButton(
              icon: const Icon(Icons.keyboard_arrow_down),
              onPressed: _searcher.hasMatches ? _searcher.goToNextMatch : null,
            ),
            IconButton(
              icon: const Icon(Icons.close),
              onPressed: () => setState(() {
                _searching = false;
                _searchCtl.clear();
                _searcher.resetTextSearch();
              }),
            ),
          ] else ...[
            IconButton(
              tooltip: t['reader.search'],
              icon: const Icon(Icons.search),
              onPressed: () => setState(() => _searching = true),
            ),
            PopupMenuButton<int>(
              tooltip: t['reader.colour'],
              icon: Icon(
                Icons.border_color,
                color: Color.fromARGB(
                  255,
                  highlightColours[_colour]['r']!,
                  highlightColours[_colour]['g']!,
                  highlightColours[_colour]['b']!,
                ),
                shadows: const [Shadow(blurRadius: 1.5, color: Colors.black54)],
              ),
              onSelected: (i) {
                setState(() => _colour = i);
                _db.setMeta('highlight_colour', '$i');
              },
              itemBuilder: (_) => [
                for (var i = 0; i < highlightColours.length; i++)
                  PopupMenuItem(
                    value: i,
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 12,
                          backgroundColor: Color.fromARGB(
                            255,
                            highlightColours[i]['r']!,
                            highlightColours[i]['g']!,
                            highlightColours[i]['b']!,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(t['colour.$i']),
                        if (i == _colour) ...[const Spacer(), const Icon(Icons.check, size: 18)],
                      ],
                    ),
                  ),
              ],
            ),
            IconButton(
              tooltip: t['reader.addNote'],
              isSelected: _placingNote,
              icon: const Icon(Icons.add_comment_outlined),
              selectedIcon: const Icon(Icons.add_comment),
              onPressed: () {
                setState(() => _placingNote = !_placingNote);
                if (_placingNote) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t['reader.tapToPlace'])));
                }
              },
            ),
            IconButton(
              tooltip: _night ? t['reader.dayMode'] : t['reader.nightMode'],
              icon: Icon(_night ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
              onPressed: () {
                setState(() => _night = !_night);
                _db.setMeta('night_mode', _night ? '1' : null);
                _controller.invalidate();
              },
            ),
            IconButton(
              tooltip: t['reader.annotations'],
              isSelected: _showPanel,
              icon: Badge(
                isLabelVisible: _anns.isNotEmpty,
                label: Text('${_anns.length}'),
                child: const Icon(Icons.view_sidebar_outlined),
              ),
              onPressed: () => setState(() => _showPanel = !_showPanel),
            ),
          ],
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: ListenBar(docId: widget.docId),
        ),
      ),
      body: Row(
        children: [
          Expanded(
            child: PdfViewer.file(
              widget.path,
              controller: _controller,
              params: PdfViewerParams(
                backgroundColor: _night ? const Color(0xFF1E1E1E) : const Color(0xFFE8E8E8),
                pageImageColorFilter: _night
                    ? const ColorFilter.matrix([
                        -0.9,
                        0,
                        0,
                        0,
                        230,
                        0,
                        -0.9,
                        0,
                        0,
                        230,
                        0,
                        0,
                        -0.9,
                        0,
                        230,
                        0,
                        0,
                        0,
                        1,
                        0,
                      ])
                    : null,
                pagePaintCallbacks: [_paintHighlights, _searcher.pageTextMatchPaintCallback],
                pageOverlaysBuilder: _noteOverlays,
                textSelectionParams: const PdfTextSelectionParams(enabled: true),
                onViewerReady: (_, controller) {
                  _loadQuotes();
                  if (widget.page case final p? when p > 1) {
                    controller.goToPage(pageNumber: p, anchor: PdfPageAnchor.top, duration: Duration.zero);
                  }
                },
                customizeContextMenuItems: (params, items) {
                  if (params.contextMenuFor != PdfViewerPart.selectedText) return;
                  items.insertAll(0, [
                    ContextMenuButtonItem(
                      label: t['ann.highlight'],
                      onPressed: () {
                        params.dismissContextMenu();
                        _highlightSelection(params.textSelectionDelegate);
                      },
                    ),
                    ContextMenuButtonItem(
                      label: t['ann.highlightWithComment'],
                      onPressed: () {
                        params.dismissContextMenu();
                        _highlightSelection(params.textSelectionDelegate, withNote: true);
                      },
                    ),
                  ]);
                },
                onGeneralTap: (context, controller, details) {
                  final hit = controller.getPdfPageHitTestResult(
                    details.documentPosition,
                    useDocumentLayoutCoordinates: true,
                  );
                  if (hit == null) return false;
                  if (_placingNote && details.type == PdfViewerGeneralTapType.tap) {
                    setState(() => _placingNote = false);
                    _addNoteAt(hit.page, hit.offset);
                    return true;
                  }
                  if (details.type == PdfViewerGeneralTapType.tap && details.tapOn != PdfViewerPart.selectedText) {
                    final a = _annotationAt(hit.page, hit.offset);
                    if (a != null) {
                      _editAnnotation(a);
                      return true;
                    }
                  }
                  if (details.type == PdfViewerGeneralTapType.longPress && details.tapOn == PdfViewerPart.background) {
                    _addNoteAt(hit.page, hit.offset);
                    return true;
                  }
                  return false;
                },
                loadingBannerBuilder: (context, done, total) => Center(child: Text(t['common.loading'])),
              ),
            ),
          ),
          if (_showPanel) ...[
            const VerticalDivider(width: 1),
            SizedBox(
              width: 320,
              child: _anns.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(t['reader.noAnnotations'], textAlign: TextAlign.center),
                      ),
                    )
                  : ListView(
                      children: [
                        for (final a in [..._anns]..sort((x, y) => _firstPage(x).compareTo(_firstPage(y))))
                          ListTile(
                            leading: Icon(
                              a['type'] == 'highlight' ? Icons.border_color : Icons.sticky_note_2_outlined,
                              color: annotationColor(a, theme.brightness),
                            ),
                            title: Text(
                              (a['text'] as String?)?.isNotEmpty == true
                                  ? a['text'] as String
                                  : (_quotes[a['id']]?.isNotEmpty == true
                                        ? '“${_quotes[a['id']]}”'
                                        : t['ann.highlightNoText']),
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(t.f('ann.page', {'n': _firstPage(a)})),
                            onTap: () => _controller.goToPage(pageNumber: _firstPage(a)),
                            onLongPress: () => _editAnnotation(a),
                          ),
                      ],
                    ),
            ),
          ],
        ],
      ),
    );
  }

  static int _firstPage(Map a) => ((a['positions'] as List).first as Map)['page'] as int? ?? 1;
}
