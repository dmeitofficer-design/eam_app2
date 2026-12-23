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
import 'package:eam_platform/features/ledger/data/client_ledger.dart';
import 'package:eam_platform/features/ledger/data/ledger_repository.dart';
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

class _Bills extends Fake implements BillsRepository {
  final paid = <BillPayment>[];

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
      );

  @override
  Future<void> add(String clientId, LedgerEntry e) async => added.add(e);

  @override
  Future<void> useAdvance(String advanceId, {String? billId, required int amount}) async => used.add((advanceId, amount));
}

Future<_Ledger> _open(WidgetTester tester, Size size, {AppRole role = AppRole.accountant}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final ledger = _Ledger();
  await tester.pumpWidget(
    MultiRepositoryProvider(
      providers: [
        RepositoryProvider<ClientsRepository>.value(value: _Clients()),
        RepositoryProvider<ChallansRepository>.value(value: _Challans()),
        RepositoryProvider<LedgerRepository>.value(value: ledger),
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

void main() {
  for (final (name, size) in const [('desktop', Size(1200, 900)), ('phone', Size(375, 812))]) {
    testWidgets('$name: balance, lines and forms fit', (tester) async {
      final ledger = await _open(tester, size);
      expect(find.text('Client owes us Tk 56,50,200.00'), findsOneWidget);
      expect(find.text('Tk 20,000.00 of advance MR0001 used on INV0001'), findsOneWidget);
      expect(find.text('Unused: Tk 30,000.00'), findsOneWidget);

      await tester.tap(find.text('Record advance'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Type the amount.'), findsOneWidget);
      expect(ledger.added, isEmpty);
      await tester.enterText(find.widgetWithText(TextField, 'Amount (Tk)'), '1,234.50');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(ledger.added.single.amount, 123450);
      expect(ledger.added.single.kind, LedgerKind.advance);
    });
  }

  testWidgets('an advance can\'t be used beyond what is unused', (tester) async {
    final ledger = await _open(tester, const Size(1200, 900));
    await tester.tap(find.text('Use advance on old due'));
    await tester.pumpAndSettle();
    final amount = find.widgetWithText(TextField, 'Amount to use (Tk)');
    expect(find.text('30000.00'), findsOneWidget); // the unused part, not the whole due
    await tester.enterText(amount, '30000.01');
    await tester.tap(find.text('Use advance'));
    await tester.pumpAndSettle();
    expect(find.text('Only Tk 30,000.00 is left.'), findsOneWidget);
    await tester.enterText(amount, '10000');
    await tester.tap(find.text('Use advance'));
    await tester.pumpAndSettle();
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
    await tester.tap(find.widgetWithText(ElevatedButton, 'Record payment'));
    await tester.pumpAndSettle();
    final now = DateTime.now();
    expect(bills.paid.single.paidOn, DateTime(now.year, now.month - 1, 15));

    await tester.tap(find.text('Use advance (Tk 30,000.00 available)'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ElevatedButton, 'Use advance'));
    await tester.pumpAndSettle();
    expect(ledger.used.single, ('a', 3000000));
  });

  testWidgets('a store keeper only reads', (tester) async {
    await _open(tester, const Size(1200, 900), role: AppRole.storeKeeper);
    expect(find.text('Record advance'), findsNothing);
    expect(find.text('Add opening due'), findsNothing);
    expect(find.text('Print statement'), findsOneWidget);
  });
}
