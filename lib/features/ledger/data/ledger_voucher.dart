// lib/features/ledger/data/ledger_voucher.dart
//
// A recorded transaction on its way into the ledger (migration 036): it
// counts only after a second person approves it.

import '../../auth/data/models/user_profile.dart';
import '../../bills/data/models/bill.dart';
import 'client_ledger.dart';

enum VoucherKind {
  openingDue('opening_due'),
  duePayment('due_payment'),
  advance('advance'),
  refund('refund'),
  useAdvance('use_advance'),
  billPayment('bill_payment'),
  reversal('reversal');

  const VoucherKind(this.value);
  final String value;
}

class LedgerVoucher {
  const LedgerVoucher({
    required this.id,
    required this.kind,
    this.clientId,
    required this.clientName,
    this.billId,
    this.billNo,
    required this.date,
    required this.amount,
    this.payload = const {},
    this.status = 'pending',
    this.createdBy,
    this.createdByName,
    required this.createdRole,
    required this.createdAt,
    this.reviewedByName,
  });

  final String id;
  final VoucherKind kind;
  final String? clientId;
  final String clientName;
  final String? billId;
  final String? billNo;
  final DateTime date;

  /// Paisa.
  final int amount;

  /// The other details, named as the ledger's columns.
  final Map<String, dynamic> payload;
  final String status;
  final String? createdBy;
  final String? createdByName;

  /// The recorder's role that day, as the database names it.
  final String createdRole;
  final DateTime createdAt;
  final String? reviewedByName;

  bool get isPending => status == 'pending';
  bool get isApproved => status == 'approved';

  factory LedgerVoucher.fromJson(Map<String, dynamic> j) => LedgerVoucher(
        id: j['id'] as String,
        kind: VoucherKind.values.firstWhere((k) => k.value == j['kind']),
        clientId: j['client_id'] as String?,
        clientName: j['client_name'] as String,
        billId: j['bill_id'] as String?,
        billNo: j['bill_no'] as String?,
        date: DateTime.parse(j['entry_date'] as String),
        amount: (num.parse('${j['amount']}') * 100).round(),
        payload: j['payload'] as Map<String, dynamic>? ?? const {},
        status: j['status'] as String,
        createdBy: j['created_by'] as String?,
        createdByName: j['created_by_name'] as String?,
        createdRole: j['created_role'] as String,
        createdAt: DateTime.parse(j['created_at'] as String),
        reviewedByName: j['reviewed_by_name'] as String?,
      );

  Map<String, dynamic>? get _original => payload['original'] as Map<String, dynamic>?;

  /// The ledger entry this reverses, as it was.
  LedgerEntry? get originalEntry =>
      kind == VoucherKind.reversal && payload['payment_id'] == null ? LedgerEntry.fromJson(_original!) : null;

  /// The bill payment this reverses, as it was.
  BillPayment? get originalPayment =>
      kind == VoucherKind.reversal && payload['payment_id'] != null ? BillPayment.fromJson(_original!) : null;

  /// The details as an entry, for reading only. Not for reversals.
  LedgerEntry get entry => LedgerEntry.fromJson({
        ...payload,
        'id': id,
        'kind': switch (kind) {
          VoucherKind.openingDue || VoucherKind.advance || VoucherKind.refund => kind.value,
          _ => LedgerKind.duePayment.value,
        },
        'entry_date': date.toIso8601String(),
        'amount': amount / 100,
      });

  String get title => switch (kind) {
        VoucherKind.openingDue => 'Opening due',
        VoucherKind.duePayment => 'Old due payment',
        VoucherKind.advance => 'Advance received',
        VoucherKind.refund => 'Refund of an advance',
        VoucherKind.useAdvance => 'Advance used on ${billNo ?? 'the old due'}',
        VoucherKind.billPayment => 'Payment on $billNo',
        VoucherKind.reversal => 'Reversal${billNo == null ? '' : ' on $billNo'}',
      };

  /// The same rule as review_voucher(): never your own, and accountants and
  /// managers check each other.
  bool canReview(UserProfile me) =>
      isPending &&
      me.canRecordPayments &&
      me.id != createdBy &&
      !(me.role == AppRole.accountant && createdRole == 'accountant') &&
      !(me.role == AppRole.manager && createdRole == 'manager');

  String get waitsFor => approverOf(createdRole);
}

/// Who approves what someone with [role] (as the database names it) records.
String approverOf(String role) => switch (role) {
      'accountant' => 'a manager or an admin',
      'manager' => 'an accountant or an admin',
      _ => 'an accountant, a manager or another admin',
    };

/// Quotation numbers look like DME/BRAC/26-27/256.
const quotationExample = 'DME/BRAC/26-27/256';
bool isUsualQuotationNo(String s) => RegExp(r'^DME/[A-Z0-9&.\- ]+/\d{2}-\d{2}/\d+$', caseSensitive: false).hasMatch(s.trim());
