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

    await tester.tap(find.text('Save settings'));
    await tester.pump();
    expect(repo.saved?.letterheadTopMm, 55);
    expect(repo.saved?.bankBranch, CompanySettings.fallback.bankBranch);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });
}
