// lib/features/bills/data/models/bill.dart
//
// A bill against challans (migration 027). The same class is the saved row
// and the form's draft: toPayload() is what save_bill() takes. Money is kept
// in paisa (whole numbers) so the sums match the database to the paisa.

import 'package:intl/intl.dart';
import '../../../approvals/data/models/approval_status.dart';
import 'company_settings.dart';

String? _blank(String? s) => (s == null || s.trim().isEmpty) ? null : s.trim();
String? _iso(DateTime? d) => d == null ? null : DateFormat('yyyy-MM-dd').format(d);
int _paisa(Object? v) => v == null ? 0 : (num.parse('$v') * 100).round();

/// 08-Dec-2026, as on the bill.
String billDate(DateTime d) => DateFormat('dd-MMM-yyyy').format(d);

final _money = NumberFormat('#,##,##0.00', 'en_IN');
final _count = NumberFormat('#,##,##0', 'en_IN');

/// 54,28,000.00 (lakh grouping).
String taka(int paisa) => _money.format(paisa / 100);

/// 46,000
String count(int n) => _count.format(n);

/// x% of [paisa], rounded to the paisa like the database (half away from zero).
int percentOf(int paisa, double percent) {
  final bp = (percent * 100).round(); // basis points: 7.5% = 750
  return (paisa * bp + 5000) ~/ 10000;
}

/// "TAKA: FIFTY-FIVE LAKH SEVENTY-FIVE THOUSAND TWO HUNDRED ONLY."
String takaInWords(int paisa) {
  const ones = [
    '', 'ONE', 'TWO', 'THREE', 'FOUR', 'FIVE', 'SIX', 'SEVEN', 'EIGHT', 'NINE', 'TEN',
    'ELEVEN', 'TWELVE', 'THIRTEEN', 'FOURTEEN', 'FIFTEEN', 'SIXTEEN', 'SEVENTEEN', 'EIGHTEEN', 'NINETEEN',
  ];
  const tens = ['', '', 'TWENTY', 'THIRTY', 'FORTY', 'FIFTY', 'SIXTY', 'SEVENTY', 'EIGHTY', 'NINETY'];
  String upTo99(int n) => n < 20 ? ones[n] : tens[n ~/ 10] + (n % 10 == 0 ? '' : '-${ones[n % 10]}');
  String upTo999(int n) => [
        if (n >= 100) '${ones[n ~/ 100]} HUNDRED',
        if (n % 100 > 0) upTo99(n % 100),
      ].join(' ');
  String words(int n) {
    if (n == 0) return 'ZERO';
    final parts = <String>[];
    if (n >= 10000000) {
      parts.add('${words(n ~/ 10000000)} CRORE');
      n %= 10000000;
    }
    for (final (size, name) in [(100000, 'LAKH'), (1000, 'THOUSAND')]) {
      if (n >= size) {
        parts.add('${upTo99(n ~/ size)} $name');
        n %= size;
      }
    }
    if (n > 0) parts.add(upTo999(n));
    return parts.join(' ');
  }

  final p = paisa % 100;
  return 'TAKA: ${words(paisa ~/ 100)}${p == 0 ? '' : ' AND ${upTo99(p)} PAISA'} ONLY.';
}

class BillItem {
  const BillItem({
    this.challanId,
    this.challanItemId,
    this.challanNo,
    required this.description,
    this.details,
    this.brand,
    this.model,
    this.origin,
    required this.qty,
    this.unit = 'Pcs',
    this.unitPrice = 0,
    this.ait = false,
  });

  final String? challanId;
  final String? challanItemId;
  final String? challanNo;
  final String description;

  /// Extra printed lines, e.g. "Medical X-ray film (Article: 42201810)".
  final String? details;
  final String? brand;
  final String? model;
  final String? origin;
  final int qty;
  final String unit;

  /// Paisa.
  final int unitPrice;

  /// AIT/AT is deducted on this line.
  final bool ait;

  int get amount => qty * unitPrice;

  factory BillItem.fromJson(Map<String, dynamic> j) => BillItem(
        challanId: j['challan_id'] as String?,
        challanItemId: j['challan_item_id'] as String?,
        challanNo: j['challan_no'] as String?,
        description: j['description'] as String,
        details: j['details'] as String?,
        brand: j['brand'] as String?,
        model: j['model'] as String?,
        origin: j['origin'] as String?,
        qty: (j['qty'] as num).toInt(),
        unit: j['unit'] as String? ?? 'Pcs',
        unitPrice: _paisa(j['unit_price']),
        ait: j['ait'] as bool? ?? false,
      );

  Map<String, dynamic> toJson() => {
        'challan_item_id': challanItemId,
        'description': description.trim(),
        'details': _blank(details),
        'brand': _blank(brand),
        'model': _blank(model),
        'origin': _blank(origin),
        'qty': qty,
        'unit': unit,
        'unit_price': unitPrice / 100,
        'ait': ait,
      };

