// lib/features/ledger/data/statement_pdf.dart
//
// A client's ledger to print or send: every line with the running balance.

import 'dart:typed_data';
import 'dart:ui';

import 'package:syncfusion_flutter_pdf/pdf.dart';
import '../../bills/data/letterhead.dart';
import '../../bills/data/models/bill.dart';
import '../../bills/data/models/company_settings.dart';
import '../../clients/data/models/hospital_client.dart';
import 'client_ledger.dart';

/// "500.00 Dr": the client owes it. "500.00 Cr": we hold it.
String _drCr(int balance) => balance == 0 ? '0.00' : '${taka(balance.abs())} ${balance > 0 ? 'Dr' : 'Cr'}';

Future<Uint8List> buildStatementPdf(
  HospitalClient c,
  ClientLedger ledger, {
  required CompanySettings settings,
  Letterhead? letterhead,
  DateTime? today,
}) async {
  final doc = PdfDocument();
  setUpPage(doc, letterhead);
  var page = doc.pages.add();
  final size = page.getClientSize();
  final width = size.width;

  final body = PdfStandardFont(PdfFontFamily.helvetica, 9);
  final bold = PdfStandardFont(PdfFontFamily.helvetica, 9, style: PdfFontStyle.bold);
  final title = PdfStandardFont(PdfFontFamily.helvetica, 16, style: PdfFontStyle.bold);
  final black = PdfSolidBrush(PdfColor(0, 0, 0));
  final pad = PdfPaddings(left: 4, right: 4, top: 3, bottom: 3);
  final right = PdfStringFormat(alignment: PdfTextAlignment.right);

  page.graphics.drawString('STATEMENT OF ACCOUNT', title,
      brush: black,
      bounds: Rect.fromLTWH(0, 0, width, 22),
      format: PdfStringFormat(alignment: PdfTextAlignment.center),);
  final head = PdfTextElement(
    text: [
      [c.name, if (c.clientCode.isNotEmpty) '(${c.clientCode})'].join(' '),
      c.address.trim(),
      'Date: ${billDate(today ?? DateTime.now())}',
    ].join('\n'),
    font: PdfStandardFont(PdfFontFamily.helvetica, 10),
    brush: black,
  ).draw(page: page, bounds: Rect.fromLTWH(0, 30, width, 0))!;

  final grid = PdfGrid()..columns.add(count: 5);
  for (final (i, w) in const [(0, 64.0), (2, 84.0), (3, 84.0), (4, 96.0)]) {
    grid.columns[i].width = w;
  }
  grid.columns[1].width = width - 64 - 84 - 84 - 96;
  grid.repeatHeader = true;
  void fill(PdfGridRow row, List<String> cells, PdfFont font) {
    for (final (i, text) in cells.indexed) {
      row.cells[i]
        ..value = text
        ..style = PdfGridCellStyle(font: font, cellPadding: pad, format: i > 1 ? right : null);
    }
  }

  fill(grid.headers.add(1)[0], ['Date', 'Details', 'Billed / due', 'Received', 'Balance'], bold);
  final rows = ledger.rows;
  String cell(int v) => v == 0 ? '' : taka(v);
  for (final r in rows) {
    fill(
      grid.rows.add(),
      [
        billDate(r.date),
        [r.title, if (r.detail.isNotEmpty) r.detail].join('\n'),
        cell(r.debit),
        cell(r.credit),
        _drCr(r.balance),
      ],
      body,
    );
  }
  fill(
    grid.rows.add(),
    [
      '',
      'Total',
      taka(rows.fold(0, (s, r) => s + r.debit)),
      taka(rows.fold(0, (s, r) => s + r.credit)),
      _drCr(ledger.balance),
    ],
    bold,
  );
  final table = grid.draw(page: page, bounds: Rect.fromLTWH(0, head.bounds.bottom + 12, width, 0))!;

  // The closing balance and signature stay together on one page.
  page = table.page;
  var y = table.bounds.bottom + 14;
  if (y + 30 + signRoom + 20 > size.height) {
    page = doc.pages.add();
    y = 0;
  }
  final g = page.graphics;
  g.drawString(
    ledger.balance > 0
        ? 'Balance due from client: Tk ${taka(ledger.balance)}\n${takaInWords(ledger.balance)}'
        : ledger.balance < 0
            ? 'Advance held for client: Tk ${taka(-ledger.balance)}\n${takaInWords(-ledger.balance)}'
            : 'Nothing is due.',
    bold,
    brush: black,
    bounds: Rect.fromLTWH(0, y, width, 30),
  );
  y += 30 + signRoom;
  g.drawLine(PdfPen(PdfColor(0, 0, 0), width: 0.7), Offset(width / 2 + 20, y), Offset(width, y));
  g.drawString('For ${settings.companyName}', bold, brush: black, bounds: Rect.fromLTWH(width / 2 + 20, y + 3, width / 2 - 20, 13));

  final bytes = await doc.save();
  doc.dispose();
  return addLetterhead(bytes, letterhead);
}
