// lib/features/ledger/data/client_ledger.dart
//
// A client's ledger (migration 033): opening due, advances, old due
// payments and refunds, put together with the client's bills and their
// payments. Money is in paisa, as on the bills.

import 'package:intl/intl.dart';
import '../../bills/data/models/bill.dart';

enum LedgerKind {
  openingDue('opening_due', 'Opening due'),
  duePayment('due_payment', 'Old due payment'),
  advance('advance', 'Advance'),
  refund('refund', 'Advance refund');

  const LedgerKind(this.value, this.label);
  final String value;
  final String label;
}

/// What an advance is for. Job orders and quotations are typed numbers:
/// the app has no records of them yet.
enum AdvanceLink {
  challan('challan', 'Challan'),
  jobOrder('job_order', 'Job order'),
  quotation('quotation', 'Quotation');

  const AdvanceLink(this.value, this.label);
  final String value;
  final String label;
}

String? _blank(String? s) => (s == null || s.trim().isEmpty) ? null : s.trim();

class LedgerEntry {
  const LedgerEntry({
    this.id,
    required this.kind,
    required this.date,
    required this.amount,
    this.method,
    this.reference,
    this.note,
    this.link,
    this.linkNo,
    this.challanId,
    this.sourceId,
    this.receiptNo,
    this.createdBy,
    this.createdByName,
  });

  final String? id;
  final LedgerKind kind;
  final DateTime date;

  /// Paisa.
  final int amount;
  final String? method;
  final String? reference;
  final String? note;
  final AdvanceLink? link;
  final String? linkNo;
  final String? challanId;

  /// The advance this takes from: refunds, and old due paid from an advance.
  final String? sourceId;

  /// MR0001, on money received.
  final String? receiptNo;
  final String? createdBy;
  final String? createdByName;

  /// "Challan CN0004"; null when the advance is for nothing yet.
  String? get linkText => link == null ? null : '${link!.label} $linkNo';

  factory LedgerEntry.fromJson(Map<String, dynamic> j) => LedgerEntry(
        id: j['id'] as String,
        kind: LedgerKind.values.firstWhere((k) => k.value == j['kind']),
        date: DateTime.parse(j['entry_date'] as String),
        amount: (num.parse('${j['amount']}') * 100).round(),
        method: j['method'] as String?,
        reference: j['reference'] as String?,
        note: j['note'] as String?,
        link: AdvanceLink.values.where((l) => l.value == j['link_kind']).firstOrNull,
        linkNo: j['link_no'] as String?,
        challanId: j['challan_id'] as String?,
        sourceId: j['source_id'] as String?,
        receiptNo: j['receipt_no'] as String?,
        createdBy: j['created_by'] as String?,
        createdByName: j['created_by_name'] as String?,
      );

  /// What add_client_ledger() takes.
  Map<String, dynamic> toPayload() => {
        'kind': kind.value,
        'entry_date': DateFormat('yyyy-MM-dd').format(date),
        'amount': amount / 100,
        'method': method,
        'reference': _blank(reference),
        'note': _blank(note),
        'link_kind': link?.value,
        'link_no': _blank(linkNo),
        'challan_id': challanId,
        'source_id': sourceId,
      };
}

/// One printed line. [debit] adds to what the client owes, [credit] takes
/// from it; both are 0 when an advance is only being used, because the
/// money was already credited the day it came in.
class LedgerRow {
  const LedgerRow({
    required this.date,
    required this.title,
    this.detail = '',
    this.debit = 0,
    this.credit = 0,
    this.balance = 0,
    this.entry,
    this.bill,
  });
  final DateTime date;
  final String title;
  final String detail;
  final int debit;
  final int credit;

  /// After this line: above 0 the client owes us, below 0 we hold money.
  final int balance;
  final LedgerEntry? entry;
  final Bill? bill;
}

/// Totals over any set of entries and bills: one client's, or everyone's.
class ClientLedger {
  ClientLedger(this.entries, List<Bill> bills) : bills = [for (final b in bills) if (b.canSavePdf) b];

  final List<LedgerEntry> entries;

  /// Only approved bills that aren't void: the ones that are owed.
  final List<Bill> bills;

  /// Paisa taken from each advance, by its id.
  late final Map<String, int> _used = () {
    final used = <String, int>{};
    void take(String? id, int amount) {
      if (id != null) used[id] = (used[id] ?? 0) + amount;
    }

    for (final e in entries) {
      take(e.sourceId, e.amount);
    }
    for (final b in bills) {
      for (final p in b.payments) {
        take(p.advanceId, p.amount);
      }
    }
    return used;
  }();

  int unusedOf(LedgerEntry advance) => advance.amount - (_used[advance.id] ?? 0);

  int _sum(LedgerKind k) => entries.where((e) => e.kind == k).fold(0, (s, e) => s + e.amount);

  int get oldDueLeft => _sum(LedgerKind.openingDue) - _sum(LedgerKind.duePayment);
  int get billsOwed => bills.fold(0, (s, b) => s + b.outstanding);
  int get unusedAdvance => entries.where((e) => e.kind == LedgerKind.advance).fold(0, (s, e) => s + unusedOf(e));

