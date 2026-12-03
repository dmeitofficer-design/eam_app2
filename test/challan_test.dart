import 'package:eam_platform/features/approvals/data/models/approval_status.dart';
import 'package:eam_platform/features/auth/data/models/user_profile.dart';
import 'package:eam_platform/features/challans/data/challan_pdf.dart';
import 'package:eam_platform/features/challans/data/models/delivery_challan.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

UserProfile _as(String role) => UserProfile.fromJson({'id': 'u1', 'role': role, 'created_at': '2026-01-01T00:00:00Z'});

final _brac = DeliveryChallan(
  challanNo: 'CN0007',
  fileNo: 'F-12',
  date: DateTime(2024, 7, 4),
  clientName: 'BRAC Healthcare Limited',
  clientAddress: 'Kaderia Tower, Mohakhali, Dhaka-1212',
  toDept: 'Procurement Dept',
  deliveryAddress: 'BRAC Health Enterprise, Siddheswari, Dhaka-1217',
  contactName: 'Md. Mostafizur Rahman',
  contactPhone: '+8801700000000',
  quotationNo: 'DME-TSH-7079/24',
  quotationDate: DateTime(2024, 4, 17),
  extraRefs: [ChallanRef(label: 'Indent No', number: 'BHUSR32405000324', date: DateTime(2024, 6, 5))],
  items: const [
    ChallanItem(description: '500mA X-Ray Machine', brand: 'DRGEM', model: 'GXR 40S', origin: 'South Korea', unit: 'Set', warrantyMonths: 12),
    ChallanItem(description: 'FPD System', brand: 'DRGEM', model: 'Mano4343', serials: ['VW1', 'VW2'], qty: 2, unit: 'Set', warrantyMonths: 30),
  ],
  createdByName: 'Razu',
);

void main() {
  test('portal roles stay apart from the client manager roles', () {
    for (final r in ['store_keeper', 'accountant']) {
      final p = _as(r);
      expect(p.canUsePortal, isTrue, reason: r);
      expect(p.challanNeedsApproval, isTrue, reason: r);
      expect(p.canSeeEngineers, isFalse, reason: r);
      expect(p.canSeeMachineDetails, isFalse, reason: r);
      expect(p.canSubmit, isFalse, reason: r);
    }
    final m = _as('manager');
    expect(m.canApproveChallans, isTrue);
    expect(m.canManagePurchases, isTrue);
    expect(m.canSeeTrash, isTrue);
    expect(m.isAdmin || m.canSeeEngineers || m.canSubmit || m.canDelete, isFalse);
    for (final r in ['user', 'data_entry']) {
      expect(_as(r).canUsePortal, isFalse, reason: r);
    }
    expect(_as('admin').canApproveChallans, isTrue);
  });

  test('printed lines follow the paper layout', () {
    expect(_brac.items[1].printedLines, ['FPD System', 'Model: Mano4343', 'Brand: DRGEM', 'S/N1: VW1', 'S/N2: VW2']);
    expect(_brac.items[0].printedQty, '01 Set');
    expect(_brac.printedRefs, [
      'Quotation No: DME-TSH-7079/24, Date: 17.04.2024',
      'Indent No: BHUSR32405000324, Date: 05.06.2024',
    ]);
    expect(_brac.printedWarranty, 'Warranty: 1 year for GXR 40S & 2 years 6 months for Mano4343');
  });

  test('payload drops blanks and empty refs', () {
    final p = DeliveryChallan(
      date: DateTime(2026, 11, 15),
      clientName: ' Jhilmil ',
      clientAddress: 'Keranigang',
      deliveryAddress: 'Banani',
      workOrderNo: ' ',
      extraRefs: const [ChallanRef(label: 'PO', number: '')],
      items: const [ChallanItem(description: 'GXR-40S', serials: [' ', 'S1 '])],
    ).toPayload();
    expect(p['client_name'], 'Jhilmil');
    expect(p['work_order_no'], isNull);
    expect(p['extra_refs'], isEmpty);
    expect(p['challan_date'], '2026-11-15');
    expect(((p['items'] as List).single as Map)['serials'], ['S1']);
  });

  test('pdf has the challan text', () async {
    final bytes = await buildChallanPdf(_brac);
    final doc = PdfDocument(inputBytes: bytes);
    final text = PdfTextExtractor(doc).extractText();
    doc.dispose();
    for (final s in ['CN0007', '04.07.2024', 'BRAC Healthcare Limited', 'Final Destination', 'S/N2: VW2', 'Receiver', 'Store Keeper', 'Razu']) {
      expect(text, contains(s));
    }
  });

  test('only an approved challan may be saved as PDF', () {
    for (final status in ApprovalStatus.values) {
      final c = DeliveryChallan(
        date: DateTime(2024),
        clientName: 'A',
        clientAddress: 'B',
        deliveryAddress: 'C',
        approvalStatus: status,
      );
      expect(c.canSavePdf, status == ApprovalStatus.approved, reason: status.value);
    }
  });
}
