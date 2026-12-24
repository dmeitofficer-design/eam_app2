import 'dart:convert';
import 'dart:typed_data';

import 'package:eam_platform/features/bills/data/bill_pdf.dart';
import 'package:eam_platform/features/bills/data/letterhead.dart';
import 'package:eam_platform/features/challans/data/challan_pdf.dart';
import 'package:eam_platform/features/challans/data/models/delivery_challan.dart';
import 'package:eam_platform/features/bills/data/models/bill.dart';
import 'package:eam_platform/features/bills/data/models/company_settings.dart';
import 'package:eam_platform/features/bills/data/receipt_pdf.dart';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';
import 'package:image/image.dart' as img;
import 'package:eam_platform/features/bills/data/repositories/bills_repository.dart';

Bill _unops({double vat = 0, int discount = 0, int service = 0, bool aitOnFirst = false}) => Bill(
      billNo: 'INV0001',
      date: DateTime(2026, 12, 8),
      clientName: 'United Nations Office for Project Services (UNOPS)',
      clientAddress: 'Marmorvej 51, 2100 Copenhagen, Denmark',
      poRef: 'PO: 3262473 (25 Nov 2026)',
      vatPercent: vat,
      discount: discount,
      serviceCharge: service,
      items: [
        BillItem(
          challanNo: 'CN0001',
          description: 'X-Ray Film, Size 11"x14"',
          details: 'Medical X-ray film (Article: 42201810)',
          brand: 'Huqiu Imaging (Suzhou) Co., Ltd',
          model: 'HQ-KX 410A/F',
          origin: 'China',
          qty: 46000,
          unitPrice: 11800,
          ait: aitOnFirst,
        ),
        const BillItem(challanNo: 'CN0002', description: 'X-Ray Film, Size 08"x10"', qty: 1600, unitPrice: 9200),
      ],
    );

