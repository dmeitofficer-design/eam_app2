// The phone layout around every page: room for the keyboard, the Portal
// section wheel and the Sales tab row.
import 'package:eam_platform/core/shell/app_shell.dart';
import 'package:eam_platform/features/auth/data/models/user_profile.dart';
import 'package:eam_platform/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:eam_platform/features/ledger/data/client_balance.dart';
import 'package:eam_platform/features/ledger/data/ledger_repository.dart';
import 'package:eam_platform/features/ledger/data/ledger_voucher.dart';
import 'package:eam_platform/features/ledger/presentation/ledgers_screen.dart';
import 'package:eam_platform/features/notifications/presentation/notifications_cubit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

class _Auth extends Cubit<AuthState> implements AuthBloc {
  _Auth(AppRole role) : super(AuthAuthenticated(UserProfile(id: 'me', role: role, createdAt: DateTime(2026))));
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Notes extends Cubit<NotificationsState> implements NotificationsCubit {
  _Notes() : super(const NotificationsState());
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Ledger extends Fake implements LedgerRepository {
  @override
  Future<List<LedgerVoucher>> waiting({String? billId}) async => [
        LedgerVoucher(
          id: 'v',
          kind: VoucherKind.advance,
          clientName: 'A',
          date: DateTime(2026),
          amount: 1,
          createdBy: 'x',
          createdRole: 'accountant',
          createdAt: DateTime(2026),
        ),
      ];
  @override
  Future<List<ClientBalance>> balances() async => [
        for (var i = 0; i < 12; i++)
          ClientBalance.fromJson({
            'client_id': 'c$i', 'client_code': 'CS000$i', 'name': 'Hospital $i', 'phone': '01711000001',
            'old_due': 125000, 'bills_due': 5525200.5, 'unpaid_bills': 2, 'advance': 30000, 'oldest_due': '2026-01-01',
          }),
      ];
}

/// A form with a field at its very end, like Add bill.
class _Form extends StatelessWidget {
  const _Form();
  @override
  Widget build(BuildContext context) => Scaffold(
        body: SingleChildScrollView(
          child: Column(children: [const SizedBox(height: 900), const TextField(key: Key('last')), TextButton(onPressed: () {}, child: const Text('Record'))]),
        ),
      );
}

Future<GoRouter> _open(WidgetTester tester, String at, {AppRole role = AppRole.manager}) async {
  tester.view
    ..physicalSize = const Size(360, 640)
    ..devicePixelRatio = 1
    ..padding = const FakeViewPadding(top: 24, bottom: 24)
    ..viewPadding = const FakeViewPadding(top: 24, bottom: 24);
  addTearDown(tester.view.reset);
  final router = GoRouter(
    initialLocation: at,
    routes: [
      ShellRoute(
        builder: (_, __, child) => AppShell(child: child),
        routes: [
          GoRoute(path: '/ledger', builder: (_, __) => const LedgersScreen()),
          for (final p in ['/dashboard', '/sales', '/quotations', '/challans', '/bills', '/inventory', '/notifications', '/approvals', '/profile'])
            GoRoute(path: p, builder: (_, __) => Scaffold(body: Text('page $p'))),
          GoRoute(path: '/purchases', builder: (_, __) => const _Form()),
        ],
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    RepositoryProvider<LedgerRepository>.value(
      value: _Ledger(),
      child: MultiBlocProvider(
        providers: [
          BlocProvider<AuthBloc>(create: (_) => _Auth(role)),
          BlocProvider<NotificationsCubit>(create: (_) => _Notes()),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

const _keyboard = 280.0;

Future<void> _type(WidgetTester tester, Finder field) async {
  await tester.showKeyboard(field);
  tester.view
    ..viewInsets = const FakeViewPadding(bottom: _keyboard)
    ..padding = const FakeViewPadding(top: 24);
  await tester.pumpAndSettle();
}

String _at(GoRouter r) => r.routerDelegate.currentConfiguration.uri.path;

void main() {
  testWidgets('the keyboard covers no field, and its room is taken once', (tester) async {
    await _open(tester, '/purchases');
    await tester.ensureVisible(find.byKey(const Key('last')));
    await _type(tester, find.byKey(const Key('last')));
    expect(tester.getRect(find.byType(SingleChildScrollView)).bottom, 640 - _keyboard);
    expect(tester.getRect(find.byKey(const Key('last'))).bottom, lessThanOrEqualTo(640 - _keyboard));
  });

  testWidgets('searching the ledger on a small phone: field and results stay on screen', (tester) async {
    await _open(tester, '/ledger');
    await _type(tester, find.byType(TextField));
    expect(tester.takeException(), isNull);
    final field = tester.getRect(find.byType(TextField));
    expect(field.top, greaterThan(100));
    expect(field.bottom, lessThan(640 - _keyboard));
    expect(find.text('Advance held'), findsNothing);
    await tester.enterText(find.byType(TextField), 'Hospital 7');
    await tester.pumpAndSettle();
    expect(find.text('Hospital 7').hitTestable(), findsWidgets);
    expect(tester.getRect(find.text('Hospital 7').last).bottom, lessThan(640 - _keyboard));

    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pumpAndSettle();
    expect(find.text('Advance held'), findsOneWidget);
  });

  testWidgets('hold the section name and slide to switch', (tester) async {
    final router = await _open(tester, '/sales');
    final title = find.text('Sales');
    var finger = await tester.startGesture(tester.getCenter(title));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(ListWheelScrollView), findsOneWidget);
    await finger.moveBy(const Offset(0, -40));
    await tester.pump();
    await finger.up();
    await tester.pumpAndSettle();
    expect(_at(router), '/purchases');
    expect(find.byType(ListWheelScrollView), findsNothing);

    // Down brings the one above; past the first it goes round.
    finger = await tester.startGesture(tester.getCenter(find.text('Purchases')));
    await tester.pump(const Duration(milliseconds: 600));
    await finger.moveBy(const Offset(0, 80));
    await tester.pump();
    await finger.up();
    await tester.pumpAndSettle();
    expect(_at(router), '/inventory');

    // Letting go without sliding stays; a tap still opens the menu.
    await tester.longPress(find.text('Inventory'));
    await tester.pumpAndSettle();
    expect(_at(router), '/inventory');
    await tester.tap(find.text('Inventory'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sales'));
    await tester.pumpAndSettle();
    expect(_at(router), '/sales');
  });

  /// Holds a bottom bar button, slides [dy] and lets go; the wheel's rect.
  Future<Rect> hold(WidgetTester tester, String button, double dy) async {
    final finger = await tester.startGesture(tester.getCenter(find.text(button).last));
    await tester.pump(const Duration(milliseconds: 600));
    final wheel = tester.getRect(find.byType(ListWheelScrollView));
    await finger.moveBy(Offset(0, dy));
    await tester.pump();
    await finger.up();
    await tester.pumpAndSettle();
    expect(find.byType(ListWheelScrollView), findsNothing);
    return wheel;
  }

  testWidgets('hold Portal in the bottom bar and slide up', (tester) async {
    final router = await _open(tester, '/dashboard');
    final wheel = await hold(tester, 'Portal', -40);
    expect(_at(router), '/purchases');
    expect(wheel.left, greaterThanOrEqualTo(0));
    expect(wheel.right, lessThanOrEqualTo(360));
    await hold(tester, 'Portal', 0);
    expect(_at(router), '/purchases');
    await hold(tester, 'Portal', -40);
    expect(_at(router), '/inventory');
    router.go('/dashboard');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Portal'));
    await tester.pumpAndSettle();
    expect(_at(router), '/sales');
  });

  testWidgets('hold Menu: its pages by role, back returns, no slide opens the menu', (tester) async {
    final router = await _open(tester, '/dashboard');
    final wheel = await hold(tester, 'Menu', -40);
    expect(wheel.right, lessThanOrEqualTo(360));
    expect(find.text('page /notifications'), findsOneWidget);
    await hold(tester, 'Menu', -40); // already there: not opened twice
    router.pop();
    await tester.pumpAndSettle();
    expect(find.text('page /dashboard'), findsOneWidget);
    await hold(tester, 'Menu', -80);
    expect(find.text('page /profile'), findsOneWidget);
    router.pop();
    await tester.pumpAndSettle();
    await hold(tester, 'Menu', 0);
    expect(find.text('Settings & account'), findsOneWidget);
  });

  testWidgets('an admin gets Approvals on the Menu wheel', (tester) async {
    await _open(tester, '/dashboard', role: AppRole.admin);
    await hold(tester, 'Menu', -80);
    expect(find.text('page /approvals'), findsOneWidget);
  });

  testWidgets('a hold the system takes over switches nothing', (tester) async {
    final router = await _open(tester, '/sales');
    final finger = await tester.startGesture(tester.getCenter(find.text('Sales')));
    await tester.pump(const Duration(milliseconds: 600));
    await finger.moveBy(const Offset(0, 40));
    await tester.pump();
    await finger.cancel();
    await tester.pumpAndSettle();
    expect(find.byType(ListWheelScrollView), findsNothing);
    expect(_at(router), '/sales');
  });

  testWidgets('the tab row shows that there is more, and scrolls to the open tab', (tester) async {
    final router = await _open(tester, '/sales');
    final more = find.byIcon(Icons.chevron_right_rounded), back = find.byIcon(Icons.chevron_left_rounded);
    expect(more, findsOneWidget);
    expect(back, findsNothing);
    for (var i = 0; i < 4 && more.evaluate().isNotEmpty; i++) {
      await tester.tap(more);
      await tester.pumpAndSettle();
    }
    expect(more, findsNothing);
    expect(back, findsOneWidget);
    await tester.tap(find.text('Ledger'));
    await tester.pumpAndSettle();
    expect(_at(router), '/ledger');
    router.go('/sales');
    await tester.pumpAndSettle();
    expect(tester.getRect(find.text('Overview')).left, greaterThan(0));
  });
}