  /// Above 0 the client owes us, below 0 we hold their advance.
  int get balance => oldDueLeft + billsOwed - unusedAdvance;

  /// Advances with money left, oldest first; those for a challan on [bill] lead.
  List<LedgerEntry> usableAdvances([Bill? bill]) {
    final onBill = {for (final i in bill?.items ?? const <BillItem>[]) i.challanId}..remove(null);
    final open = [for (final e in entries) if (e.kind == LedgerKind.advance && unusedOf(e) > 0) e]
      ..sort((a, b) => a.date.compareTo(b.date));
    bool matches(LedgerEntry e) => onBill.contains(e.challanId);
    return [...open.where(matches), ...open.where((e) => !matches(e))];
  }

  /// Every line, oldest first, with the running balance.
  List<LedgerRow> get rows {
    final byId = {for (final e in entries) e.id: e};
    String join(List<String?> parts) => parts.map(_blank).whereType<String>().join('  ·  ');
    // (order within a day, line): dues and bills, then money in, then the rest.
    final lines = <(int, LedgerRow)>[
      for (final e in entries)
        switch (e.kind) {
          LedgerKind.openingDue => (
              0,
              LedgerRow(date: e.date, title: 'Opening due', detail: join([e.reference, e.note]), debit: e.amount, entry: e)
            ),
          LedgerKind.advance => (
              2,
              LedgerRow(
                date: e.date,
                title: 'Advance ${e.receiptNo}',
                detail: join([e.linkText, e.method, e.reference, e.note]),
                credit: e.amount,
                entry: e,
              )
            ),
          LedgerKind.duePayment when e.sourceId == null => (
              2,
              LedgerRow(
                date: e.date,
                title: 'Old due payment ${e.receiptNo}',
                detail: join([e.method, e.reference, e.note]),
                credit: e.amount,
                entry: e,
              )
            ),
          LedgerKind.duePayment => (3, LedgerRow(date: e.date, title: _usedOn(e.amount, e.reference, 'the old due'), entry: e)),
          LedgerKind.refund => (
              4,
              LedgerRow(
                date: e.date,
                title: 'Refund of advance ${byId[e.sourceId]?.receiptNo ?? ''}'.trim(),
                detail: join([e.method, e.reference, e.note]),
                debit: e.amount,
                entry: e,
              )
            ),
        },
      for (final b in bills) ...[
        (1, LedgerRow(date: b.date, title: 'Bill ${b.billNo}', detail: b.challanNos.join(', '), debit: b.net, bill: b)),
        for (final p in b.payments.reversed)
          p.advanceId == null
              ? (
                  2,
                  LedgerRow(
                    date: p.paidOn,
                    title: 'Payment on ${b.billNo}',
                    detail: join([p.method, p.reference, p.note]),
                    credit: p.amount,
                    bill: b,
                  )
                )
              : (3, LedgerRow(date: p.paidOn, title: _usedOn(p.amount, p.reference, '${b.billNo}'), bill: b)),
      ],
    ];
    // List.sort may swap equal lines, so their first order decides ties.
    final order = List.generate(lines.length, (i) => i)
      ..sort((x, y) {
        final byDate = lines[x].$2.date.compareTo(lines[y].$2.date);
        if (byDate != 0) return byDate;
        final byKind = lines[x].$1.compareTo(lines[y].$1);
        return byKind != 0 ? byKind : x.compareTo(y);
      });
    var balance = 0;
    return [
      for (final i in order)
        () {
          final r = lines[i].$2;
          balance += r.debit - r.credit;
          return LedgerRow(
            date: r.date,
            title: r.title,
            detail: r.detail,
            debit: r.debit,
            credit: r.credit,
            balance: balance,
            entry: r.entry,
            bill: r.bill,
          );
        }(),
    ];
  }

  static String _usedOn(int amount, String? advanceNo, String on) => 'Tk ${taka(amount)} of advance $advanceNo used on $on';
}

/// "Client owes us Tk 500.00" / "We hold their advance, Tk 500.00" / "Settled".
String balanceText(int balance) => balance > 0
    ? 'Client owes us Tk ${taka(balance)}'
    : balance < 0
        ? 'We hold their advance, Tk ${taka(-balance)}'
        : 'Settled';

/// Money that came in during [month]: bill payments, old due payments and
/// advances. An advance counts the day it came, not again when it is used.
int receivedIn(DateTime month, List<LedgerEntry> entries, List<Bill> bills) {
  bool within(DateTime d) => d.year == month.year && d.month == month.month;
  return [
    for (final b in bills)
      for (final p in b.payments)
        if (p.advanceId == null && within(p.paidOn)) p.amount,
    for (final e in entries)
      if ((e.kind == LedgerKind.advance || e.kind == LedgerKind.duePayment) && e.sourceId == null && within(e.date)) e.amount,
  ].fold(0, (a, b) => a + b);
}
