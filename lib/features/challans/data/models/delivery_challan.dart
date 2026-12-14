// lib/features/challans/data/models/delivery_challan.dart
//
// A delivery challan (migration 020). The same class is the saved row and
// the form's draft: toPayload() is what save_challan() takes.

import 'package:intl/intl.dart';
import '../../../approvals/data/models/approval_status.dart';

String? _blank(String? s) => (s == null || s.trim().isEmpty) ? null : s.trim();
DateTime? _date(Object? v) => v == null ? null : DateTime.parse(v as String);
String? _iso(DateTime? d) => d == null ? null : DateFormat('yyyy-MM-dd').format(d);

/// dd.MM.yyyy, as on the paper challans.
String challanDate(DateTime d) => DateFormat('dd.MM.yyyy').format(d);

/// "12 months" / "2 years 6 months".
String warrantyText(int months) {
  final y = months ~/ 12, m = months % 12;
  return [
    if (y > 0) '$y year${y == 1 ? '' : 's'}',
    if (m > 0) '$m month${m == 1 ? '' : 's'}',
  ].join(' ');
}

/// An extra reference line, e.g. "Indent No: BHUSR3240, date 05.06.2024".
class ChallanRef {
  const ChallanRef({required this.label, required this.number, this.date});
  final String label;
  final String number;
  final DateTime? date;

  factory ChallanRef.fromJson(Map<String, dynamic> j) => ChallanRef(
        label: j['label'] as String? ?? '',
        number: j['number'] as String? ?? '',
        date: _date(j['date']),
      );

  Map<String, dynamic> toJson() => {'label': label.trim(), 'number': number.trim(), 'date': _iso(date)};

  String get printed => [
        '${label.trim()}: ${number.trim()}',
        if (date != null) 'Date: ${challanDate(date!)}',
      ].join(', ');
}

class ChallanItem {
  const ChallanItem({
    this.id,
    required this.description,
    this.brand,
    this.model,
    this.origin,
    this.serials = const [],
    this.qty = 1,
    this.unit = 'Pcs',
    this.warrantyMonths,
    this.remarks,
    this.size,
    this.packQty,
    this.packUnit = 'Carton',
    this.workstation,
    this.pktQty,
  });

  /// X-ray film packing: 1 carton = 5 packets, 1 packet = 100 pcs.
  static const pktPerCarton = 5, pcsPerPkt = 100;

  /// A film line counted in cartons + packets + pcs (qty = total pcs).
  factory ChallanItem.film({
    required String description,
    String? brand,
    String? model,
    String? origin,
    String? remarks,
    String? size,
    int cartons = 0,
    int packets = 0,
    int pcs = 0,
  }) =>
      ChallanItem(
        description: description,
        brand: brand,
        model: model,
        origin: origin,
        remarks: remarks,
        size: size,
        qty: (cartons * pktPerCarton + packets) * pcsPerPkt + pcs,
        unit: 'Pcs',
        packQty: cartons > 0 ? cartons : null,
        pktQty: packets,
      );

  /// Database id once saved (bills point at it); never sent back.
  final String? id;
  final String description;
  final String? brand;
  final String? model;
  final String? origin;
  final List<String> serials;
  final int qty;
  final String unit;
  final int? warrantyMonths;
  final String? remarks;

  /// X-ray films: "11X14" (inches).
  final String? size;

  /// A second count beside qty, e.g. 20 Pkt in 04 Carton.
  final int? packQty;
  final String packUnit;

  /// FPD workstation on the same line: type (Standard PC / Brand PC), brand,
  /// model, serial, spec. Null when there is none.
  final Map<String, dynamic>? workstation;

  /// Film packets beside the cartons; null on every other line.
  final int? pktQty;

  bool get isFilmCount => pktQty != null;
  int get cartons => packQty ?? 0;
  int get looseUnits => qty - (cartons * pktPerCarton + (pktQty ?? 0)) * pcsPerPkt;