  /// The description cell, as in the UNOPS bill.
  List<String> get printedLines => [
        description.trim(),
        for (final l in (details ?? '').split('\n'))
          if (l.trim().isNotEmpty) l.trim(),
        if (_blank(brand) != null) 'Manufacturer: ${brand!.trim()}',
        if (_blank(model) != null || _blank(origin) != null)
          [
            if (_blank(model) != null) 'Model: ${model!.trim()}',
            if (_blank(origin) != null) 'Origin: ${origin!.trim()}',
          ].join('  |  '),
      ];

  String get printedQty => '${count(qty)} $unit';
}

/// Money received against a bill (migration 029).
class BillPayment {
  const BillPayment({
    this.id,
    required this.paidOn,
    required this.amount,
    required this.method,
    this.reference,
    this.note,
    this.createdByName,
    this.createdBy,
    this.advanceId,
    this.bankAccount,
    this.receiptNo,
    this.approvedByName,
  });

  static const methods = ['Cash', 'Cheque', 'Bank transfer', 'Mobile banking', 'Other'];

  final String? id;
  final DateTime paidOn;

  /// Paisa.
  final int amount;
  final String method;

  /// Cheque / transaction number.
  final String? reference;
  final String? note;
  final String? createdByName;
  final String? createdBy;

  /// The advance this was taken from (migration 033): it lowers the due, but
  /// the money was received earlier. Null for money received now.
  final String? advanceId;

  /// Our account the money came into (bank transfers).
  final BankAccount? bankAccount;

  /// Null when the money came from an advance: that has its own receipt.
  final String? receiptNo;
  final String? approvedByName;

  factory BillPayment.fromJson(Map<String, dynamic> j) => BillPayment(
        id: j['id'] as String?,
        paidOn: DateTime.parse(j['paid_on'] as String),
        amount: _paisa(j['amount']),
        method: j['method'] as String? ?? 'Other',
        reference: j['reference'] as String?,
        note: j['note'] as String?,
        createdByName: j['created_by_name'] as String?,
        createdBy: j['created_by'] as String?,
        advanceId: j['advance_id'] as String?,
        bankAccount: j['bank_account'] == null ? null : BankAccount.fromJson(j['bank_account'] as Map<String, dynamic>),
        receiptNo: j['receipt_no'] as String?,
        approvedByName: j['approved_by_name'] as String?,
      );

  /// What add_bill_payment() takes.
  Map<String, dynamic> toPayload() => {
        'paid_on': _iso(paidOn),
        'amount': amount / 100,
        'method': method,
        'reference': _blank(reference),
        'note': _blank(note),
        'bank_account': bankAccount?.toJson(),
      };
}

enum PayStatus {
  unpaid('Unpaid'),
  partly('Partly paid'),
  paid('Paid');

  const PayStatus(this.label);
  final String label;
}

enum BillStatus { active, voided }

class Bill {
  const Bill({
    this.id,
    this.billNo,
    required this.date,
    this.clientId,
    required this.clientName,
    required this.clientAddress,
    this.deliveryAddress,
    this.attention,
    this.mobile,
    this.poRef,
    this.narration,
    this.terms,
    this.payMethod = 'Bank',
    this.discount = 0,
    this.serviceCharge = 0,
    this.vatPercent = 0,
    this.aitPercent = 7,
    this.items = const [],
    this.status = BillStatus.active,
    this.voidReason,
    this.approvalStatus = ApprovalStatus.approved,
    this.everApproved = false,
    this.rejectionReason,
    this.reviewedByName,
    this.createdByName,
    this.updatedByName,
    this.updatedAt,
    this.company,
    this.payments = const [],
  });

  final String? id;
  final String? billNo;
  final DateTime date;
  final String? clientId;
  final String clientName;
  final String clientAddress;
  final String? deliveryAddress;
  final String? attention;
  final String? mobile;

  /// "PO: 3262473 (25 Nov 2026)"; the challan numbers are added when printed.
  final String? poRef;
  final String? narration;
  final String? terms;

  /// How the customer is asked to pay: one of [payMethods] (migration 032).
  final String payMethod;
  static const payMethods = ['Bank', 'Cheque', 'Cash'];

  /// Paisa.
  final int discount;
  final int serviceCharge;
  final double vatPercent;
  final double aitPercent;
  final List<BillItem> items;
  final BillStatus status;
  final String? voidReason;
  final ApprovalStatus approvalStatus;

  /// Went out with its number once; it can only be voided, not deleted.
  final bool everApproved;
  final String? rejectionReason;
  final String? reviewedByName;
  final String? createdByName;
  final String? updatedByName;
  final DateTime? updatedAt;

