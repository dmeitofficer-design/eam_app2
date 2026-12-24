import 'package:eam_platform/features/auth/data/models/user_profile.dart';
import 'package:eam_platform/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:eam_platform/features/bills/data/models/bill.dart';
import 'package:eam_platform/features/bills/data/models/company_settings.dart';
import 'package:eam_platform/features/bills/data/repositories/bills_repository.dart';
import 'package:eam_platform/features/bills/presentation/screens/bill_detail_screen.dart';
import 'package:eam_platform/features/challans/data/models/delivery_challan.dart';
import 'package:eam_platform/features/challans/data/repositories/challans_repository.dart';
import 'package:eam_platform/features/clients/data/models/hospital_client.dart';
import 'package:eam_platform/features/clients/data/repositories/clients_repository.dart';
import 'package:eam_platform/features/config/data/models/machine_config.dart';
import 'package:eam_platform/features/config/data/repositories/config_repository.dart';
import 'package:eam_platform/features/ledger/data/client_ledger.dart';
import 'package:eam_platform/features/ledger/data/ledger_repository.dart';
import 'package:eam_platform/features/ledger/data/ledger_voucher.dart';
import 'package:eam_platform/features/ledger/presentation/client_ledger_screen.dart';
import 'package:eam_platform/shared/widgets/date_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

