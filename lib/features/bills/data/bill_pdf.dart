// lib/features/bills/data/bill_pdf.dart
//
// Draws a bill as an A4 PDF in the layout of the UNOPS bill: header table,
// items (Unit Price x Sold Qty = Amount), amount in words, terms, totals,
// bank details and the two signature blocks.

import 'dart:typed_data';
import 'dart:ui';

import 'package:syncfusion_flutter_pdf/pdf.dart';
import 'letterhead.dart';
import 'models/bill.dart';
import 'models/company_settings.dart';

// shortcut: standard Helvetica has no Bangla glyphs; embed a TTF if Bangla names appear.
/// [settings]: today's company details, for bills not saved yet or saved
/// before the bill kept its own copy.
Future<Uint8List> buildBillPdf(Bill b, {CompanySettings? settings, Letterhead? letterhead}) async {
  final co = b.company ?? settings ?? CompanySettings.fallback;
  final bankRows = [
    ('Account Name', co.bankAccountName),
    ('Account No.', co.bankAccountNo),
    ('Bank Name', co.bankName),
    ('Branch', co.bankBranch),
    ('Routing No. / Swift Code', co.bankRouting),
  ];
  final doc = PdfDocument();
  setUpPage(doc, letterhead);
  var page = doc.pages.add();
  final width = page.getClientSize().width;
  final pageHeight = page.getClientSize().height;

  final body = PdfStandardFont(PdfFontFamily.helvetica, 9);
  final bold = PdfStandardFont(PdfFontFamily.helvetica, 9, style: PdfFontStyle.bold);
  final title = PdfStandardFont(PdfFontFamily.helvetica, 16, style: PdfFontStyle.bold);
  final black = PdfSolidBrush(PdfColor(0, 0, 0));
  final pad = PdfPaddings(left: 4, right: 4, top: 3, bottom: 3);
  final noBorder = PdfBorders(
    left: PdfPens.transparent,
    right: PdfPens.transparent,
    top: PdfPens.transparent,
    bottom: PdfPens.transparent,
  );
  final right = PdfStringFormat(alignment: PdfTextAlignment.right);

  var y = 0.0;

  /// Draws [grid] at [x], [y] across [w]; moves y below it (maybe on a new page).
  double draw(PdfGrid grid, {double x = 0, double? w, bool advance = true}) {
    final r = grid.draw(page: page, bounds: Rect.fromLTWH(x, y, w ?? width - x, 0))!;
    if (r.page != page) page = r.page;
    if (advance) y = r.bounds.bottom;
    return r.bounds.bottom;
  }

  /// A new page when [h] doesn't fit.
  void room(double h) {
    if (y + h > pageHeight) {
      page = doc.pages.add();
      y = 0;
    }
  }

  // Title
  final t = b.isVoid ? 'BILL (VOID)' : 'BILL';
  final th = title.measureString(t).height;
  page.graphics.drawString(t, title,
      brush: black,
      bounds: Rect.fromLTWH(0, y, width, th),
      format: PdfStringFormat(alignment: PdfTextAlignment.center),);
  y += th + 8;

  // Header: label : value | label : value
  final head = PdfGrid()..columns.add(count: 6);
  for (final (i, w) in [78.0, 8.0, null, 62.0, 8.0, 150.0].indexed) {
    if (w != null) head.columns[i].width = w;
  }
  final address = [b.clientAddress.trim(), if ((b.deliveryAddress ?? '').trim().isNotEmpty) 'Delivery: ${b.deliveryAddress!.trim()}'];
  final rows = [
    ('Customer Name', b.clientName, 'Invoice No', b.billNo ?? '(not saved)'),
    ('Address', address.join('\n'), 'Ref No', b.printedRefs.join('\n')),
    ('Mobile', b.mobile ?? '', 'Sold By', 'ACCOUNTS'),
    ('Narration', b.narration ?? '', 'Date & Time', billDate(b.date)),
    ('Attention', b.attention ?? '', '', ''),
  ];
  for (final (l1, v1, l2, v2) in rows) {
    final r = head.rows.add();
    final cells = [l1, ':', v1, l2, l2.isEmpty ? '' : ':', v2];
    for (final (i, v) in cells.indexed) {
      r.cells[i].value = v;
      r.cells[i].style = PdfGridCellStyle(font: i == 0 || i == 3 ? bold : body, borders: noBorder, cellPadding: pad);
    }
  }
  draw(head);
  y += 8;

  // Items
  final items = PdfGrid()..columns.add(count: 5);
  items.columns[0].width = 26;
  items.columns[2].width = 66;
  items.columns[3].width = 70;
  items.columns[4].width = 82;
  items.headers.add(1);
  for (final (i, h) in ['SL', 'Description', 'Unit Price', 'Sold Qty', 'Amount'].indexed) {
    items.headers[0].cells[i]
      ..value = h
      ..style = PdfGridCellStyle(font: bold, cellPadding: pad, format: i >= 2 ? right : null);
  }
  for (final (n, i) in b.items.indexed) {
    final r = items.rows.add();
    final values = ['${n + 1}', i.printedLines.join('\n'), taka(i.unitPrice), i.printedQty, taka(i.amount)];
    for (final (c, v) in values.indexed) {
      r.cells[c]
        ..value = v
        ..style = PdfGridCellStyle(font: body, cellPadding: pad, format: c >= 2 ? right : null);
    }
    if (i.ait) r.cells[1].value = '${r.cells[1].value}\n(AIT/AT ${_pct(b.aitPercent)})';
  }
  items.style = PdfGridStyle(font: body, cellPadding: pad);
  draw(items);
  y += 8;

  // Words + terms on the left, totals on the right.
  final totals = <(String, int, bool)>[
    (b.vatPercent > 0 ? 'Total Amount' : 'Total Amount & Excluding Vat', b.subtotal, false),
    ('Less Discount', b.discount, false),
    ('Add Installation / Service Charges', b.serviceCharge, false),
    if (b.vatPercent > 0) ('Add VAT ${_pct(b.vatPercent)}', b.vat, false),
    if (b.ait > 0) ('Less AIT/AT ${_pct(b.aitPercent)}', b.ait, false),
    ('Net Payable Amount', b.net, true),
  ];
  room(totals.length * 16 + 20);
  // One table: words and terms on the left (spanning all rows), totals on the right.
  final sums = PdfGrid()..columns.add(count: 3);
  sums.columns[1].width = 170;
  sums.columns[2].width = 82;
  for (final (n, (label, paisa, strong)) in totals.indexed) {
    final r = sums.rows.add();
    final f = strong ? bold : body;
    r.cells[1]
      ..value = label
      ..style = PdfGridCellStyle(font: f, cellPadding: pad);
    r.cells[2]
      ..value = taka(paisa)
      ..style = PdfGridCellStyle(font: f, cellPadding: pad, format: right);
    if (n == 0) {
      r.cells[0]
        ..value = [
          'Amount In Word:',
          takaInWords(b.net),
          if ((b.terms ?? '').trim().isNotEmpty) ...['', 'Terms & Reference:', b.terms!.trim()],
        ].join('\n')
        ..rowSpan = totals.length
        ..style = PdfGridCellStyle(font: body, borders: noBorder, cellPadding: PdfPaddings(left: 0, right: 10, top: 3, bottom: 3));
    }
  }
  draw(sums);
  y += 10;

  /// One borderless line of text.
  void para(PdfGrid g, String s, PdfFont f) {
    final r = g.rows.add();
    r.cells[0]
      ..value = s
      ..style = PdfGridCellStyle(font: f, borders: noBorder, cellPadding: pad);
  }

  if (b.isVoid && (b.voidReason ?? '').isNotEmpty) {
    final g = PdfGrid()..columns.add(count: 1);
    para(g, 'Void: ${b.voidReason}', bold);
    draw(g);
    y += 4;
  }

  // How to pay: bank details, or a line for cheque / cash.
  room(bankRows.length * 15 + 110);
  final sealPage = page;
  final sealY = y;
  final payTitle = PdfGrid()..columns.add(count: 1);
  switch (b.payMethod) {
    case 'Cheque':
      para(payTitle, 'Payment by Cheque:', bold);
      para(payTitle, 'Please issue an A/C payee cheque in favour of "${co.bankAccountName}".', body);
      draw(payTitle, w: width * 0.75);
    case 'Cash':
      para(payTitle, 'Payment in Cash:', bold);
      para(payTitle, 'Please pay in cash to ${co.companyName} against a money receipt.', body);
      draw(payTitle, w: width * 0.75);
    default:
      para(payTitle, 'Bank Details for Payment:', bold);
      draw(payTitle);
      final bank = PdfGrid()..columns.add(count: 2);
      bank.columns[0].width = 130;
      for (final (k, v) in bankRows) {
        final r = bank.rows.add();
        r.cells[0]
          ..value = k
          ..style = PdfGridCellStyle(font: bold, cellPadding: pad);
        r.cells[1]
          ..value = v
          ..style = PdfGridCellStyle(font: body, cellPadding: pad);
      }
      draw(bank, w: width * 0.75);
  }

  // PAID / PARTLY PAID stamp beside the payment details.
  if (b.canSavePdf && b.paid > 0) {
    final paid = b.outstanding <= 0;
    drawSeal(
      sealPage.graphics,
      Rect.fromLTWH(width - 125, sealY + 6, 118, 54),
      paid ? 'PAID' : 'PARTLY PAID',
      paid ? billDate(b.payments.first.paidOn) : 'Due Tk ${taka(b.outstanding)}',
      paid,
    );
  }

  // Signatures at the bottom of the last page, blank above the line to sign by hand.
  final sy = pageHeight - 58;
  if (y > sy - signRoom) {
    page = doc.pages.add();
  }
  final col = width / 2 - 20;
  final pen = PdfPen(PdfColor(0, 0, 0), width: 0.7);
  final g = page.graphics;
  void block(double x, List<(String, PdfFont)> lines) {
    g.drawLine(pen, Offset(x, sy), Offset(x + col, sy));
    var ly = sy + 3;
    for (final (s, f) in lines) {
      g.drawString(s, f, brush: black, bounds: Rect.fromLTWH(x, ly, col, 12));
      ly += 12;
    }
  }

  block(0, [('Customer Signature & Name', bold), ('Mobile : ', body)]);
  block(width - col, [
    ('For ${co.companyName}', bold),
    ('Authorised Signature', body),
    ('${co.signatoryName}, ${co.signatoryTitle}', body),
    ('Cell: ${co.signatoryPhone}', body),
  ]);

  final bytes = await doc.save();
  doc.dispose();
  return addLetterhead(bytes, letterhead);
}

