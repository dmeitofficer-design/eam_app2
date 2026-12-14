// lib/features/challans/data/challan_pdf.dart
//
// Draws a delivery challan as an A4 PDF in the paper layout: number and
// date, customer, final destination, references, the item table, warranty,
// note and the Receiver / Prepared By / Store Keeper signature boxes.

import 'dart:typed_data';
import 'dart:ui';

import 'package:syncfusion_flutter_pdf/pdf.dart';
import '../../bills/data/letterhead.dart';
import 'models/delivery_challan.dart';

// shortcut: standard Helvetica has no Bangla glyphs; embed a TTF if Bangla names appear.
Future<Uint8List> buildChallanPdf(DeliveryChallan c, {Letterhead? letterhead}) async {
  final doc = PdfDocument();
  setUpPage(doc, letterhead);
  final page = doc.pages.add();
  final g = page.graphics;
  final width = page.getClientSize().width;
  final pageHeight = page.getClientSize().height;

  final body = PdfStandardFont(PdfFontFamily.helvetica, 10);
  final bold = PdfStandardFont(PdfFontFamily.helvetica, 10, style: PdfFontStyle.bold);
  final title = PdfStandardFont(PdfFontFamily.helvetica, 16, style: PdfFontStyle.bold);
  final black = PdfSolidBrush(PdfColor(0, 0, 0));

  var y = 0.0;

  /// Draws wrapped text across [w] from [x]; returns the height used.
  double text(String s, PdfFont font, {double x = 0, double? w, PdfTextAlignment align = PdfTextAlignment.left}) {
    final box = w ?? width - x;
    final size = font.measureString(s, layoutArea: Size(box, 0));
    g.drawString(s, font,
        brush: black,
        bounds: Rect.fromLTWH(x, y, box, size.height),
        format: PdfStringFormat(alignment: align, lineAlignment: PdfVerticalAlignment.top),);
    return size.height;
  }

  // Title
  y += text(c.isVoid ? 'DELIVERY CHALLAN (VOID)' : 'DELIVERY CHALLAN', title, align: PdfTextAlignment.center) + 10;

  // Number + date
  final noH = text('Challan No: ${c.challanNo ?? '(not saved)'}', bold, w: width / 2);
  text('Date: ${challanDate(c.date)}', bold, x: width / 2, w: width / 2, align: PdfTextAlignment.right);
  y += noH + 2;
  if (c.fileNo != null && c.fileNo!.trim().isNotEmpty) y += text('File No: ${c.fileNo!.trim()}', body) + 2;
  y += 8;

  // Customer
  y += text('To', body);
  if (c.toDept != null && c.toDept!.trim().isNotEmpty) y += text(c.toDept!.trim(), body);
  y += text(c.clientName, bold);
  y += text(c.clientAddress, body) + 6;

  y += text('Final Destination: ${c.deliveryAddress}', body) + 2;
  final contact = [c.contactName, if (c.contactPhone != null) 'Mobile: ${c.contactPhone}']
      .whereType<String>()
      .where((s) => s.trim().isNotEmpty)
      .join(', ');
  if (contact.isNotEmpty) y += text('Contact Person: $contact', body) + 2;
  if (c.subject != null && c.subject!.trim().isNotEmpty) y += text('Subject: ${c.subject!.trim()}', bold) + 2;

  final refs = c.printedRefs;
  if (refs.isNotEmpty) {
    y += 4;
    y += text('Ref:', bold);
    for (final (i, r) in refs.indexed) {
      y += text('${i + 1}. $r', body, x: 16);
    }
  }
  y += 10;

  // Items
  // Films print a size column; other challans don't get an empty one.
  final sized = c.items.any((i) => i.size?.trim().isNotEmpty ?? false);
  final heads = ['SL', 'Description', if (sized) 'Size in Inch', 'Quantity', 'Remarks'];
  final grid = PdfGrid()..columns.add(count: heads.length);
  grid.columns[0].width = 34;
  if (sized) grid.columns[2].width = 64;
  grid.columns[heads.length - 2].width = 70;
  grid.columns[heads.length - 1].width = 90;
  grid.headers.add(1);
  final head = grid.headers[0];
  for (final (i, h) in heads.indexed) {
    head.cells[i].value = h;
    head.cells[i].style = PdfGridCellStyle(font: bold, cellPadding: PdfPaddings(left: 4, right: 4, top: 4, bottom: 4));
  }
  for (final (i, item) in c.items.indexed) {
    final row = grid.rows.add();
    row.cells[0].value = (i + 1).toString().padLeft(2, '0');
    row.cells[1].value = item.printedLines.join('\n');
    if (sized) row.cells[2].value = item.size?.trim() ?? '';
    row.cells[heads.length - 2].value = item.printedQty;
    row.cells[heads.length - 1].value = item.remarks ?? '';
  }
  grid.style = PdfGridStyle(font: body, cellPadding: PdfPaddings(left: 4, right: 4, top: 4, bottom: 4));
  final result = grid.draw(page: page, bounds: Rect.fromLTWH(0, y, width, 0))!;

  // After the table, possibly on a later page.
  var last = result.page;
  y = result.bounds.bottom + 10;
  void line(String s, PdfFont font) {
    final size = font.measureString(s, layoutArea: Size(width, 0));
    if (y + size.height > pageHeight - 80) {
      last = doc.pages.add();
      y = 0;
    }
    last.graphics.drawString(s, font, brush: black, bounds: Rect.fromLTWH(0, y, width, size.height));
    y += size.height + 4;
  }

  final warranty = c.printedWarranty;
  if (warranty != null) line(warranty, body);
  if (c.note != null && c.note!.trim().isNotEmpty) line('Note: ${c.note!.trim()}', body);
  if (c.isVoid && c.voidReason != null) line('Void: ${c.voidReason}', bold);

  // Signatures at the bottom of the last page: the line with the label and
  // name under it, and blank room above it to sign by hand.
  final sy = pageHeight - 32;
  if (y > sy - signRoom) {
    last = doc.pages.add();
  }
  final col = width / 3;
  final pen = PdfPen(PdfColor(0, 0, 0), width: 0.7);
  for (final (i, label) in ['Receiver', 'Prepared By', 'Store Keeper'].indexed) {
    final x = i * col + 12;
    last.graphics.drawLine(pen, Offset(x, sy), Offset(x + col - 24, sy));
    last.graphics.drawString(label, bold,
        brush: black,
        bounds: Rect.fromLTWH(x, sy + 3, col - 24, 14),
        format: PdfStringFormat(alignment: PdfTextAlignment.center),);
    if (i == 1 && c.createdByName != null) {
      last.graphics.drawString(c.createdByName!, body,
          brush: black,
          bounds: Rect.fromLTWH(x, sy + 17, col - 24, 14),
          format: PdfStringFormat(alignment: PdfTextAlignment.center),);
    }
  }

  final bytes = await doc.save();
  doc.dispose();
  return addLetterhead(bytes, letterhead);
}
