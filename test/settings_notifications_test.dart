import 'package:supabase_flutter/supabase_flutter.dart' show RealtimeChannel;
import 'package:eam_platform/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:eam_platform/features/auth/data/models/user_profile.dart';
import 'package:eam_platform/features/approvals/data/repositories/approvals_repository.dart';
// Company settings (letterhead marks, save) and the notifications list.

import 'package:eam_platform/core/theme/app_theme.dart';
import 'package:eam_platform/features/bills/data/models/company_settings.dart';
import 'package:eam_platform/features/bills/data/repositories/bills_repository.dart';
import 'package:eam_platform/features/bills/presentation/screens/company_settings_page.dart';
import 'package:eam_platform/features/notifications/data/notifications_repository.dart';
import 'package:eam_platform/features/notifications/presentation/notifications_cubit.dart';
import 'package:eam_platform/features/notifications/presentation/notifications_screen.dart';
import 'package:eam_platform/features/notifications/presentation/push_notifications.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

class _Bills implements BillsRepository {
  CompanySettings? saved;
  @override
  Future<CompanySettings> getSettings({bool refresh = true}) async => CompanySettings.fallback;
  @override
  Future<void> saveSettings(CompanySettings s) async => saved = s;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Push implements PushNotifications {
  @override
  bool get webNeedsPermission => false;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Auth extends Cubit<AuthState> implements AuthBloc {
  _Auth() : super(AuthAuthenticated(UserProfile(id: 'me', role: AppRole.manager, createdAt: DateTime(2026))));
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Approvals implements ApprovalsRepository {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _NotesRepo implements NotificationsRepository {
  _NotesRepo(this.items);
  final List<AppNotification> items;
  final cleared = <String>[];
  bool fail = false;
  @override
  Future<List<AppNotification>> fetchRecent({int limit = 50}) async => items;
  @override
  RealtimeChannel watchInserts(String userId, void Function() onInsert) => _Channel();
  @override
  Future<void> unwatch(RealtimeChannel channel) async {}
  @override
  Future<void> clear(String id) async {
    if (fail) return Future.delayed(const Duration(milliseconds: 50), () => throw Exception('offline'));
    cleared.add(id);
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Channel extends Fake implements RealtimeChannel {}

class _Notes extends Cubit<NotificationsState> implements NotificationsCubit {
  _Notes(List<AppNotification> items) : super(NotificationsState(items: items));
  int cleared = 0;
  @override
  Future<void> refresh() async {}
  @override
  Future<void> clearAll() async => cleared++;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  test('notifications are grouped by calendar day', () {
    final now = DateTime(2027, 1, 1, 0, 30);
    expect(notificationDay(DateTime(2027, 1, 1, 0, 5), now), 'Today');
    expect(notificationDay(DateTime(2026, 12, 31, 23, 59), now), 'Yesterday');
    expect(notificationDay(DateTime(2026, 12, 30, 23, 59), now), 'Earlier');
  });

  testWidgets('a swipe clears one; it comes back when the server refuses', (tester) async {
    AppNotification note(String id, int day) =>
        AppNotification(id: id, title: 'Note $id', isRead: false, createdAt: DateTime(2026, 1, day));
    final repo = _NotesRepo([note('new', 3), note('mid', 2), note('old', 1)]);
    final cubit = NotificationsCubit(repository: repo, approvals: _Approvals(), authBloc: _Auth());
    await tester.pumpWidget(
      RepositoryProvider<PushNotifications>.value(
        value: _Push(),
        child: BlocProvider<NotificationsCubit>.value(
          value: cubit,
          child: MaterialApp(theme: AppTheme.light(), home: const NotificationsScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.drag(find.text('Note mid'), const Offset(-600, 0));
    await tester.pumpAndSettle();
    expect(repo.cleared, ['mid']);
    // A list fetched before the delete still has it.
    await cubit.refresh();
    await tester.pumpAndSettle();
    expect(find.text('Note mid'), findsNothing);
    expect(cubit.state.unread, 2);

    repo.fail = true;
    await tester.drag(find.text('Note new'), const Offset(600, 0));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    expect([for (final n in cubit.state.items) n.id], ['new', 'old']);
    expect(find.text('Note new'), findsOneWidget);
    await cubit.close();
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  testWidgets('Clear all asks first', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final cubit = _Notes([
      AppNotification(
        id: '1',
        title: 'Challan DME-0142 awaiting approval',
        body: 'Brac Healthcare Siddheswari Branch With A Long Name, from Sabbir',
        link: '/challans',
        isRead: false,
        createdAt: DateTime(2026, 1, 28, 11, 45),
      ),
    ]);
    await tester.pumpWidget(
      RepositoryProvider<PushNotifications>.value(
        value: _Push(),
        child: BlocProvider<NotificationsCubit>.value(
          value: cubit,
          child: MaterialApp(theme: AppTheme.light(), home: const NotificationsScreen()),
        ),
      ),
    );
    expect(find.text('Earlier'), findsOneWidget);
    expect(find.text('28 Jan, 11:45 AM'), findsOneWidget);

    Future<void> clear(String answer) async {
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clear all'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(answer));
      await tester.pumpAndSettle();
    }

    await clear('Cancel');
    expect(cubit.cleared, 0);
    await clear('Clear all');
    expect(cubit.cleared, 1);
  });

  testWidgets('Letterhead marks follow the typed room, and it is saved', (tester) async {
    tester.view.physicalSize = const Size(360, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = _Bills();
    await tester.pumpWidget(
      RepositoryProvider<BillsRepository>.value(
        value: repo,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Builder(
            builder: (c) => TextButton(
              onPressed: () => Navigator.push(
                c,
                MaterialPageRoute<void>(builder: (_) => const CompanySettingsPage()),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('40 mm'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Header room'), '55');
    await tester.pump();
    expect(find.text('55 mm'), findsOneWidget);

    // A second bank account needs its details, then is saved with the rest.
    Future<void> tap(String label) async {
      await tester.ensureVisible(find.text(label));
      await tester.pump();
      await tester.tap(find.text(label));
      await tester.pump();
    }

    await tap('Add bank account');
    await tap('Update settings');
    expect(repo.saved, isNull);
    ScaffoldMessenger.of(tester.element(find.byType(CompanySettingsPage))).clearSnackBars(); // it covers the button
    await tester.pumpAndSettle();
    for (final (label, value) in [
      ('Account name', 'DME Dutch'),
      ('Account no.', '777'),
      ('Bank name', 'Dutch-Bangla Bank'),
      ('Branch (needed only on bills)', 'Banani'),
      ('Routing no. / Swift code (needed only on bills)', '090'),
    ]) {
      await tester.enterText(find.widgetWithText(TextField, label).last, value);
    }
    await tap('Print this one on bills');
    await tap('Update settings');
    expect((repo.saved?.bankAccountNo, repo.saved?.otherAccounts.single.accountNo), ('777', CompanySettings.fallback.bankAccountNo));
    expect(repo.saved?.letterheadTopMm, 55);
    expect((repo.saved?.bankBranch, repo.saved?.otherAccounts.single.branch), ('Banani', CompanySettings.fallback.bankBranch));
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });
}