/// A rubber-stamp style seal: [top] large, [bottom] small, tilted.
/// Green when [paid], else blue.
void drawSeal(PdfGraphics g, Rect r, String top, String bottom, bool paid) {
  final color = paid ? PdfColor(0, 140, 70) : PdfColor(20, 90, 200);
  final pen = PdfPen(color, width: 1.6);
  final brush = PdfSolidBrush(color);
  final big = PdfStandardFont(PdfFontFamily.helvetica, top.length > 5 ? 14 : 20, style: PdfFontStyle.bold);
  final small = PdfStandardFont(PdfFontFamily.helvetica, 8, style: PdfFontStyle.bold);
  final center = PdfStringFormat(alignment: PdfTextAlignment.center, lineAlignment: PdfVerticalAlignment.middle);
  g.save();
  g.setTransparency(0.85);
  g.translateTransform(r.center.dx, r.center.dy);
  g.rotateTransform(-12);
  final box = Rect.fromCenter(center: Offset.zero, width: r.width, height: r.height);
  g.drawRectangle(pen: pen, bounds: box);
  g.drawRectangle(pen: PdfPen(color, width: 0.6), bounds: box.deflate(3));
  g.drawString(top, big, brush: brush, bounds: Rect.fromLTWH(box.left, box.top + 4, box.width, box.height * 0.6), format: center);
  g.drawString(bottom, small, brush: brush,
      bounds: Rect.fromLTWH(box.left, box.top + box.height * 0.6, box.width, box.height * 0.35), format: center,);
  g.restore();
}

String _pct(double p) => '${p == p.roundToDouble() ? p.toInt() : p}%';