class _Auth extends Cubit<AuthState> implements AuthBloc {
  _Auth(AppRole role) : super(AuthAuthenticated(UserProfile(id: 'me', fullName: 'Me', role: role, createdAt: DateTime(2026))));
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Clients extends Fake implements ClientsRepository {
  @override
  Future<HospitalClient> getClientById(String id) async => HospitalClient(
        id: id,
        clientCode: 'CS0001',
        name: 'Jhilmil Hospital & Diagnostic Centre',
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
}

class _Challans extends Fake implements ChallansRepository {
  @override
  Future<List<DeliveryChallan>> getForClient(String clientId) async => const [];
}

class _Config extends Fake implements ConfigRepository {
  @override
  Future<List<MachineConfig>> getAll({bool refresh = true}) async => const [];
}

LedgerVoucher _voucher({String by = 'rafi', String role = 'manager'}) => LedgerVoucher(
      id: 'v',
      kind: VoucherKind.openingDue,
      clientId: 'c',
      clientName: 'Jhilmil Hospital',
      date: DateTime(2025),
      amount: 1500000,
      createdBy: by,
      createdByName: 'Rafi',
      createdRole: role,
      createdAt: DateTime(2026, 12, 24),
      payload: const {
        'contract_value': 35000,
        'reference': 'C-12',
        'items': [{'name': 'Samsung HS40', 'qty': 1}],
        'prior_payments': [{'date': '2025-02-01', 'amount': 20000, 'method': 'Cash'}],
      },
    );

class _Bills extends Fake implements BillsRepository {
  final paid = <BillPayment>[];

  @override
  Future<CompanySettings> getSettings({bool refresh = true}) async => const CompanySettings(
        otherAccounts: [BankAccount(accountName: 'DME Dutch', accountNo: '777', bankName: 'Dutch-Bangla Bank')],
      );

  @override
  Future<Bill> getBill(String id) async => (await _Ledger().forClient('c')).bills.single;

  @override
  Future<Uint8List> billPdf(Bill b, {CompanySettings? settings}) async => throw Exception('no PDF in tests');

  @override
  Future<void> addPayment(String billId, BillPayment p) async => paid.add(p);
}

class _Ledger extends Fake implements LedgerRepository {
  final added = <LedgerEntry>[];
  final used = <(String, int)>[];
  final reviewed = <(String, bool, String?)>[];
  List<LedgerVoucher> vouchers = const [];

  @override
  Future<List<LedgerVoucher>> waiting({String? billId}) async => const [];

  @override
  Future<void> review(String voucherId, {required bool approve, String? reason}) async {
    reviewed.add((voucherId, approve, reason));
    vouchers = const [];
  }

  @override
  Future<ClientLedger> forClient(String clientId) async => ClientLedger(
        [
          LedgerEntry(id: 'o', kind: LedgerKind.openingDue, date: DateTime(2026), amount: 12500000, note: 'Old files', createdByName: 'Rafi'),
          LedgerEntry(
            id: 'a',
            kind: LedgerKind.advance,
            date: DateTime(2026, 12, 3),
            amount: 5000000,
            method: 'Cheque',
            link: AdvanceLink.jobOrder,
            linkNo: 'JO-7',
            receiptNo: 'MR0001',
            createdByName: 'Rafi',
          ),
        ],
        [
          Bill(
            id: 'b',
            billNo: 'INV0001',
            clientId: 'c',
            date: DateTime(2026, 12, 5),
            clientName: 'A',
            clientAddress: 'A',
            items: const [BillItem(description: 'X', qty: 1, unitPrice: 557520000, challanNo: 'CN0001')],
            payments: [BillPayment(paidOn: DateTime(2026, 12, 6), amount: 2000000, method: 'Advance', reference: 'MR0001', advanceId: 'a')],
          ),
        ],
        vouchers: vouchers,
      );

  @override
  Future<void> add(String clientId, LedgerEntry e) async => added.add(e);

  @override
  Future<void> useAdvance(String advanceId, {String? billId, required int amount}) async => used.add((advanceId, amount));
}

Future<_Ledger> _open(
  WidgetTester tester,
  Size size, {
  AppRole role = AppRole.accountant,
  List<LedgerVoucher> vouchers = const [],
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final ledger = _Ledger()..vouchers = vouchers;
  await tester.pumpWidget(
    MultiRepositoryProvider(
      providers: [
        RepositoryProvider<ClientsRepository>.value(value: _Clients()),
        RepositoryProvider<ChallansRepository>.value(value: _Challans()),
        RepositoryProvider<LedgerRepository>.value(value: ledger),
        RepositoryProvider<BillsRepository>.value(value: _Bills()),
        RepositoryProvider<ConfigRepository>.value(value: _Config()),
      ],
      child: BlocProvider<AuthBloc>(
        create: (_) => _Auth(role),
        child: const MaterialApp(home: ClientLedgerScreen(clientId: 'c')),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return ledger;
}

/// The button at the bottom of a transaction page.
Future<void> _press(WidgetTester tester, String label) async {
  // The focused field would scroll itself back into view.
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
  final button = find.widgetWithText(ElevatedButton, label);
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

void main() {
  for (final (name, size) in const [('desktop', Size(1200, 900)), ('phone', Size(375, 812))]) {
    testWidgets('$name: balance, lines and forms fit', (tester) async {
      final ledger = await _open(tester, size);
      expect(find.text('Client owes us Tk 56,50,200.00'), findsOneWidget);
      expect(find.text('Tk 20,000.00 of advance MR0001 used on INV0001'), findsOneWidget);
      expect(find.text('Unused: Tk 30,000.00'), findsOneWidget);

      await tester.tap(find.text('Record advance'));
      await tester.pumpAndSettle();
      await _press(tester, 'Record advance');
      expect(find.text('Type the amount.'), findsOneWidget);
      expect(ledger.added, isEmpty);
      final amount = find.widgetWithText(TextField, 'Amount received (Tk)');
      await tester.enterText(amount, '12a');
      expect(tester.widget<TextField>(amount).controller!.text, '');
      await tester.enterText(amount, '1,234.50');
      expect(tester.widget<TextField>(amount).controller!.text, '1234.50');
      // The other bank account.
      await tester.ensureVisible(find.text('Switch account'));
      await tester.tap(find.text('Switch account'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('DME Dutch'));
      await tester.pumpAndSettle();
      expect(find.text('A/C 777'), findsOneWidget);
      // Products, as it is against nothing yet.
      await tester.ensureVisible(find.widgetWithText(TextField, 'Qty'));
      await tester.enterText(find.byType(TextFormField).first, 'X-ray film');
      await tester.enterText(find.widgetWithText(TextField, 'Qty'), '3');
      await _press(tester, 'Record advance');
      final e = ledger.added.single;
      expect((e.amount, e.kind, e.bankAccount!.accountNo, e.itemsText), (123450, LedgerKind.advance, '777', '3 × X-ray film'));
    });

    testWidgets('$name: an opening due keeps the whole old contract', (tester) async {
      final ledger = await _open(tester, size);
      await tester.tap(find.text('Add opening due'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Contract value (Tk)'), '35000');
      await tester.enterText(find.widgetWithText(TextField, 'Amount paid (Tk)'), '35000');
      await _press(tester, 'Record opening due');
      expect(find.text('Add the product they bought.'), findsOneWidget);
      expect(find.textContaining('nothing is due'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).first, 'Samsung HS40');
      await tester.enterText(find.widgetWithText(TextField, 'Amount paid (Tk)'), '20000');
      // It came by bank, into the other account.
      expect(find.text('Switch account'), findsNothing);
      await tester.ensureVisible(find.text('Cash'));
      await tester.tap(find.text('Cash'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bank transfer').last);
      await tester.pumpAndSettle();
      expect(find.text('A/C 1502436027001'), findsOneWidget);
      await tester.ensureVisible(find.text('Switch account'));
      await tester.tap(find.text('Switch account'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('DME Dutch'));
      await tester.pumpAndSettle();
      await _press(tester, 'Record opening due');
      final e = ledger.added.single;
      expect((e.amount, e.contractValue, e.priorPayments.single.amount, e.itemsText), (1500000, 3500000, 2000000, '1 × Samsung HS40'));
      expect((e.priorPayments.single.method, e.priorPayments.single.bankAccount?.accountNo), ('Bank transfer', '777'));
    });
  }

  testWidgets('an odd quotation number is warned about, not refused', (tester) async {
    final ledger = await _open(tester, const Size(1200, 1000));
    await tester.tap(find.text('Record advance'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Amount received (Tk)'), '10');
    await tester.tap(find.text('Nothing yet'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Quotation').last);
    await tester.pumpAndSettle();
    final no = find.widgetWithText(TextField, 'Quotation no.');
    await tester.enterText(no, 'DME/BRAC/26-27/256');
    await tester.pump();
    expect(find.textContaining('usually look like'), findsNothing);
    await tester.enterText(no, 'Q-256');
    await tester.pump();
    expect(find.textContaining('usually look like'), findsOneWidget);
    await _press(tester, 'Record advance');
    expect(ledger.added.single.linkNo, 'Q-256');
  });

  testWidgets('a waiting entry is not counted; the other role approves it', (tester) async {
    final ledger = await _open(tester, const Size(1200, 1000), vouchers: [_voucher()]);
    expect(find.text('Client owes us Tk 56,50,200.00'), findsOneWidget);
    expect(find.text('Tk 35,000.00'), findsOneWidget);
    expect(find.text('Tk 20,000.00, 01-Feb-2025, Cash'), findsOneWidget);
    await tester.tap(find.text('Approve'));
    await tester.pumpAndSettle();
    expect(ledger.reviewed.single, ('v', true, null));
    expect(find.text('Approve'), findsNothing);
  });

  testWidgets('nobody approves their own entry, nor their own role\'s', (tester) async {
    await _open(tester, const Size(1200, 1000), vouchers: [_voucher(by: 'me', role: 'accountant')]);
    expect(find.text('Approve'), findsNothing);
    expect(find.text('Withdraw'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await _open(tester, const Size(1200, 1000), vouchers: [_voucher(role: 'accountant')]);
    expect(find.text('Approve'), findsNothing);
    expect(find.text('Withdraw'), findsNothing);
    expect(find.textContaining('Waits for a manager or an admin'), findsOneWidget);
  });

  testWidgets('an advance can\'t be used beyond what is unused', (tester) async {
    final ledger = await _open(tester, const Size(1200, 900));
    await tester.tap(find.text('Use advance on old due'));
    await tester.pumpAndSettle();
    final amount = find.widgetWithText(TextField, 'Amount to use (Tk)');
    expect(find.text('30000.00'), findsOneWidget); // the unused part, not the whole due
    await tester.enterText(amount, '30000.01');
    await _press(tester, 'Use advance');
    expect(find.text('Only Tk 30,000.00 is left.'), findsOneWidget);
    await tester.enterText(amount, '10000');
    await _press(tester, 'Use advance');
    expect(ledger.used.single, ('a', 1000000));
  });

  testWidgets('a bill payment keeps the picked date, and the advance is offered', (tester) async {
    tester.view
      ..physicalSize = const Size(1200, 1400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final bills = _Bills();
    final ledger = _Ledger();
    await tester.pumpWidget(
      MultiRepositoryProvider(
        providers: [
          RepositoryProvider<BillsRepository>.value(value: bills),
          RepositoryProvider<LedgerRepository>.value(value: ledger),
          RepositoryProvider<ConfigRepository>.value(value: _Config()),
        ],
        child: BlocProvider<AuthBloc>(
          create: (_) => _Auth(AppRole.accountant),
          child: const MaterialApp(home: BillDetailScreen(billId: 'b')),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Record payment'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DateField));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Previous month'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('15'));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await _press(tester, 'Record payment');
    final now = DateTime.now();
    expect(bills.paid.single.paidOn, DateTime(now.year, now.month - 1, 15));

    await tester.tap(find.text('Use advance (Tk 30,000.00 available)'));
    await tester.pumpAndSettle();
    await _press(tester, 'Use advance');
    expect(ledger.used.single, ('a', 3000000));
  });

  testWidgets('a store keeper only reads', (tester) async {
    await _open(tester, const Size(1200, 900), role: AppRole.storeKeeper);
    expect(find.text('Record advance'), findsNothing);
    expect(find.text('Add opening due'), findsNothing);
    expect(find.text('Print statement'), findsOneWidget);
  });
}
