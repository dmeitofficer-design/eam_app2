import 'package:eam_platform/features/approvals/data/models/deletion_request.dart';
import 'package:eam_platform/features/approvals/data/repositories/approvals_repository.dart';
import 'package:eam_platform/features/approvals/presentation/screens/approvals_screen.dart';
import 'package:eam_platform/features/auth/data/models/user_profile.dart';
import 'package:eam_platform/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:eam_platform/features/clients/data/models/hospital_client.dart';
import 'package:eam_platform/features/clients/presentation/bloc/clients_bloc.dart';
import 'package:eam_platform/features/notifications/presentation/notifications_cubit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

class _Auth extends Cubit<AuthState> implements AuthBloc {
  _Auth(AppRole role) : super(AuthAuthenticated(UserProfile(id: 'me', role: role, createdAt: DateTime(2025))));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Notifications extends Cubit<NotificationsState> implements NotificationsCubit {
  _Notifications() : super(const NotificationsState());

  @override
  Future<void> refresh() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Clients extends Cubit<ClientsState> implements ClientsBloc {
  _Clients() : super(const ClientsState());

  @override
  void add(ClientsEvent event) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Repo implements ApprovalsRepository {
  final calls = <String>[];

  @override
  Future<List<HospitalClient>> fetchPendingClients({bool refresh = true}) async => [
        HospitalClient.fromJson(const {
          'id': 'c1',
          'name': 'Brac Healthcare Siddheswari Branch With A Long Name',
          'address': 'Road 3',
          'district': 'Dhaka',
          'division': 'Dhaka',
          'facility_type': 'Hospital',
          'contact_person_name': 'A',
          'contact_person_designation': 'Manager',
          'contact_person_phone': '0',
          'created_at': '2026-12-22T09:40:00Z',
          'approval_status': 'pending',
        }),
      ];

  @override
  Future<List<PendingMachine>> fetchPendingMachines({bool refresh = true}) async => const [];

  @override
  Future<List<DeletionRequest>> fetchDeletionRequests({bool refresh = true}) async => [
        DeletionRequest(
          id: 'd1',
          targetTable: 'engineers',
          targetId: 'e1',
          targetLabel: 'Kamal Hossain',
          status: 'rejected',
          requestedBy: 'me',
          createdAt: DateTime(2026, 12, 20),
        ),
      ];

  @override
  Future<void> reviewClient(String id, {required bool approve, String? reason}) async =>
      calls.add('$id approve=$approve reason=$reason');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  Future<_Repo> pump(WidgetTester tester, AppRole role) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 740);
    addTearDown(tester.view.reset);
    final repo = _Repo();
    await tester.pumpWidget(
      RepositoryProvider<ApprovalsRepository>.value(
        value: repo,
        child: MultiBlocProvider(
          providers: [
            BlocProvider<AuthBloc>(create: (_) => _Auth(role)),
            BlocProvider<NotificationsCubit>(create: (_) => _Notifications()),
            BlocProvider<ClientsBloc>(create: (_) => _Clients()),
          ],
          child: const MaterialApp(home: ApprovalsScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return repo;
  }

  testWidgets('approve and reject reach the repository; cancel does not', (tester) async {
    final repo = await pump(tester, AppRole.superAdmin);
    expect(find.text('Client · Dhaka · Hospital'), findsOneWidget);

    await tester.tap(find.text('Reject'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(repo.calls, isEmpty);

    await tester.tap(find.text('Reject'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Duplicate');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Reject'));
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(repo.calls, ['c1 approve=false reason=Duplicate']);

    await tester.tap(find.text('Approve'));
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(repo.calls.last, 'c1 approve=true reason=null');
  });

  testWidgets('an admin sees their decided request without an empty reviewer', (tester) async {
    await pump(tester, AppRole.admin);
    expect(find.text('Engineer'), findsOneWidget);
    expect(find.text('Rejected'), findsOneWidget);
  });
}
