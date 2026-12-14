// lib/features/bills/data/letterhead.dart
//
// The company letterhead behind a bill or challan PDF (migration 030): a
// full A4 page image, with the content kept clear of its header and footer.
// Without an image the same header and footer room stays blank, so every
// bill and challan has the standard layout (and fits pre-printed pads).

import 'dart:math';
import 'dart:typed_data';
import 'dart:ui';

import 'package:syncfusion_flutter_pdf/pdf.dart';

class Letterhead {
  const Letterhead({this.image, required this.topMm, required this.bottomMm});

  /// Null: blank header and footer room only.
  final Uint8List? image;
  final double topMm;
  final double bottomMm;
}

const _edge = 36.0; // half an inch, the plain page margin
double _pt(double mm) => mm * 72 / 25.4;

/// Blank room above a signature line, for a hand signature (about 18 mm).
const signRoom = 50.0;

/// A4 page set-up for [doc]; with a letterhead, the margins clear its
/// header and footer. Call before adding the first page.
void setUpPage(PdfDocument doc, Letterhead? letterhead) {
  doc.pageSettings
    ..size = PdfPageSize.a4
    ..margins.all = _edge;
  if (letterhead == null) return;
  doc.pageSettings.margins
    ..top = max(_edge, _pt(letterhead.topMm))
    ..bottom = max(_edge, _pt(letterhead.bottomMm));
}

/// The finished [pdf] with the letterhead behind every page. Each page is
/// copied onto a fresh margin-less page over the image: page graphics are
/// clipped to the margins, so the image can't be drawn on the page itself.
Future<Uint8List> addLetterhead(List<int> pdf, Letterhead? letterhead) async {
  final picture = letterhead?.image;
  if (picture == null) return Uint8List.fromList(pdf);
  final src = PdfDocument(inputBytes: pdf);
  final out = PdfDocument();
  const full = PdfPageSize.a4;
  out.pageSettings
    ..size = full
    ..margins.all = 0;
  final image = PdfBitmap(picture);
  for (var i = 0; i < src.pages.count; i++) {
    final g = out.pages.add().graphics;
    g.drawImage(image, Rect.fromLTWH(0, 0, full.width, full.height));
    g.drawPdfTemplate(src.pages[i].createTemplate(), Offset.zero, full);
  }
  final bytes = Uint8List.fromList(await out.save());
  out.dispose();
  src.dispose();
  return bytes;
}
