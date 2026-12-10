import 'package:pdfrx/pdfrx.dart';

/// Converts note and highlight positions between Mendeley's way of measuring a page and the PDF
/// reader's.
///
/// Mendeley stores positions in PDF points measured from the page's own origin (the corner of its
/// full area, "user space"), y upwards. The PDF reader measures from the corner of the *visible*
/// area instead. On most pages the two corners are the same, but many journal PDFs crop their
/// pages, and some pages start at a non-zero origin; there every mark would land shifted by that
/// amount. All positions are therefore stored in Mendeley's form and converted here, at the one
/// place where the reader draws or reads them.
///
/// Rotated pages need nothing extra: both sides measure on the unrotated page.
class PageGeometry {
  /// Where the visible area's corner sits, in the page's own coordinates.
  static ({double x, double y}) origin(PdfPage page) {
    try {
      final d = page as dynamic; // the native page keeps these as public fields
      return (x: (d.bbLeft as num).toDouble(), y: (d.bbBottom as num).toDouble());
    } catch (_) {
      return (x: 0, y: 0);
    }
  }

  /// A Mendeley position → a rectangle the reader can draw.
  static PdfRect fromMendeley(Map pos, PdfPage page) {
    final o = origin(page);
    final tl = pos['top_left'] as Map;
    final br = pos['bottom_right'] as Map;
    final x1 = (tl['x'] as num).toDouble() - o.x, x2 = (br['x'] as num).toDouble() - o.x;
    final y1 = (tl['y'] as num).toDouble() - o.y, y2 = (br['y'] as num).toDouble() - o.y;
    return PdfRect(x1 < x2 ? x1 : x2, y1 > y2 ? y1 : y2, x1 < x2 ? x2 : x1, y1 > y2 ? y2 : y1);
  }

  /// A note's spot on the page. Mendeley anchors a note by its `top_left` point (Zotero's importer
  /// does the same); the note's icon is drawn centred on it.
  static PdfPoint noteAnchor(Map pos, PdfPage page) {
    final o = origin(page);
    final tl = pos['top_left'] as Map;
    return PdfPoint((tl['x'] as num).toDouble() - o.x, (tl['y'] as num).toDouble() - o.y);
  }

  /// A note placed at [p] (the reader's coordinates) → a Mendeley position anchored there.
  static Map<String, dynamic> noteAt(PdfPoint p, PdfPage page, {double size = 20}) =>
      toMendeley(PdfRect(p.x, p.y, p.x + size, p.y - size), page);

  /// A rectangle from the reader → a Mendeley position.
  static Map<String, dynamic> toMendeley(PdfRect r, PdfPage page) {
    final o = origin(page);
    return {
      'top_left': {'x': r.left + o.x, 'y': r.top + o.y},
      'bottom_right': {'x': r.right + o.x, 'y': r.bottom + o.y},
      'page': page.pageNumber,
    };
  }
}