  factory ChallanItem.fromJson(Map<String, dynamic> j) => ChallanItem(
        id: j['id'] as String?,
        description: j['description'] as String,
        brand: j['brand'] as String?,
        model: j['model'] as String?,
        origin: j['origin'] as String?,
        serials: [for (final s in (j['serials'] as List? ?? const [])) s as String],
        qty: (j['qty'] as num).toInt(),
        unit: j['unit'] as String? ?? 'Pcs',
        warrantyMonths: (j['warranty_months'] as num?)?.toInt(),
        remarks: j['remarks'] as String?,
        size: j['size'] as String?,
        packQty: (j['pack_qty'] as num?)?.toInt(),
        packUnit: j['pack_unit'] as String? ?? 'Carton',
        workstation: j['workstation'] as Map<String, dynamic>?,
        pktQty: (j['pkt_qty'] as num?)?.toInt(),
      );

  Map<String, dynamic> toJson() => {
        'description': description.trim(),
        'brand': _blank(brand),
        'model': _blank(model),
        'origin': _blank(origin),
        'serials': [for (final s in serials) if (s.trim().isNotEmpty) s.trim()],
        'qty': qty,
        'unit': unit,
        'warranty_months': warrantyMonths,
        'remarks': _blank(remarks),
        'size': _blank(size),
        'pack_qty': packQty,
        'pack_unit': packUnit,
        'workstation': workstation,
        'pkt_qty': pktQty,
      };

  /// The description cell: name, then model / brand / origin / serials on
  /// their own lines (the BRAC layout). Lines with nothing are left out.
  List<String> get printedLines => [
        description.trim(),
        if (_blank(model) != null) 'Model: ${model!.trim()}',
        if (_blank(brand) != null) 'Brand: ${brand!.trim()}',
        if (_blank(origin) != null) 'Origin: ${origin!.trim()}',
        if (serials.length == 1) 'S/N: ${serials.first}',
        if (serials.length > 1)
          for (final (i, s) in serials.indexed) 'S/N${i + 1}: $s',
        ..._workstationLines,
      ];

  List<String> get _workstationLines {
    final w = workstation;
    if (w == null) return const [];
    String? f(String k) => _blank(w[k] as String?);
    final name = [f('brand'), f('model')].whereType<String>().join(' ');
    return [
      'Workstation: ${f('type') ?? 'PC'}${name.isEmpty ? '' : ' - $name'}',
      if (f('spec') != null) f('spec')!,
      if (f('serial') != null) 'Workstation S/N: ${f('serial')}',
    ];
  }

  /// "01 Set", or "20 Pkt" over "04 Carton". Films: "04 Carton" over
  /// "(20 Pkt)", or "02 Pkt" over "50 Pcs".
  String get printedQty {
    String n(int v) => v.toString().padLeft(2, '0');
    if (isFilmCount) {
      final p = pktQty!, pcs = looseUnits;
      if (cartons > 0 && p == 0 && pcs == 0) return '${n(cartons)} Carton\n(${n(cartons * pktPerCarton)} Pkt)';
      return [
        if (cartons > 0) '${n(cartons)} Carton',
        if (p > 0) '${n(p)} Pkt',
        if (pcs > 0) '${n(pcs)} Pcs',
      ].join('\n');
    }
    return _plainQty;
  }

  String get _plainQty => [
        '${qty.toString().padLeft(2, '0')} $unit',
        if (packQty != null) '${packQty.toString().padLeft(2, '0')} $packUnit',
      ].join('\n');
}

enum ChallanStatus {
  issued('Issued'),
  delivered('Delivered'),
  voided('Void');

  const ChallanStatus(this.label);
  final String label;

  String get value => this == voided ? 'void' : name;
  static ChallanStatus fromString(String? v) =>
      values.firstWhere((s) => s.value == v, orElse: () => issued);
}

