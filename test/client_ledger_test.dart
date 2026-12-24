import 'dart:typed_data';

import 'package:eam_platform/features/approvals/data/models/approval_status.dart';
import 'package:eam_platform/features/bills/data/models/bill.dart';
import 'package:eam_platform/features/bills/data/models/company_settings.dart';
import 'package:eam_platform/features/bills/data/receipt_pdf.dart';
import 'package:eam_platform/features/clients/data/models/hospital_client.dart';
import 'package:eam_platform/features/ledger/data/client_ledger.dart';
import 'package:eam_platform/features/ledger/data/statement_pdf.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

LedgerEntry _e(String id, LedgerKind kind, int day, int amount, {String? source, String? no, String? challan}) => LedgerEntry(
      id: id,
      kind: kind,
      date: DateTime(2026, 12, day),
      amount: amount,
      method: kind == LedgerKind.openingDue ? null : (source != null && kind == LedgerKind.duePayment ? 'Advance' : 'Cash'),
      sourceId: source,
      receiptNo: no,
      reference: source == null ? null : 'MR0001',
      link: challan == null ? null : AdvanceLink.challan,
      linkNo: challan == null ? null : 'CN0009',
      challanId: challan,
    );

BillPayment _pay(int day, int amount, {String? advance}) => BillPayment(
      paidOn: DateTime(2026, 12, day),
      amount: amount,
      method: advance == null ? 'Cash' : 'Advance',
      reference: advance == null ? null : 'MR0001',
      advanceId: advance,
    );

Bill _bill(
  String no,
  int day,
  int amount, {
  List<BillPayment> payments = const [],
  BillStatus status = BillStatus.active,
  ApprovalStatus approval = ApprovalStatus.approved,
  String? challan,
}) =>
    Bill(
      id: no,
      billNo: no,
      date: DateTime(2026, 12, day),
      clientName: 'A',
      clientAddress: 'A',
      items: [BillItem(description: 'X', qty: 1, unitPrice: amount, challanId: challan)],
      payments: payments,
      status: status,
      approvalStatus: approval,
    );

final _client = HospitalClient(
  id: 'c',
  clientCode: 'CS0001',
  name: 'Jhilmil Hospital',
  address: 'Keraniganj',
  district: 'Dhaka',
  genre: 'General',
  division: DivisionType.dhaka,
  facilityType: FacilityType.hospital,
  contactPersonName: 'X',
  contactPersonDesignation: 'Y',
  contactPersonPhone: '0',
  createdAt: DateTime(2026),
);

String _text(Uint8List pdf) {
  final doc = PdfDocument(inputBytes: pdf);
  final text = PdfTextExtractor(doc).extractText();
  doc.dispose();
  return text;
}

