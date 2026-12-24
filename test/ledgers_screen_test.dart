import 'package:eam_platform/features/auth/data/models/user_profile.dart';
import 'package:eam_platform/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:eam_platform/features/ledger/data/client_balance.dart';
import 'package:eam_platform/features/ledger/data/ledger_repository.dart';
import 'package:eam_platform/features/ledger/data/ledger_voucher.dart';
import 'package:eam_platform/features/ledger/presentation/ledgers_screen.dart';
import 'package:eam_platform/features/ledger/presentation/voucher_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

class _Auth extends Cubit<AuthState> implements AuthBloc {
  _Auth() : super(AuthAuthenticated(UserProfile(id: 'me', fullName: 'Me', role: AppRole.accountant, createdAt: DateTime(2026))));
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

LedgerVoucher _waits(String id, String role) => LedgerVoucher(
      id: id,
      kind: VoucherKind.advance,
      clientName: 'Client $id',
      date: DateTime(2026, 12, 24),
      amount: 100,
      createdBy: 'x',
      createdRole: role,
      createdAt: DateTime(2026, 12, 24),
    );

class _Ledger extends Fake implements LedgerRepository {
  _Ledger({this.fail = false});
  bool fail;
  int loads = 0;
  List<LedgerVoucher> vouchers = const [];

  @override
  Future<List<LedgerVoucher>> waiting({String? billId}) async => vouchers;

  @override
  Future<List<ClientBalance>> balances() async {
    loads++;
    if (fail) throw Exception('offline');
    return [
      ClientBalance.fromJson(const {
        'client_id': 'c1', 'client_code': 'CS0001', 'name': 'Jhilmil Hospital & Diagnostic Centre, Keraniganj', 'phone': '01711000001',
        'old_due': 125000, 'bills_due': 5525200.5, 'unpaid_bills': 2, 'advance': 30000, 'oldest_due': '2026-01-01',
      }),
      ClientBalance.fromJson(const {
        'client_id': 'c2', 'client_code': 'CS0002', 'name': 'Alpha Clinic', 'phone': '01711000002',
        'old_due': 0, 'bills_due': 900, 'unpaid_bills': 1, 'advance': 0, 'oldest_due': '2025-06-01',
      }),
      ClientBalance.fromJson(const {
        'client_id': 'c3', 'client_code': 'CS0003', 'name': 'Beta Care', 'phone': null,
        'old_due': 0, 'bills_due': 0, 'unpaid_bills': 0, 'advance': 50000, 'oldest_due': null,
      }),
      ClientBalance.fromJson(const {
        'client_id': 'c4', 'client_code': 'CS0004', 'name': 'Settled Hospital', 'phone': '',
        'old_due': 0, 'bills_due': 0, 'unpaid_bills': 0, 'advance': 0, 'oldest_due': null,
      }),
      ClientBalance.fromJson(const {
        'client_id': null, 'client_code': null, 'name': 'Removed Client', 'phone': null,
        'old_due': 0, 'bills_due': 70, 'unpaid_bills': 1, 'advance': 0, 'oldest_due': '2026-12-01',
      }),
    ];
  }
}

Future<_Ledger> _open(WidgetTester tester, Size size, {BalanceFilter filter = BalanceFilter.due, bool fail = false, List<LedgerVoucher> vouchers = const []}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final ledger = _Ledger(fail: fail)..vouchers = vouchers;
  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (_, __) => LedgersScreen(filter: filter)),
      GoRoute(path: '/ledger/waiting', builder: (_, __) => const WaitingScreen()),
      GoRoute(path: '/bills', builder: (_, __) => const Scaffold(body: Text('bills page'))),
      GoRoute(path: '/clients/:id/ledger', builder: (_, s) => Scaffold(body: Text('ledger of ${s.pathParameters['id']}'))),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    RepositoryProvider<LedgerRepository>.value(
      value: ledger,
      child: BlocProvider<AuthBloc>(create: (_) => _Auth(), child: MaterialApp.router(routerConfig: router)),
    ),
  );
  await tester.pumpAndSettle();
  return ledger;
}

void main() {
  test('order: highest amount, oldest due, name', () async {
    final all = await _Ledger().balances();
    List<String?> ids(BalanceFilter f, BalanceSort s, [String q = '']) => [for (final b in pickBalances(all, f, s, q)) b.clientId];
    expect(ids(BalanceFilter.due, BalanceSort.amount), ['c1', 'c2', null]);
    expect(ids(BalanceFilter.due, BalanceSort.oldest), ['c2', 'c1', null]);
    expect(ids(BalanceFilter.advance, BalanceSort.amount), ['c3', 'c1']);
    expect(ids(BalanceFilter.all, BalanceSort.name), ['c2', 'c3', 'c1', null, 'c4']);
    expect(ids(BalanceFilter.all, BalanceSort.name, ' cs0003 '), ['c3']);
  });

  for (final (name, size) in const [('desktop', Size(1200, 900)), ('phone', Size(375, 812))]) {
    testWidgets('$name: totals, filters, search and opening a client', (tester) async {
      final ledger = await _open(tester, size);
      expect(find.text('Tk 56,51,170.50'), findsOneWidget);
      expect(find.text('Due · 3 clients'), findsOneWidget);
      expect(find.text('Tk 30,000.00'), findsOneWidget);
      expect(find.text('56,20,200.50 due'), findsOneWidget);
      expect(find.text('Beta Care'), findsNothing);

      await tester.tap(find.text('Advance held (2)'));
      await tester.pumpAndSettle();
      expect(find.text('Beta Care'), findsOneWidget);
      expect(find.text('Alpha Clinic'), findsNothing);

      await tester.tap(find.text('All clients (5)'));
      await tester.enterText(find.byType(TextField), '000002');
      await tester.pumpAndSettle();
      expect(find.text('Beta Care'), findsNothing);
      await tester.tap(find.text('Alpha Clinic'));
      await tester.pumpAndSettle();
      expect(find.text('ledger of c2'), findsOneWidget);

      // Coming back reloads, so a payment just recorded shows.
      tester.state<NavigatorState>(find.byType(Navigator).last).pop();
      await tester.pumpAndSettle();
      expect(ledger.loads, 2);
    });
  }

  testWidgets('starts at advances; bills without a client open Bills', (tester) async {
    await _open(tester, const Size(1200, 900), filter: BalanceFilter.advance);
    expect(find.text('Beta Care'), findsOneWidget);
    await tester.tap(find.text('Due (3)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Removed Client'));
    await tester.pumpAndSettle();
    expect(find.text('bills page'), findsOneWidget);
  });

  testWidgets('waiting transactions are one tap away, mine to approve first', (tester) async {
    await _open(tester, const Size(1200, 900), vouchers: [_waits('1', 'accountant'), _waits('2', 'manager')]);
    await tester.tap(find.text('2 transactions wait for approval, 1 for you'));
    await tester.pumpAndSettle();
    expect(find.text('For you to approve (1)'), findsOneWidget);
    expect(find.text('Waiting for someone else (1)'), findsOneWidget);
    expect(tester.getTopLeft(find.text('Client 2')).dy, lessThan(tester.getTopLeft(find.text('Client 1')).dy));
    expect(find.text('Approve'), findsOneWidget);
  });

  testWidgets('a failed load can be tried again', (tester) async {
    final ledger = await _open(tester, const Size(375, 812), fail: true);
    ledger.fail = false;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Jhilmil'), findsOneWidget);
  });
}
