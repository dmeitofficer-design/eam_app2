// lib/features/ledger/data/client_ledger.dart
//
// A client's ledger (migrations 033 and 036): opening due, advances, old due
// payments and refunds, put together with the client's bills and their
// payments. Only approved money is in it; what waits for a second person is
// a LedgerVoucher. Money is in paisa, as on the bills.

import 'package:intl/intl.dart';
import '../../bills/data/models/bill.dart';
import '../../bills/data/models/company_settings.dart';
import 'ledger_voucher.dart';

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
String _iso(DateTime d) => DateFormat('yyyy-MM-dd').format(d);
int _paisa(Object v) => (num.parse('$v') * 100).round();

/// A product of an old contract, or that an advance is for.
class LedgerItem {
  const LedgerItem(this.name, this.qty);
  final String name;
  final int qty;
}

/// Paid on an old contract before it was entered here.
class PriorPayment {
  const PriorPayment({required this.date, required this.amount, required this.method, this.reference, this.bankAccount});
  final DateTime date;
  final int amount;
  final String method;
  final String? reference;

  /// Ours, for a bank transfer.
  final BankAccount? bankAccount;
}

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
    this.approvedByName,
    this.items = const [],
    this.contractValue,
    this.priorPayments = const [],
    this.bankAccount,
  });

  final String? id;
  final LedgerKind kind;
  final DateTime date;

  /// Paisa. Of an opening due: what is left to pay.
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
  final String? approvedByName;

  /// Products of the old contract, or that the advance is for.
  final List<LedgerItem> items;

  /// The old contract behind an opening due: [amount] is this less
  /// [priorPayments]. Null when only the due was entered.
  final int? contractValue;
  final List<PriorPayment> priorPayments;

  /// Our account the money moved through (bank transfers).
  final BankAccount? bankAccount;

  /// "1 × Samsung HS40, 3 × X-ray film"
  String? get itemsText => items.isEmpty ? null : [for (final i in items) '${i.qty} × ${i.name}'].join(', ');

  /// "Challan CN0004"; null when the advance is for nothing yet.
  String? get linkText => link == null ? null : '${link!.label} $linkNo';

  factory LedgerEntry.fromJson(Map<String, dynamic> j) => LedgerEntry(
        id: j['id'] as String,
        kind: LedgerKind.values.firstWhere((k) => k.value == j['kind']),
        date: DateTime.parse(j['entry_date'] as String),
        amount: _paisa(j['amount'] as Object),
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
        approvedByName: j['approved_by_name'] as String?,
        items: [
          for (final i in j['items'] as List? ?? const [])
            LedgerItem((i as Map)['name'] as String, (i['qty'] as num).toInt()),
        ],
        contractValue: j['contract_value'] == null ? null : _paisa(j['contract_value'] as Object),
        priorPayments: [
          for (final p in j['prior_payments'] as List? ?? const [])
            PriorPayment(
              date: DateTime.parse((p as Map)['date'] as String),
              amount: _paisa(p['amount'] as Object),
              method: p['method'] as String? ?? 'Other',
              reference: p['reference'] as String?,
              bankAccount: p['bank_account'] == null ? null : BankAccount.fromJson(p['bank_account'] as Map<String, dynamic>),
            ),
        ],
        bankAccount: j['bank_account'] == null ? null : BankAccount.fromJson(j['bank_account'] as Map<String, dynamic>),
      );

  /// What add_client_ledger() takes.
  Map<String, dynamic> toPayload() => {
        'kind': kind.value,
        'entry_date': _iso(date),
        'amount': amount / 100,
        'method': method,
        'reference': _blank(reference),
        'note': _blank(note),
        'link_kind': link?.value,
        'link_no': _blank(linkNo),
        'challan_id': challanId,
        'source_id': sourceId,
        'items': [for (final i in items) {'name': i.name.trim(), 'qty': i.qty}],
        'contract_value': contractValue == null ? null : contractValue! / 100,
        'prior_payments': [
          for (final p in priorPayments)
            {
              'date': _iso(p.date),
              'amount': p.amount / 100,
              'method': p.method,
              'reference': _blank(p.reference),
              'bank_account': p.bankAccount?.toJson(),
            },
        ],
        'bank_account': bankAccount?.toJson(),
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
    this.payment,
    this.reversed = false,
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
  final BillPayment? payment;

  /// A reversed entry, or its reversal: nothing more can be done with it.
  final bool reversed;
}

/// Totals over any set of entries and bills: one client's, or everyone's.
class ClientLedger {
  ClientLedger(this.entries, List<Bill> bills, {this.vouchers = const []})
      : bills = [for (final b in bills) if (b.canSavePdf) b];

  final List<LedgerEntry> entries;

