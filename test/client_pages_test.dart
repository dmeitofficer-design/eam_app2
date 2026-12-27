// The client list and one client's page: what they say, and that a small
// phone holds them (letters of the test font are twice as wide as real ones).
import 'package:eam_platform/features/approvals/data/models/approval_status.dart';
import 'package:eam_platform/features/approvals/data/repositories/approvals_repository.dart';
import 'package:eam_platform/features/auth/data/models/user_profile.dart';
import 'package:eam_platform/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:eam_platform/features/challans/data/models/delivery_challan.dart';
import 'package:eam_platform/features/challans/data/repositories/challans_repository.dart';
import 'package:eam_platform/features/clients/data/models/hospital_client.dart';
import 'package:eam_platform/features/clients/data/models/service_entry.dart';
import 'package:eam_platform/features/clients/data/repositories/clients_repository.dart';
import 'package:eam_platform/features/clients/presentation/bloc/clients_bloc.dart';
import 'package:eam_platform/features/clients/presentation/screens/client_detail_screen.dart';
import 'package:eam_platform/features/clients/presentation/screens/clients_screen.dart';
import 'package:eam_platform/features/clients/presentation/screens/installed_machines.dart';
import 'package:eam_platform/features/ledger/data/client_ledger.dart';
import 'package:eam_platform/features/ledger/data/ledger_repository.dart';
import 'package:eam_platform/features/machines/data/models/engineer.dart';
import 'package:eam_platform/features/machines/data/models/installed_machine.dart';
import 'package:eam_platform/features/machines/presentation/bloc/machines_bloc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