class DeliveryChallan {
  const DeliveryChallan({
    this.id,
    this.challanNo,
    this.fileNo,
    required this.date,
    this.clientId,
    required this.clientName,
    required this.clientAddress,
    this.toDept,
    this.deliverClientId,
    required this.deliveryAddress,
    this.contactName,
    this.contactPhone,
    this.subject,
    this.quotationNo,
    this.quotationDate,
    this.workOrderNo,
    this.workOrderDate,
    this.deliveryOrderNo,
    this.deliveryOrderDate,
    this.extraRefs = const [],
    this.note,
    this.items = const [],
    this.status = ChallanStatus.issued,
    this.voidReason,
    this.approvalStatus = ApprovalStatus.approved,
    this.editsApproved = false,
    this.rejectionReason,
    this.reviewedByName,
    this.deleteRequestedByName,
    this.deleteReason,
    this.createdByName,
    this.updatedByName,
    this.updatedAt,
  });

  /// Null until saved.
  final String? id;
  final String? challanNo;
  final String? fileNo;
  final DateTime date;
  final String? clientId;
  final String clientName;
  final String clientAddress;
  final String? toDept;
  final String? deliverClientId;
  final String deliveryAddress;
  final String? contactName;
  final String? contactPhone;
  final String? subject;
  final String? quotationNo;
  final DateTime? quotationDate;
  final String? workOrderNo;
  final DateTime? workOrderDate;
  final String? deliveryOrderNo;
  final DateTime? deliveryOrderDate;
  final List<ChallanRef> extraRefs;
  final String? note;
  final List<ChallanItem> items;
  final ChallanStatus status;
  final String? voidReason;
  final ApprovalStatus approvalStatus;

  /// A waiting edit of an approved challan; rejecting it brings that version back.
  final bool editsApproved;
  final String? rejectionReason;
  final String? reviewedByName;
  final String? deleteRequestedByName;
  final String? deleteReason;

  /// "Prepared by" on the print.
  final String? createdByName;
  final String? updatedByName;
  final DateTime? updatedAt;

  bool get isPending => approvalStatus == ApprovalStatus.pending;
  bool get isRejected => approvalStatus == ApprovalStatus.rejected;
  bool get isVoid => status == ChallanStatus.voided;
  bool get canSavePdf => approvalStatus == ApprovalStatus.approved;
  bool get deleteRequested => deleteRequestedByName != null;

  /// 'Not billed' / 'Partly billed' for an approved challan with quantities
  /// left to bill; null when all billed, void or not approved.
  /// [billed]: billed quantity by challan line id.
  String? billingLabel(Map<String, int> billed) {
    if (isVoid || !canSavePdf) return null;
    if (items.every((i) => (billed[i.id] ?? 0) >= i.qty)) return null;
    return items.any((i) => (billed[i.id] ?? 0) > 0) ? 'Partly billed' : 'Not billed';
  }

  /// Waiting for a manager / admin: an edit or a delete request.
  bool get awaitingReview => isPending || deleteRequested;

  static const select = '*, delivery_challan_items(*)';