  /// Waiting transactions, and approved reversals. The totals leave both
  /// out; [rows] prints a reversed entry and its reversal.
  final List<LedgerVoucher> vouchers;
  List<LedgerVoucher> get waiting => [for (final v in vouchers) if (v.isPending) v];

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

  /// The lines one entry prints, each with its order within a day: dues and
  /// bills, then money in, then the rest.
  static List<(int, LedgerRow)> linesOf(LedgerEntry e, {String? advanceNo, bool reversed = false}) {
    LedgerRow row(String title, List<String?> detail, {int debit = 0, int credit = 0, DateTime? date, bool main = true}) =>
        LedgerRow(
          date: date ?? e.date,
          title: title,
          detail: _join(detail),
          debit: debit,
          credit: credit,
          entry: main ? e : null,
          reversed: reversed,
        );
    final paid = [e.method, e.reference, e.bankAccount?.label, e.note];
    final contract = ['Old contract', e.reference].whereType<String>().join(' ');
    return switch (e.kind) {
      // The whole old contract: its value, then what was paid before.
      LedgerKind.openingDue when e.contractValue != null => [
          (0, row(contract, [e.itemsText, e.note], debit: e.contractValue!)),
          for (final p in e.priorPayments)
            (
              2,
              row('Paid earlier on $contract'.replaceFirst('on Old', 'on old'), [p.method, p.bankAccount?.label, p.reference],
                  credit: p.amount, date: p.date, main: false,)
            ),
        ],
      LedgerKind.openingDue => [(0, row('Opening due', [e.reference, e.note], debit: e.amount))],
      LedgerKind.advance => [
          (2, row(['Advance', e.receiptNo].whereType<String>().join(' '), [e.linkText ?? e.itemsText, ...paid], credit: e.amount)),
        ],
      LedgerKind.duePayment when e.sourceId == null => [
          (2, row(['Old due payment', e.receiptNo].whereType<String>().join(' '), paid, credit: e.amount)),
        ],
      LedgerKind.duePayment => [(3, row(_usedOn(e.amount, e.reference, 'the old due'), const []))],
      LedgerKind.refund => [
          (4, row(['Refund of advance', advanceNo].whereType<String>().join(' '), paid, debit: e.amount)),
        ],
    };
  }

  static (int, LedgerRow) _paymentLine(BillPayment p, String billNo, Bill? bill, {bool reversed = false}) =>
      p.advanceId == null
          ? (
              2,
              LedgerRow(
                date: p.paidOn,
                title: 'Payment on $billNo',
                detail: _join([p.receiptNo, p.method, p.reference, p.bankAccount?.label, p.note]),
                credit: p.amount,
                bill: bill,
                payment: p,
                reversed: reversed,
              )
            )
          : (
              3,
              LedgerRow(
                date: p.paidOn,
                title: _usedOn(p.amount, p.reference, billNo),
                bill: bill,
                payment: p,
                reversed: reversed,
              )
            );

  static String _join(List<String?> parts) => parts.map(_blank).whereType<String>().join('  ·  ');

  /// Every line, oldest first, with the running balance.
  List<LedgerRow> get rows {
    final reversals = [for (final v in vouchers) if (v.kind == VoucherKind.reversal && v.isApproved) v];
    final receiptOf = {
      for (final e in [...entries, for (final v in reversals) if (v.originalEntry != null) v.originalEntry!]) e.id: e.receiptNo,
    };
    final billById = {for (final b in bills) b.id: b};
    final lines = <(int, LedgerRow)>[
      for (final e in entries) ...linesOf(e, advanceNo: receiptOf[e.sourceId]),
      for (final b in bills) ...[
        (1, LedgerRow(date: b.date, title: 'Bill ${b.billNo}', detail: b.challanNos.join(', '), debit: b.net, bill: b)),
        for (final p in b.payments.reversed) _paymentLine(p, b.billNo!, b),
      ],
      for (final v in reversals)
        ...() {
          final original = v.originalEntry != null
              ? linesOf(v.originalEntry!, advanceNo: receiptOf[v.originalEntry!.sourceId], reversed: true)
              : [_paymentLine(v.originalPayment!, v.billNo!, billById[v.billId], reversed: true)];
          final net = original.fold(0, (s, l) => s + l.$2.debit - l.$2.credit);
          return [
            ...original,
            (
              5,
              LedgerRow(
                date: v.date,
                title: 'Reversal: ${original.first.$2.title}',
                detail: _join([v.payload['reason'] as String?, 'by ${v.createdByName}, approved by ${v.reviewedByName}']),
                debit: net < 0 ? -net : 0,
                credit: net > 0 ? net : 0,
                reversed: true,
              )
            ),
          ];
        }(),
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
            payment: r.payment,
            reversed: r.reversed,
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