class _Auth extends Cubit<AuthState> implements AuthBloc {
  _Auth() : super(AuthAuthenticated(UserProfile(id: 'me', role: AppRole.admin, createdAt: DateTime(2026))));
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Clients extends Cubit<ClientsState> implements ClientsBloc {
  _Clients()
      : super(ClientsState(
            clients: _list,
            total: 214,
            machines: const [],
            sort: _sort,
            stats: {for (final (i, c) in _list.indexed) c.id: (total: 6 - i % 5, expired: i % 3)}));
  @override
  void add(ClientsEvent e) => sent.add(e);
  final sent = <ClientsEvent>[];
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Machines extends Cubit<MachinesState> implements MachinesBloc {
  _Machines() : super(MachinesLoaded(_machines));
  @override
  void add(MachinesEvent e) {}
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _CRepo extends Fake implements ClientsRepository {
  @override
  Future<HospitalClient> getClientById(String id) async => _list.first;
  @override
  Future<List<ServiceEntry>> getServiceHistory(String id) async => [
        ServiceEntry(
            kind: 'visit',
            date: DateTime(2026, 12, 3),
            staff: const ['Rakibul Islam'],
            title: 'Tube warm-up fault',
            status: 'completed',
            jobType: 'Servicing',
            report: 'Replaced the HV cable and calibrated the collimator'),
        ServiceEntry(
            kind: 'job',
            date: DateTime(2026, 9, 14),
            staff: const ['Tanvir Ahmed'],
            title: 'Yearly calibration',
            status: 'completed'),
      ];
}

class _LRepo extends Fake implements LedgerRepository {
  @override
  Future<ClientLedger> forClient(String id) async => ClientLedger(const [], const []);
}

class _ChRepo extends Fake implements ChallansRepository {
  @override
  Future<List<DeliveryChallan>> getForClient(String id) async => [];
}

class _ARepo extends Fake implements ApprovalsRepository {}

const _sort = ClientSort.warrantyExpired;
HospitalClient _c(int i, String name, String dist, DivisionType d, FacilityType f,
        {String genre = '', ApprovalStatus s = ApprovalStatus.approved}) =>
    HospitalClient(
        id: 'c$i',
        clientCode: 'CS00${40 + i}',
        name: name,
        address: 'House 12, Road 5, Dhanmondi',
        district: dist,
        genre: genre,
        division: d,
        facilityType: f,
        contactPersonName: 'Dr. Farhana Rahman',
        contactPersonDesignation: 'Head of Radiology',
        contactPersonPhone: '01711-204588',
        createdAt: DateTime(2025, 3, 4),
        createdByName: 'Md. Mehedi Hasan',
        updatedByName: 'Md. Mehedi Hasan',
        updatedAt: DateTime(2026, 11, 20),
        approvalStatus: s,
        latitude: 23.74612,
        longitude: 90.37421,
        locationSetBy: 'Md. Mehedi Hasan');
final _list = [
  _c(1, 'Al-Shifa Diagnostic & Imaging Center', 'Dhaka', DivisionType.dhaka, FacilityType.diagnosticCenter,
      genre: 'Private'),
  _c(2, 'Bogura Shaheed Memorial Hospital', 'Bogura', DivisionType.rajshahi, FacilityType.hospital, genre: 'General'),
  _c(3, 'Chattogram Metropolitan Clinic', 'Chattogram', DivisionType.chattogram, FacilityType.clinic,
      s: ApprovalStatus.pending),
  _c(4, 'Cumilla General Hospital', 'Cumilla', DivisionType.chattogram, FacilityType.government, genre: 'General'),
  _c(5, 'Green Life Medical Checkup', 'Sylhet', DivisionType.sylhet, FacilityType.medicalCheckupCenter),
  _c(6, 'Khulna City Medical', 'Khulna', DivisionType.khulna, FacilityType.hospital, genre: 'Private'),
  _c(7, 'Medicare Trading', 'Dhaka', DivisionType.dhaka, FacilityType.reseller),
  _c(8, 'Mymensingh X-ray & Pathology', 'Mymensingh', DivisionType.mymensingh, FacilityType.diagnosticCenter),
  _c(9, 'Rangpur Community Hospital', 'Rangpur', DivisionType.rangpur, FacilityType.hospital),
];
InstalledMachine _m(String b, String m, MachineType t, int ago, int months, {int eng = 1}) {
  final n = DateTime.now();
  return InstalledMachine(
      id: m,
      hospitalId: 'c1',
      brand: b,
      model: m,
      machineType: t,
      serialNumber: 'SN-48213',
      installationDate: DateTime(n.year, n.month - ago, 12),
      warrantyPeriod: months,
      createdAt: n,
      engineers: [for (var i = 0; i < eng; i++) Engineer(id: '$i', name: 'Rakibul Islam', createdAt: n)]);
}

final _machines = [
  _m('DRGEM', 'GXR-40S', MachineType.xRay, 9, 24, eng: 2),
  _m('Edan', 'Acclarix AX3', MachineType.ultrasonogram, 23, 24),
  _m('Fujifilm', 'DryPix Plus', MachineType.printer, 41, 12, eng: 0),
];

Future<_Clients> _open(WidgetTester t, Widget page, {Size size = const Size(360, 1800)}) async {
  t.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final clients = _Clients();
  await t.pumpWidget(
    MultiRepositoryProvider(
      providers: [
        RepositoryProvider<ClientsRepository>(create: (_) => _CRepo()),
        RepositoryProvider<LedgerRepository>(create: (_) => _LRepo()),
        RepositoryProvider<ChallansRepository>(create: (_) => _ChRepo()),
        RepositoryProvider<ApprovalsRepository>(create: (_) => _ARepo()),
      ],
      child: MultiBlocProvider(
        providers: [
          BlocProvider<AuthBloc>(create: (_) => _Auth()),
          BlocProvider<ClientsBloc>(create: (_) => clients),
          BlocProvider<MachinesBloc>(create: (_) => _Machines()),
        ],
        child: MaterialApp(
          home: page,
        ),
      ),
    ),
  );
  // Not pumpAndSettle: the list ends in a spinner while more can load.
  for (var i = 0; i < 4; i++) {
    await t.pump(const Duration(milliseconds: 200));
  }
  return clients;
}

void main() {
  test('one scale of whole years holds every warranty and today', () {
    final s = WarrantyScale.of(_machines, DateTime.now());
    for (final m in _machines) {
      expect(s.at(m.installationDate), inInclusiveRange(0, 1));
      expect(s.at(m.warrantyExpiryDate), greaterThan(s.at(m.installationDate)));
    }
    expect(s.at(DateTime(s.firstYear)), 0);
    expect(s.at(DateTime(s.endYear)), 1);
    expect(s.at(DateTime.now()), inExclusiveRange(0, 1));
    // No machines: this year alone.
    expect(WarrantyScale.of(const [], DateTime(2026, 6)).endYear, 2027);
    // 30 years on 300 px can't all be named.
    expect(WarrantyScale(2000, 2030, DateTime(2026)).step(300, 44), 5);
  });

  testWidgets('list: whole names, the ID as a tag, a place once', (t) async {
    final clients = await _open(t, const ClientsScreen());
    expect(t.takeException(), isNull);
    expect(find.text('214 clients'), findsOneWidget);
    expect(find.text('Al-Shifa Diagnostic & Imaging Center'), findsOneWidget);
    expect(find.text('CS0041'), findsOneWidget);
    expect(find.text('Dhaka · Diagnostic Center · Private'), findsOneWidget);
    expect(find.text('Dhaka · Reseller'), findsOneWidget);
    expect(find.text('Pending'), findsOneWidget);
    expect(find.text('1 expired'), findsWidgets);

    // Pick a division from the sheet.
    await t.ensureVisible(find.text('Division'));
    await t.tap(find.text('Division'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.text('Khulna').last);
    await t.pump(const Duration(seconds: 1));
    expect(clients.sent.last, const ClientsDivisionFilterChanged(DivisionType.khulna));
  });

  testWidgets('holding Add client offers the Excel download; nothing else shows it', (t) async {
    await _open(t, const ClientsScreen());
    expect(find.byIcon(Icons.file_download_outlined), findsNothing);
    await t.longPress(find.text('Add client'));
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Download list'), findsOneWidget);
  });

  testWidgets('the header slides away for the keyboard and back with it', (t) async {
    await _open(t, const ClientsScreen(), size: const Size(360, 640));
    double search() => t.getTopLeft(find.byType(TextField)).dy;
    void keyboard(double h) => t.view.viewInsets = FakeViewPadding(bottom: h);
    final open = search();
    keyboard(280);
    await t.pump();
    await t.pump(const Duration(milliseconds: 60));
    final half = search();
    await t.pump(const Duration(milliseconds: 400));
    final gone = search();
    expect(half, allOf(lessThan(open), greaterThan(gone)));
    expect(find.text('214 clients'), findsNothing);

    keyboard(250); // a shorter keyboard is still a keyboard
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(search(), gone);
    keyboard(120); // on its way down
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(search(), open);
  });

  for (final size in const [Size(360, 2400), Size(1280, 1400)]) {
    testWidgets('client page on ${size.width.toInt()} px', (t) async {
      await _open(t, const ClientDetailScreen(clientId: 'c1'), size: size);
      expect(t.takeException(), isNull);
      expect(find.text('Al-Shifa Diagnostic & Imaging Center'), findsOneWidget);
      expect(find.text('Call'), findsOneWidget);
      expect(find.text('2 of 3 under warranty'), findsOneWidget);
      expect(find.text('15 months left'), findsOneWidget);
      expect(find.text('Warranty expired'), findsOneWidget);
      expect(find.text('X-ray · 2 engineers'), findsOneWidget);
      expect(find.text('Settled'), findsOneWidget);
    });
  }
}
