// lib/features/bills/data/receipt_pdf.dart
//
// A money receipt for one payment on a bill: who paid, how much, how,
// against which bill, what is left, and a PAID / PARTLY PAID seal. Also the
// receipt for an advance or old due payment, which has no bill.

import 'dart:typed_data';
import 'dart:ui';

import 'package:syncfusion_flutter_pdf/pdf.dart';
import '../../ledger/data/client_ledger.dart';
import 'bill_pdf.dart';
import 'letterhead.dart';
import 'models/bill.dart';
import 'models/company_settings.dart';

/// The stored number; "INV0005-R2" (its place among the bill's payments) on
/// a copy saved before receipts were numbered.
String receiptNo(Bill b, BillPayment p) =>
    p.receiptNo ?? '${b.billNo}-R${b.payments.length - b.payments.indexOf(p)}';

/// Paid up to and including [p] (payments are newest first).
int paidUpTo(Bill b, BillPayment p) =>
    b.payments.sublist(b.payments.indexOf(p)).fold(0, (s, x) => s + x.amount);

Future<Uint8List> buildReceiptPdf(Bill b, BillPayment p, {CompanySettings? settings, Letterhead? letterhead}) {
  final upTo = paidUpTo(b, p);
  final left = b.net - upTo;
  return _receipt(
    [
      ('Receipt No', receiptNo(b, p)),
      ('Date', billDate(p.paidOn)),
      ('Received from', b.clientName),
      ('Address', b.clientAddress.trim()),
      ('Against bill', '${b.billNo}, dated ${billDate(b.date)}'),
      ('Amount', 'Tk ${taka(p.amount)}'),
      ('In words', takaInWords(p.amount)),
      ('Paid by', [p.method, if ((p.reference ?? '').isNotEmpty) p.reference!].join(', ')),
      if (p.bankAccount != null) ('Received in', p.bankAccount!.label),
      if ((p.note ?? '').isNotEmpty) ('Note', p.note!),
    ],
    sums: [('Bill amount', b.net), ('Paid to date', upTo), ('Balance', left)],
    left: left,
    receivedBy: p.createdByName,
    co: b.company ?? settings ?? CompanySettings.fallback,
    letterhead: letterhead,
  );
}

/// For an advance, or a payment of the old due.
Future<Uint8List> buildLedgerReceiptPdf(
  LedgerEntry e, {
  required String clientName,
  required String clientAddress,
  required CompanySettings settings,
  Letterhead? letterhead,
}) =>
    _receipt(
      [
        ('Receipt No', e.receiptNo!),
        ('Date', billDate(e.date)),
        ('Received from', clientName),
        ('Address', clientAddress.trim()),
        ('Against', e.kind == LedgerKind.advance ? ['Advance', e.linkText ?? e.itemsText].whereType<String>().join(', ') : 'Previous due'),
        ('Amount', 'Tk ${taka(e.amount)}'),
        ('In words', takaInWords(e.amount)),
        ('Paid by', [e.method!, if (e.reference != null) e.reference!].join(', ')),
        if (e.bankAccount != null) ('Received in', e.bankAccount!.label),
        if (e.note != null) ('Note', e.note!),
      ],
      receivedBy: e.createdByName,
      co: settings,
      letterhead: letterhead,
    );

/// [sums] and the seal (from what is [left]) only for a bill's receipt.
Future<Uint8List> _receipt(
  List<(String, String)> rows, {
  List<(String, int)> sums = const [],
  int left = 0,
  required String? receivedBy,
  required CompanySettings co,
  Letterhead? letterhead,
}) async {
  final doc = PdfDocument();
  setUpPage(doc, letterhead);
  final page = doc.pages.add();
  final width = page.getClientSize().width;
  final g = page.graphics;

  final body = PdfStandardFont(PdfFontFamily.helvetica, 10);
  final bold = PdfStandardFont(PdfFontFamily.helvetica, 10, style: PdfFontStyle.bold);
  final title = PdfStandardFont(PdfFontFamily.helvetica, 16, style: PdfFontStyle.bold);
  final black = PdfSolidBrush(PdfColor(0, 0, 0));
  final pad = PdfPaddings(left: 5, right: 5, top: 4, bottom: 4);

  var y = 0.0;
  g.drawString('MONEY RECEIPT', title,
      brush: black,
      bounds: Rect.fromLTWH(0, y, width, 22),
      format: PdfStringFormat(alignment: PdfTextAlignment.center),);
  y += 30;

  final grid = PdfGrid()..columns.add(count: 2);
  grid.columns[0].width = 110;
  for (final (k, v) in rows) {
    final r = grid.rows.add();
    r.cells[0]
      ..value = k
      ..style = PdfGridCellStyle(font: bold, cellPadding: pad);
    r.cells[1]
      ..value = v
      ..style = PdfGridCellStyle(font: k == 'Amount' ? bold : body, cellPadding: pad);
  }
  y = grid.draw(page: page, bounds: Rect.fromLTWH(0, y, width, 0))!.bounds.bottom + 14;

  if (sums.isNotEmpty) {
    final sumGrid = PdfGrid()..columns.add(count: 2);
    sumGrid.columns[0].width = width * 0.55 - 110;
    sumGrid.columns[1].width = 110;
    for (final (k, v) in sums) {
      final r = sumGrid.rows.add();
      r.cells[0]
        ..value = k
        ..style = PdfGridCellStyle(font: k == 'Balance' ? bold : body, cellPadding: pad);
      r.cells[1]
        ..value = taka(v)
        ..style = PdfGridCellStyle(
          font: k == 'Balance' ? bold : body,
          cellPadding: pad,
          format: PdfStringFormat(alignment: PdfTextAlignment.right),
        );
    }
    final sumsTop = y;
    y = sumGrid.draw(page: page, bounds: Rect.fromLTWH(width * 0.45, y, width * 0.55, 0))!.bounds.bottom;

    drawSeal(g, Rect.fromLTWH(20, sumsTop + 4, 130, 58), left <= 0 ? 'PAID' : 'PARTLY PAID',
        left <= 0 ? 'IN FULL' : 'Due Tk ${taka(left)}', left <= 0,);
  }

  // Signatures, blank above the lines to sign by hand.
  final sy = y + 30 + signRoom;
  final col = width / 2 - 20;
  final pen = PdfPen(PdfColor(0, 0, 0), width: 0.7);
  void block(double x, List<(String, PdfFont)> lines) {
    g.drawLine(pen, Offset(x, sy), Offset(x + col, sy));
    var ly = sy + 3;
    for (final (s, f) in lines) {
      g.drawString(s, f, brush: black, bounds: Rect.fromLTWH(x, ly, col, 13));
      ly += 13;
    }
  }

  block(0, [('Customer Signature', bold)]);
  block(width - col, [
    ('For ${co.companyName}', bold),
    ('Received by${receivedBy == null ? '' : ': $receivedBy'}', body),
  ]);

  final bytes = await doc.save();
  doc.dispose();
  return addLetterhead(bytes, letterhead);
}