  factory DeliveryChallan.fromJson(Map<String, dynamic> j) {
    final items = [
      for (final i in (j['delivery_challan_items'] as List? ?? const []))
        i as Map<String, dynamic>,
    ]..sort((a, b) => (a['line_no'] as num).compareTo(b['line_no'] as num));
    return DeliveryChallan(
      id: j['id'] as String,
      challanNo: j['challan_no'] as String,
      fileNo: j['file_no'] as String?,
      date: DateTime.parse(j['challan_date'] as String),
      clientId: j['client_id'] as String?,
      clientName: j['client_name'] as String,
      clientAddress: j['client_address'] as String,
      toDept: j['to_dept'] as String?,
      deliverClientId: j['deliver_client_id'] as String?,
      deliveryAddress: j['delivery_address'] as String,
      contactName: j['contact_name'] as String?,
      contactPhone: j['contact_phone'] as String?,
      subject: j['subject'] as String?,
      quotationNo: j['quotation_no'] as String?,
      quotationDate: _date(j['quotation_date']),
      workOrderNo: j['work_order_no'] as String?,
      workOrderDate: _date(j['work_order_date']),
      deliveryOrderNo: j['delivery_order_no'] as String?,
      deliveryOrderDate: _date(j['delivery_order_date']),
      extraRefs: [
        for (final r in (j['extra_refs'] as List? ?? const [])) ChallanRef.fromJson(r as Map<String, dynamic>),
      ],
      note: j['note'] as String?,
      items: [for (final i in items) ChallanItem.fromJson(i)],
      status: ChallanStatus.fromString(j['status'] as String?),
      voidReason: j['void_reason'] as String?,
      approvalStatus: ApprovalStatus.fromString(j['approval_status'] as String?),
      editsApproved: j['approved_version'] != null,
      rejectionReason: j['rejection_reason'] as String?,
      reviewedByName: j['reviewed_by_name'] as String?,
      deleteRequestedByName: j['delete_requested_at'] == null ? null : (j['delete_requested_by_name'] as String? ?? 'Someone'),
      deleteReason: j['delete_reason'] as String?,
      createdByName: j['created_by_name'] as String?,
      updatedByName: j['updated_by_name'] as String?,
      updatedAt: _date(j['updated_at']),
    );
  }

  /// What save_challan() takes.
  Map<String, dynamic> toPayload() => {
        'file_no': _blank(fileNo),
        'challan_date': _iso(date),
        'client_id': clientId,
        'client_name': clientName.trim(),
        'client_address': clientAddress.trim(),
        'to_dept': _blank(toDept),
        'deliver_client_id': deliverClientId,
        'delivery_address': deliveryAddress.trim(),
        'contact_name': _blank(contactName),
        'contact_phone': _blank(contactPhone),
        'subject': _blank(subject),
        'quotation_no': _blank(quotationNo),
        'quotation_date': _iso(quotationDate),
        'work_order_no': _blank(workOrderNo),
        'work_order_date': _iso(workOrderDate),
        'delivery_order_no': _blank(deliveryOrderNo),
        'delivery_order_date': _iso(deliveryOrderDate),
        'extra_refs': [for (final r in extraRefs) if (r.number.trim().isNotEmpty) r.toJson()],
        'note': _blank(note),
        'items': [for (final i in items) i.toJson()],
      };

  /// Reference lines as printed, in the paper order.
  List<String> get printedRefs => [
        if (_blank(quotationNo) != null)
          'Quotation No: ${quotationNo!.trim()}${quotationDate == null ? '' : ', Date: ${challanDate(quotationDate!)}'}',
        if (_blank(workOrderNo) != null)
          'Work Order No: ${workOrderNo!.trim()}${workOrderDate == null ? '' : ', Date: ${challanDate(workOrderDate!)}'}',
        if (_blank(deliveryOrderNo) != null)
          'Delivery Order No: ${deliveryOrderNo!.trim()}'
              '${deliveryOrderDate == null ? '' : ', Date: ${challanDate(deliveryOrderDate!)}'}',
        for (final r in extraRefs)
          if (r.number.trim().isNotEmpty) r.printed,
      ];

  /// "Warranty: 30 months for FPD & 12 months for X-Ray", from the items.
  String? get printedWarranty {
    final parts = [
      for (final i in items)
        if (i.warrantyMonths != null)
          '${warrantyText(i.warrantyMonths!)} for ${_blank(i.model) ?? i.description.trim()}',
    ];
    return parts.isEmpty ? null : 'Warranty: ${parts.join(' & ')}';
  }

  /// Lower-case text the list search looks in.
  String get searchText => [
        challanNo,
        fileNo,
        clientName,
        deliveryAddress,
        quotationNo,
        workOrderNo,
        deliveryOrderNo,
        for (final i in items) ...[i.description, i.brand, i.model, i.size, ...i.serials],
      ].whereType<String>().join(' ').toLowerCase();
}
