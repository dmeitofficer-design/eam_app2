// Sales Overview, Challans and Bills: the figures, statuses and the
// delete-request note an approver acts on.

import 'dart:async';
import 'dart:typed_data';

import 'package:eam_platform/core/shell/portal.dart';
import 'package:eam_platform/core/theme/app_theme.dart';
import 'package:eam_platform/features/auth/data/models/user_profile.dart';
import 'package:eam_platform/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:eam_platform/features/bills/data/models/bill.dart';
import 'package:eam_platform/features/bills/data/repositories/bills_repository.dart';
import 'package:eam_platform/features/bills/presentation/screens/bills_screen.dart';
import 'package:eam_platform/features/challans/data/models/delivery_challan.dart';
import 'package:eam_platform/features/challans/data/repositories/challans_repository.dart';
import 'package:eam_platform/features/challans/presentation/screens/challan_detail_screen.dart';
import 'package:eam_platform/features/challans/presentation/screens/challans_screen.dart';
import 'package:eam_platform/features/ledger/data/client_ledger.dart';
import 'package:eam_platform/features/ledger/data/ledger_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

Bill _bill(int n, String client, {num paid = 0, String approval = 'approved'}) => Bill.fromJson({
      'id': 'b$n',
      'bill_no': 'INV000$n',
      'bill_date': n == 1 ? '2026-11-05' : '2026-12-05',
      'client_name': client,
      'client_address': 'Dhaka',
      'approval_status': approval,
      'bill_items': [
        {'line_no': 1, 'description': 'X-ray machine', 'qty': 1, 'unit_price': 1000},
      ],
      'bill_payments': [
        if (paid > 0) {'id': 'p$n', 'paid_on': '2026-12-06', 'amount': paid, 'method': 'Cash'},
      ],
    });

DeliveryChallan _challan(int n, {bool deleteAsked = false}) => DeliveryChallan.fromJson({
      'id': 'c$n',
      'challan_no': 'CN000$n',
      'challan_date': '2026-12-05',
      'client_name': 'Clinic $n',
      'client_address': 'Dhaka',
      'delivery_address': 'Dhaka',
      'approval_status': 'approved',
      'delete_requested_at': deleteAsked ? '2026-12-06T00:00:00Z' : null,
      'delete_requested_by_name': 'Sabbir',
      'delete_reason': 'Entered twice',
      'delivery_challan_items': [
        {'id': 'i$n', 'line_no': 1, 'description': 'X-ray machine', 'qty': 2, 'unit': 'Pcs'},
      ],
    });

class _Bills implements BillsRepository {
  @override
  Future<List<Bill>> getBills({bool refresh = true}) async => [
        _bill(2, 'Labaid', paid: 400),
        _bill(5, 'Popular', paid: 1000),
        _bill(4, 'Meghna', approval: 'pending'),
        _bill(1, 'Sheba'),
      ];
  @override
  Future<Map<String, Billed>> billed(List<String> ids) async =>
      {'i1': const Billed(2, 'INV0001'), 'i2': const Billed(1, 'INV0002')};
  @override
  Future<Uint8List> challanPdf(DeliveryChallan c) => Completer<Uint8List>().future;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Challans implements ChallansRepository {
  @override
  Future<List<DeliveryChallan>> getChallans({bool refresh = true}) async => [_challan(1), _challan(2), _challan(3)];
  @override
  Future<DeliveryChallan> getChallan(String id) async => _challan(3, deleteAsked: true);
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Ledger implements LedgerRepository {
  @override
  Future<List<LedgerEntry>> all({bool refresh = true}) async =>
      [LedgerEntry(id: 'e', kind: LedgerKind.openingDue, date: DateTime(2026), amount: 50000)];
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Auth extends Cubit<AuthState> implements AuthBloc {
  _Auth()
      : super(
          AuthAuthenticated(
            UserProfile(id: 'u', fullName: 'Rafiq', email: 'r@x.com', role: AppRole.superAdmin, createdAt: DateTime(2025)),
          ),
        );
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

Future<void> _show(WidgetTester t, Widget page) async {
  await t.pumpWidget(
    MultiRepositoryProvider(
      providers: [
        RepositoryProvider<BillsRepository>.value(value: _Bills()),
        RepositoryProvider<ChallansRepository>.value(value: _Challans()),
        RepositoryProvider<LedgerRepository>.value(value: _Ledger()),
      ],
      child: BlocProvider<AuthBloc>.value(value: _Auth(), child: MaterialApp(theme: AppTheme.light(), home: page)),
    ),
  );
  await t.pump();
  await t.pump(const Duration(milliseconds: 100));
}

void main() {
  testWidgets('Overview adds unpaid bills and old dues', (t) async {
    await _show(t, const SalesOverviewScreen());
    // 600 + 1,000 of approved bills, and 500 of old dues.
    expect(find.text('Tk 2,100.00'), findsOneWidget);
    expect(find.text('Tk 1,600.00'), findsOneWidget);
    expect(find.text('2 bills not fully paid'), findsOneWidget);
    expect(find.text('Tk 500.00'), findsOneWidget);
    expect(find.text('1 bill'), findsOneWidget);
  });

  testWidgets('Bills say what is owed, by month, and filter', (t) async {
    await _show(t, const BillsScreen());
    expect(find.text('Tk 1,600.00 owed'), findsOneWidget);
    expect(find.text('Tk 600.00 owed'), findsOneWidget);
    expect(find.text('Paid'), findsOneWidget);
    expect(find.text('December 2026'), findsOneWidget);
    await t.tap(find.text('Awaiting approval (1)'));
    await t.pump();
    expect(find.text('Meghna'), findsOneWidget);
    expect(find.text('Labaid'), findsNothing);
  });

  testWidgets('Challans say how far they are billed; reset is in the menu', (t) async {
    await _show(t, const ChallansScreen());
    expect(find.text('2 to bill'), findsOneWidget);
    for (final s in ['Billed', 'Partly billed', 'Not billed']) {
      expect(find.text(s), findsOneWidget);
    }
    expect(find.text('Reset all challans'), findsNothing);
    await t.tap(find.byTooltip('More'));
    await t.pumpAndSettle();
    expect(find.text('Reset all challans'), findsOneWidget);
  });

  // The app theme makes buttons full width; in a Row that broke the whole page.
  testWidgets('A challan with a delete request shows both answers', (t) async {
    await _show(t, const ChallanDetailScreen(challanId: 'c3'));
    expect(t.takeException(), isNull);
    expect(find.text('By Sabbir: Entered twice'), findsOneWidget);
    expect(find.text('Keep it'), findsOneWidget);
    expect(find.text('Delete'), findsOneWidget);
  });
}