void main() {
  // Owed 5,000 before; 2,000 paid. Advance 10,000: 6,000 on a bill of 8,000,
  // 1,000 on the old due, 500 refunded. 1,500 cash on the bill.
  final entries = [
    _e('o', LedgerKind.openingDue, 1, 500000),
    _e('d', LedgerKind.duePayment, 2, 200000, no: 'MR0002'),
    _e('a', LedgerKind.advance, 3, 1000000, no: 'MR0001'),
    _e('x', LedgerKind.duePayment, 6, 100000, source: 'a'),
    _e('r', LedgerKind.refund, 7, 50000, source: 'a'),
  ];
  final bills = [
    _bill('INV0001', 5, 800000, payments: [_pay(6, 150000), _pay(5, 600000, advance: 'a')]),
    _bill('INV0002', 5, 999900, approval: ApprovalStatus.pending),
    _bill('INV0003', 5, 999900, status: BillStatus.voided),
  ];

  test('an advance is counted once: totals and the running balance agree', () {
    final l = ClientLedger(entries, bills);
    expect(l.oldDueLeft, 200000);
    expect(l.billsOwed, 50000);
    expect(l.unusedAdvance, 250000);
    expect(l.balance, 0);
    expect(l.rows.map((r) => r.balance), [
      500000, 300000, -700000, // opening due, paid, advance
      100000, 100000, // bill, advance used on it
      -50000, -50000, // cash, advance used on the old due
      0, // refund
    ]);
    expect(l.rows.where((r) => r.debit == 0 && r.credit == 0), hasLength(2));
  });

  test('only approved bills that are not void are in the ledger', () {
    expect(ClientLedger(const [], bills).rows.where((r) => r.title.startsWith('Bill ')).map((r) => r.title), ['Bill INV0001']);
  });

  test('removing the bill payment gives the advance back', () {
    final l = ClientLedger(entries, [_bill('INV0001', 5, 800000)]);
    expect(l.unusedAdvance, 850000);
    expect(l.billsOwed, 800000);
    expect(l.rows.last.balance, l.balance);
  });

  test('money received counts an advance the day it came, not when used', () {
    expect(receivedIn(DateTime(2026, 12, 20), entries, bills), 200000 + 1000000 + 150000);
    expect(receivedIn(DateTime(2027), entries, bills), 0);
  });

  test('advances for the bill\'s own challan are offered first, used ones not at all', () {
    final l = ClientLedger([
      _e('old', LedgerKind.advance, 1, 100, no: 'MR0001'),
      _e('mine', LedgerKind.advance, 2, 100, no: 'MR0002', challan: 'ch'),
      _e('gone', LedgerKind.advance, 1, 100, no: 'MR0003'),
      _e('back', LedgerKind.refund, 2, 100, source: 'gone'),
    ], const [],);
    expect(l.usableAdvances(_bill('INV0001', 5, 100, challan: 'ch')).map((e) => e.id), ['mine', 'old']);
    // A hand-typed line has no challan; it must not match advances without one.
    expect(l.usableAdvances(_bill('INV0001', 5, 100)).map((e) => e.id), ['old', 'mine']);
  });

  test('entries round-trip through the row shape', () {
    final p = _e('a', LedgerKind.advance, 3, 1050, challan: 'ch').toPayload();
    expect(p['amount'], 10.5);
    expect(p['entry_date'], '2026-12-03');
    final back = LedgerEntry.fromJson({...p, 'id': 'a', 'receipt_no': 'MR0001'});
    expect(back.amount, 1050);
    expect(back.linkText, 'Challan CN0009');
  });

  test('the statement prints every line and the closing balance', () async {
    final l = ClientLedger([_e('o', LedgerKind.openingDue, 1, 500000)], bills);
    final text = _text(await buildStatementPdf(_client, l, settings: CompanySettings.fallback));
    for (final s in ['STATEMENT OF ACCOUNT', '(CS0001)', 'Opening due', 'Bill INV0001', '5,500.00 Dr', 'Balance due from client']) {
      expect(text, contains(s));
    }
  });

  test('a long statement runs over several pages', () async {
    final l = ClientLedger([for (var i = 0; i < 120; i++) _e('$i', LedgerKind.openingDue, 1, 100)], const []);
    final doc = PdfDocument(inputBytes: await buildStatementPdf(_client, l, settings: CompanySettings.fallback));
    expect(doc.pages.count, greaterThan(2));
    expect(PdfTextExtractor(doc).extractText(startPageIndex: doc.pages.count - 1), contains('Balance due from client'));
    doc.dispose();
  });

  test('an advance gets a money receipt with no bill figures', () async {
    final text = _text(await buildLedgerReceiptPdf(
      _e('a', LedgerKind.advance, 3, 1000000, no: 'MR0001', challan: 'ch'),
      clientName: _client.name,
      clientAddress: _client.address,
      settings: CompanySettings.fallback,
    ),);
    for (final s in ['MONEY RECEIPT', 'MR0001', 'Advance, Challan CN0009', '10,000.00']) {
      expect(text, contains(s));
    }
    expect(text, isNot(contains('Balance')));
    expect(text, isNot(contains('PAID')));
  });
}