  /// The company details this bill was saved with (null before migration 028).
  final CompanySettings? company;

  /// Newest first.
  final List<BillPayment> payments;

  bool get isPending => approvalStatus == ApprovalStatus.pending;
  bool get isRejected => approvalStatus == ApprovalStatus.rejected;
  bool get isVoid => status == BillStatus.voided;
  bool get canSavePdf => approvalStatus == ApprovalStatus.approved && !isVoid;

  // The same sums as save_bill().
  int get subtotal => items.fold(0, (s, i) => s + i.amount);
  int get taxable => subtotal - discount + serviceCharge;
  int get vat => percentOf(taxable, vatPercent);
  int get aitBase => items.where((i) => i.ait).fold(0, (s, i) => s + i.amount);
  int get ait => percentOf(aitBase, aitPercent);
  int get net => taxable + vat - ait;

  int get paid => payments.fold(0, (s, p) => s + p.amount);
  int get outstanding => net - paid;

  /// Only approved, live bills are owed.
  bool get isOwed => canSavePdf && outstanding > 0;
  PayStatus get payStatus => paid == 0 ? PayStatus.unpaid : outstanding > 0 ? PayStatus.partly : PayStatus.paid;

  List<String> get challanNos => {for (final i in items) if (i.challanNo != null) i.challanNo!}.toList();

  /// Ref No lines: the PO, then "Challan: CN0001, CN0002".
  List<String> get printedRefs => [
        if (_blank(poRef) != null) poRef!.trim(),
        if (challanNos.isNotEmpty) 'Challan: ${challanNos.join(', ')}',
      ];

  static const select = '*, bill_items(*), bill_payments(*)';

  factory Bill.fromJson(Map<String, dynamic> j) {
    final items = [
      for (final i in (j['bill_items'] as List? ?? const [])) i as Map<String, dynamic>,
    ]..sort((a, b) => (a['line_no'] as num).compareTo(b['line_no'] as num));
    return Bill(
      id: j['id'] as String,
      billNo: j['bill_no'] as String,
      date: DateTime.parse(j['bill_date'] as String),
      clientId: j['client_id'] as String?,
      clientName: j['client_name'] as String,
      clientAddress: j['client_address'] as String,
      deliveryAddress: j['delivery_address'] as String?,
      attention: j['attention'] as String?,
      mobile: j['mobile'] as String?,
      poRef: j['po_ref'] as String?,
      narration: j['narration'] as String?,
      terms: j['terms'] as String?,
      payMethod: j['payment_method'] as String? ?? 'Bank',
      discount: _paisa(j['discount']),
      serviceCharge: _paisa(j['service_charge']),
      vatPercent: (j['vat_percent'] as num?)?.toDouble() ?? 0,
      aitPercent: (j['ait_percent'] as num?)?.toDouble() ?? 7,
      items: [for (final i in items) BillItem.fromJson(i)],
      status: j['status'] == 'void' ? BillStatus.voided : BillStatus.active,
      voidReason: j['void_reason'] as String?,
      approvalStatus: ApprovalStatus.fromString(j['approval_status'] as String?),
      everApproved: j['ever_approved'] as bool? ?? false,
      rejectionReason: j['rejection_reason'] as String?,
      reviewedByName: j['reviewed_by_name'] as String?,
      createdByName: j['created_by_name'] as String?,
      updatedByName: j['updated_by_name'] as String?,
      updatedAt: j['updated_at'] == null ? null : DateTime.parse(j['updated_at'] as String),
      company: j['company'] is Map ? CompanySettings.fromJson(j['company'] as Map<String, dynamic>) : null,
      payments: [
        for (final p in (j['bill_payments'] as List? ?? const [])) BillPayment.fromJson(p as Map<String, dynamic>),
      ]..sort((a, b) => b.paidOn.compareTo(a.paidOn)),
    );
  }

  /// What save_bill() takes.
  Map<String, dynamic> toPayload() => {
        'bill_date': _iso(date),
        'client_id': clientId,
        'client_name': clientName.trim(),
        'client_address': clientAddress.trim(),
        'delivery_address': _blank(deliveryAddress),
        'attention': _blank(attention),
        'mobile': _blank(mobile),
        'po_ref': _blank(poRef),
        'narration': _blank(narration),
        'terms': _blank(terms),
        'payment_method': payMethod,
        'discount': discount / 100,
        'service_charge': serviceCharge / 100,
        'vat_percent': vatPercent,
        'ait_percent': aitPercent,
        'items': [for (final i in items) i.toJson()],
      };

  /// Lower-case text the list search looks in.
  String get searchText => [
        billNo,
        clientName,
        poRef,
        ...challanNos,
        for (final i in items) ...[i.description, i.model],
      ].whereType<String>().join(' ').toLowerCase();
}