void main() {
  test('the UNOPS sample adds up and reads out like the paper bill', () {
    final b = _unops();
    expect(taka(b.items.first.amount), '54,28,000.00');
    expect(taka(b.items.last.amount), '1,47,200.00');
    expect(taka(b.net), '55,75,200.00');
    expect(takaInWords(b.net), 'TAKA: FIFTY-FIVE LAKH SEVENTY-FIVE THOUSAND TWO HUNDRED ONLY.');
    expect(b.items.first.printedQty, '46,000 Pcs');
    expect(b.items.first.printedLines, [
      'X-Ray Film, Size 11"x14"',
      'Medical X-ray film (Article: 42201810)',
      'Manufacturer: Huqiu Imaging (Suzhou) Co., Ltd',
      'Model: HQ-KX 410A/F  |  Origin: China',
    ]);
    expect(b.printedRefs, ['PO: 3262473 (25 Nov 2026)', 'Challan: CN0001, CN0002']);
  });

  test('discount, charges, VAT and AIT match save_bill()', () {
    // Same numbers as the database check: (708000 - 1000 + 500) x 1.05.
    final b = Bill(
      date: DateTime(2026, 12, 14),
      clientName: 'A',
      clientAddress: 'A',
      vatPercent: 5,
      discount: 100000,
      serviceCharge: 50000,
      items: const [BillItem(description: 'F', qty: 6000, unitPrice: 11800)],
    );
    expect(b.net, 74287500);
    final withAit = _unops(aitOnFirst: true);
    expect(withAit.ait, percentOf(542800000, 7));
    expect(withAit.net, 557520000 - 37996000);
    expect(percentOf(1005, 7.5), 75); // 75.375 paisa rounds down
    expect(percentOf(1010, 5), 51); // 50.5 rounds up
  });

  test('amounts in words', () {
    expect(takaInWords(0), 'TAKA: ZERO ONLY.');
    expect(takaInWords(100), 'TAKA: ONE ONLY.');
    expect(takaInWords(1234567850), 'TAKA: ONE CRORE TWENTY-THREE LAKH FORTY-FIVE THOUSAND SIX HUNDRED SEVENTY-EIGHT AND FIFTY PAISA ONLY.');
    expect(takaInWords(11500000000), 'TAKA: ELEVEN CRORE FIFTY LAKH ONLY.');
    expect(takaInWords(115000000000), 'TAKA: ONE HUNDRED FIFTEEN CRORE ONLY.');
    expect(takaInWords(1100), 'TAKA: ELEVEN ONLY.');
  });

  test('payload round-trips through the row shape', () {
    final b = _unops(vat: 7.5, discount: 12345);
    final p = b.toPayload();
    expect(p['discount'], 123.45);
    expect(((p['items'] as List).first as Map)['unit_price'], 118.0);
    final back = Bill.fromJson({
      ...p,
      'id': 'x',
      'bill_no': 'INV0001',
      'bill_items': [for (final (n, i) in (p['items'] as List).indexed) {...i as Map<String, dynamic>, 'line_no': n + 1}],
    });
    expect(back.discount, 12345);
    expect(back.items.first.unitPrice, 11800);
    expect(back.net, b.net);
  });

  test('the PDF prints the bill', () async {
    final pdf = PdfDocument(inputBytes: await buildBillPdf(_unops(vat: 5, aitOnFirst: true)));
    final text = PdfTextExtractor(pdf).extractText();
    pdf.dispose();
    for (final s in [
      'BILL', 'INV0001', 'Challan: CN0001, CN0002', 'PO: 3262473', '54,28,000.00', '46,000 Pcs',
      'Model: HQ-KX 410A/F', 'Add VAT 5%', 'Less AIT/AT 7%', 'Net Payable Amount', 'TAKA:',
      'Bank Details for Payment:', 'Authorised Signature', 'ACCOUNTS',
    ]) {
      expect(text, contains(s));
    }
  });

  test('the PDF prints the bill\'s own copy of the company details first', () async {
    Future<String> text(Bill b, {CompanySettings? now}) async {
      final pdf = PdfDocument(inputBytes: await buildBillPdf(b, settings: now));
      final t = PdfTextExtractor(pdf).extractText();
      pdf.dispose();
      return t;
    }

    const today = CompanySettings(bankAccountNo: '999', signatoryName: 'Today Person');
    final saved = Bill.fromJson({
      ..._unops().toPayload(),
      'id': 'x',
      'bill_no': 'INV0009',
      'company': {'bank_account_no': '111', 'signatory_name': 'Then Person', 'bank_name': ''},
    });
    final old = await text(saved, now: today);
    expect(old, contains('111'));
    expect(old, contains('Then Person'));
    expect(old, contains('The City Bank PLC.')); // blank in the copy -> default
    final draft = await text(_unops(), now: today);
    expect(draft, contains('999'));
    expect(draft, contains('Today Person'));
  });

  test('payments: paid, owed and status', () {
    final row = {
      ..._unops().toPayload(),
      'id': 'x',
      'bill_no': 'INV0001',
      'approval_status': 'approved',
      'bill_items': [for (final (n, i) in (_unops().toPayload()['items'] as List).indexed) {...i as Map<String, dynamic>, 'line_no': n + 1}],
    };
    final unpaid = Bill.fromJson(row);
    expect(unpaid.payStatus, PayStatus.unpaid);
    expect(unpaid.isOwed, isTrue);
    final partly = Bill.fromJson({
      ...row,
      'bill_payments': [
        {'paid_on': '2026-12-10', 'amount': 1000000.5, 'method': 'Cheque', 'reference': 'CHQ 1'},
        {'paid_on': '2026-12-12', 'amount': '75200', 'method': 'Cash'},
      ],
    });
    expect(partly.paid, 107520050);
    expect(partly.outstanding, 557520000 - 107520050);
    expect(partly.payStatus, PayStatus.partly);
    expect(partly.payments.first.method, 'Cash'); // newest first
    final paid = Bill.fromJson({
      ...row,
      'bill_payments': [{'paid_on': '2026-12-10', 'amount': 5575200, 'method': 'Bank transfer'}],
    });
    expect(paid.payStatus, PayStatus.paid);
    expect(paid.isOwed, isFalse);
    expect(Bill.fromJson({...row, 'approval_status': 'pending'}).isOwed, isFalse);
    expect(
      BillPayment(paidOn: DateTime(2026, 12, 1), amount: 12345, method: 'Cash', reference: ' ').toPayload(),
      {'paid_on': '2026-12-01', 'amount': 123.45, 'method': 'Cash', 'reference': null, 'note': null, 'bank_account': null},
    );
  });

  test('a letterhead goes behind every page and keeps the text', () async {
    // 1x1 PNG.
    final png = Uint8List.fromList(
      base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=='),
    );
    final long = Bill(
      billNo: 'INV0002',
      date: DateTime(2026, 12, 8),
      clientName: 'A',
      clientAddress: 'B',
      items: [for (var i = 0; i < 30; i++) BillItem(description: 'Item $i', details: 'x\ny', qty: 1, unitPrice: 100)],
    );
    Future<(int, String, String)> pages(Letterhead? lh) async {
      final bytes = await buildBillPdf(long, letterhead: lh);
      final pdf = PdfDocument(inputBytes: bytes);
      final r = (pdf.pages.count, PdfTextExtractor(pdf).extractText(), latin1.decode(bytes));
      pdf.dispose();
      return r;
    }

    final plain = await pages(null);
    final on = await pages(Letterhead(image: png, topMm: 60, bottomMm: 40));
    expect(on.$1, greaterThan(plain.$1)); // less room per page
    expect(on.$2, contains('Net Payable Amount'));
    expect(on.$3, contains('/Image'));
    expect(plain.$3, isNot(contains('/Image')));
    // No picture: the same header and footer room, left blank.
    final blank = await pages(const Letterhead(topMm: 60, bottomMm: 40));
    expect(blank.$1, on.$1);
    expect(blank.$3, isNot(contains('/Image')));
    final challan = await buildChallanPdf(
      DeliveryChallan(date: DateTime(2026), clientName: 'A', clientAddress: 'B', deliveryAddress: 'C'),
      letterhead: Letterhead(image: png, topMm: 40, bottomMm: 25),
    );
    expect(latin1.decode(challan), contains('/Image'));
  });

  test('payment method, PAID seal and money receipts', () async {
    Future<String> text(Uint8List bytes) async {
      final pdf = PdfDocument(inputBytes: bytes);
      final t = PdfTextExtractor(pdf).extractText();
      pdf.dispose();
      return t;
    }

    final row = {
      ..._unops().toPayload(),
      'id': 'x',
      'bill_no': 'INV0001',
      'approval_status': 'approved',
      'bill_items': [for (final (n, i) in (_unops().toPayload()['items'] as List).indexed) {...i as Map<String, dynamic>, 'line_no': n + 1}],
      'bill_payments': [
        {'paid_on': '2026-12-10', 'amount': 1000000, 'method': 'Cheque', 'reference': 'CHQ 1'},
        {'paid_on': '2026-12-12', 'amount': 75200, 'method': 'Cash'},
      ],
    };
    expect(Bill.fromJson(row).payMethod, 'Bank'); // rows from before 032
    final cheque = Bill.fromJson({...row, 'payment_method': 'Cheque'});
    expect(cheque.toPayload()['payment_method'], 'Cheque');
    final chequePdf = await buildBillPdf(cheque);
    final t = await text(chequePdf);
    expect(t, contains('Payment by Cheque:'));
    expect(t, isNot(contains('Bank Details for Payment:')));
    expect(t, contains('PARTLY PAID'));
    expect(await text(await buildBillPdf(Bill.fromJson({...row, 'payment_method': 'Cash'}))), contains('Payment in Cash:'));
    final unpaid = await text(await buildBillPdf(Bill.fromJson({...row, 'bill_payments': []})));
    expect(unpaid, isNot(contains('PAID')));

    // Receipts: R1 is the oldest payment.
    final first = cheque.payments.last;
    expect(receiptNo(cheque, first), 'INV0001-R1');
    expect(receiptNo(cheque, cheque.payments.first), 'INV0001-R2');
    expect(paidUpTo(cheque, first), 100000000);
    expect(paidUpTo(cheque, cheque.payments.first), 107520000);
    final receipt = await buildReceiptPdf(cheque, first);
    final r = await text(receipt);
    for (final s in ['MONEY RECEIPT', 'INV0001-R1', 'Tk 10,00,000.00', 'Cheque, CHQ 1', 'PARTLY PAID', 'TAKA: TEN LAKH ONLY.']) {
      expect(r, contains(s));
    }
    final out = const String.fromEnvironment('OUT');
    if (out.isNotEmpty) {
      File('$out/bill_cheque.pdf').writeAsBytesSync(chequePdf);
      File('$out/receipt.pdf').writeAsBytesSync(receipt);
      final full = Bill.fromJson({...row, 'bill_payments': [{'paid_on': '2026-12-10', 'amount': 5575200, 'method': 'Bank transfer'}]});
      File('$out/bill_paid.pdf').writeAsBytesSync(await buildBillPdf(full));
    }
  });

  test('letterheads become JPEGs on white', () {
    final clear = img.Image(width: 4, height: 4, numChannels: 4); // all see-through
    final jpg = asJpeg(img.encodePng(clear));
    expect(jpg.sublist(0, 2), [0xFF, 0xD8]);
    final px = img.decodeJpg(jpg)!.getPixel(1, 1);
    expect(px.r, greaterThan(240)); // white, not black
    expect(identical(asJpeg(jpg), jpg), isTrue);
  });
}
