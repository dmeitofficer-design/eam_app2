// Add client, add / edit machine and the machine page: what a form saves, what
// it refuses, and that a small phone holds them.
import 'dart:async';

import 'package:eam_platform/features/approvals/data/repositories/approvals_repository.dart';
import 'package:eam_platform/features/auth/data/models/user_profile.dart';
import 'package:eam_platform/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:eam_platform/features/clients/data/models/hospital_client.dart';
import 'package:eam_platform/features/clients/data/repositories/clients_repository.dart';
import 'package:eam_platform/features/clients/presentation/bloc/clients_bloc.dart';
import 'package:eam_platform/features/clients/presentation/screens/add_client_page.dart';
import 'package:eam_platform/features/config/data/models/machine_config.dart';
import 'package:eam_platform/features/config/data/repositories/config_repository.dart';
import 'package:eam_platform/features/config/presentation/bloc/config_bloc.dart';
import 'package:eam_platform/features/engineers/data/repositories/engineers_repository.dart';
import 'package:eam_platform/features/engineers/presentation/bloc/engineers_bloc.dart';
import 'package:eam_platform/features/machines/data/models/engineer.dart';
import 'package:eam_platform/features/machines/data/models/installed_machine.dart';
import 'package:eam_platform/features/machines/data/models/machine_part.dart';
import 'package:eam_platform/features/machines/data/repositories/machines_repository.dart';
import 'package:eam_platform/features/machines/presentation/bloc/machines_bloc.dart';
import 'package:eam_platform/features/machines/presentation/screens/add_machine_page.dart';
import 'package:eam_platform/features/machines/presentation/screens/machine_detail_screen.dart';
import 'package:eam_platform/features/machines/presentation/widgets/machine_form.dart';
import 'package:eam_platform/features/purchases/data/models/purchase_bill.dart';
import 'package:eam_platform/features/purchases/data/repositories/purchases_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

class _Auth extends Cubit<AuthState> implements AuthBloc {
  _Auth(AppRole role) : super(AuthAuthenticated(UserProfile(id: 'me', role: role, createdAt: DateTime(2026))));
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Clients extends Cubit<ClientsState> implements ClientsBloc {
  _Clients() : super(const ClientsState());
  @override
  void add(ClientsEvent e) {}
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Machines extends Cubit<MachinesState> implements MachinesBloc {
  _Machines() : super(MachineDetailLoaded(_machine));
  @override
  void add(MachinesEvent e) {}
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Config extends Fake implements ConfigRepository {
  @override
  Future<List<MachineConfig>> getAll({bool refresh = true}) async => [
        for (final (type, value) in [('machine_type', 'X-ray'), ('machine_type', 'Printer'), ('brand', 'DRGEM')])
          MachineConfig(id: value, configType: type, value: value, sortOrder: 0, isActive: true),
      ];
}

class _EngineersRepo extends Fake implements EngineersRepository {
  @override
  Future<List<Engineer>> getAllEngineers({bool refresh = true}) async => _engineers;
}

class _MachinesRepo extends Fake implements MachinesRepository {
  InstalledMachine? saved;
  List<MachinePart>? parts;
  List<String>? engineers;

  @override
  Future<InstalledMachine> updateMachineWithParts(InstalledMachine m, List<MachinePart> p, List<String> e) async {
    saved = m;
    parts = p;
    engineers = [...e];
    return m;
  }

  @override
  Future<InstalledMachine> createMachineWithParts(InstalledMachine m, List<MachinePart> p, List<String> e) =>
      updateMachineWithParts(m, p, e);
}

class _ClientsRepo extends Fake implements ClientsRepository {
  HospitalClient? created;
  @override
  Future<HospitalClient> createClient(HospitalClient c) async {
    created = c;
    throw Exception('offline');
  }
}

class _Approvals extends Fake implements ApprovalsRepository {}

class _Purchases extends Fake implements PurchasesRepository {
  @override
  Future<List<MachinePurchasedPart>> getPartsForMachine(String id) async => [];
}

final _now = DateTime.now();
final _engineers = [
  Engineer(id: 'e1', name: 'Rakibul Islam', phone: '01711-204588', createdAt: _now),
  Engineer(id: 'e2', name: 'Tanvir Ahmed', isAvailable: false, createdAt: _now),
  Engineer(id: 'e3', name: 'Sajid Hossain', isAvailable: false, createdAt: _now),
  Engineer(id: 'e4', name: 'Kamrul Hasan', isAvailable: false, isActive: false, createdAt: _now),
  Engineer(id: 'e5', name: 'Imran Khan', isAvailable: false, isActive: false, createdAt: _now),
];
final _machine = InstalledMachine(
  id: 'm1',
  hospitalId: 'c1',
  brand: 'DRGEM',
  model: 'GXR-40S',
  machineType: MachineType.xRay,
  serialNumber: 'SN-48213',
  installationEngineerId: 'e1',
  installationDate: DateTime(_now.year, _now.month - 9, 12),
  warrantyPeriod: 24,
  notes: 'Second floor',
  invoiceUrl: 'machines/m1/invoice-0412.pdf',
  createdAt: _now,
  xrayTubeSl: 'E7884X-118',
  pcCpu: 'Core i5',
  pcMobo: 'Asus',
  pcLanPorts: 6,
  assignedIps: const ['192.168.8.188'],
  customMetadata: const {'KV max': '150', 'pc_lan_ports': '2'},
  engineers: [_engineers[0], _engineers[1], _engineers[3]],
  parts: [MachinePart(id: 'p', machineId: 'm1', partName: 'HV cable', serialNumber: 'HV-55120', createdAt: _now)],
);

Future<(_MachinesRepo, _ClientsRepo)> _open(
  WidgetTester t,
  Widget page, {
  Size size = const Size(360, 4200),
  AppRole role = AppRole.admin,
}) async {
  t.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final machines = _MachinesRepo(), clients = _ClientsRepo();
  await t.pumpWidget(
    MultiRepositoryProvider(
      providers: [
        RepositoryProvider<MachinesRepository>(create: (_) => machines),
        RepositoryProvider<ClientsRepository>(create: (_) => clients),
        RepositoryProvider<ConfigRepository>(create: (_) => _Config()),
        RepositoryProvider<EngineersRepository>(create: (_) => _EngineersRepo()),
        RepositoryProvider<ApprovalsRepository>(create: (_) => _Approvals()),
        RepositoryProvider<PurchasesRepository>(create: (_) => _Purchases()),
      ],
      child: MultiBlocProvider(
        providers: [
          BlocProvider<AuthBloc>(create: (_) => _Auth(role)),
          BlocProvider<ClientsBloc>(create: (_) => _Clients()),
          BlocProvider<MachinesBloc>(create: (_) => _Machines()),
          BlocProvider(create: (c) => ConfigBloc(repository: c.read())..add(ConfigLoadRequested())),
          BlocProvider(create: (c) => EngineersBloc(repository: c.read())),
        ],
        child: const MaterialApp(home: SizedBox()),
      ),
    ),
  );
  // Opened from another page, as in the app.
  unawaited(t.state<NavigatorState>(find.byType(Navigator)).push(MaterialPageRoute<void>(builder: (_) => page)));
  await t.pumpAndSettle();
  expect(find.byType(BackButton), findsOneWidget);
  return (machines, clients);
}

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

Finder _field(String label) => find.widgetWithText(TextFormField, label);

void main() {
  test('an untouched edit saves the machine as it was', () {
    final data = MachineFormData(_machine);
    final before = _machine.toJson()..remove('custom_metadata');
    final after = data.toMachine('c1').toJson();
    expect(after.remove('custom_metadata'), {'KV max': '150', 'LAN ports': '2'});
    expect(after, before);

    // The other type's fields and a switched-off PC are cleared.
    data
      ..type = 'Printer'
      ..hasPc = false;
    data.printerAe.text = ' DRYPIX ';
    final m = data.toMachine('c1');
    expect([m.xrayTubeSl, m.pcCpu, m.pcMobo, m.pcLanPorts], everyElement(isNull));
    expect(m.printerAe, 'DRYPIX');
    data.dispose();
  });

  testWidgets('edit machine: engineers, parts and IP addresses', (t) async {
    final (repo, _) = await _open(t, AddMachinePage(hospitalId: 'c1', existingMachine: _machine));
    expect(t.takeException(), isNull);
    expect(find.text('Stays on this machine: Tanvir Ahmed (on assignment), Kamrul Hasan (inactive)'), findsOneWidget);
    expect(find.text('On assignment now: Sajid Hossain'), findsOneWidget);
    expect(find.textContaining('Imran Khan'), findsNothing); // left: not offered

    await _tap(t, find.text('Rakibul Islam'));
    await _tap(t, find.text('Add a part'));
    await t.enterText(_field('Part').last, 'Collimator');
    await t.enterText(_field('IP address'), '192.168.8.300');
    await _tap(t, find.text('Save changes'));
    expect(find.text('Enter a valid IP address'), findsOneWidget);
    expect(repo.saved, isNull);

    await _tap(t, find.byTooltip('Remove IP address'));
    await t.ensureVisible(find.text('Save changes'));
    await t.tap(find.text('Save changes'));
    await t.pump();
    expect(repo.saved!.assignedIps, isEmpty);
    expect(repo.engineers, ['e2', 'e4']);
    expect([for (final p in repo.parts!) p.partName], ['HV cable', 'Collimator']);
    await t.pumpAndSettle();
  });

  testWidgets('a new machine needs a type and a brand, and says so where they are', (t) async {
    final (repo, _) = await _open(t, const AddMachinePage(hospitalId: 'c1'), size: const Size(360, 640));
    await _tap(t, find.byType(ElevatedButton));
    expect(t.getRect(find.text('Pick a machine type')).top, inInclusiveRange(56, 600));
    expect(find.text('Enter a brand'), findsOneWidget);
    expect(repo.saved, isNull);
  });

  testWidgets('add client: the machine is optional', (t) async {
    final (_, repo) = await _open(t, const AddClientPage());
    expect(t.takeException(), isNull);
    expect(find.text('Workstation PC'), findsNothing);
    await _tap(t, find.byType(Switch));
    expect(find.text('Workstation PC'), findsOneWidget);
    expect(find.text('IP addresses'), findsNothing);
    await _tap(t, find.byType(Switch).first);

    await t.enterText(_field('Name').first, 'Al-Shifa');
    await t.enterText(_field('Address'), 'Road 5');
    await t.enterText(_field('District'), 'Khul');
    await t.pumpAndSettle();
    await t.tap(find.text('Khulna').first);
    await t.pumpAndSettle();
    await t.enterText(_field('Genre'), 'Private');
    await t.enterText(_field('Name').last, 'Dr. Rahman');
    await t.enterText(_field('Designation'), 'Radiologist');
    await t.enterText(_field('Phone'), '01711-204588');
    await _tap(t, find.byType(ElevatedButton));
    final c = repo.created!;
    expect([c.name, c.district, c.division, c.genre], ['Al-Shifa', 'Khulna', DivisionType.khulna, 'Private']);
    expect([c.contactPersonName, c.contactPersonDesignation], ['Dr. Rahman', 'Radiologist']);
    await t.pump(const Duration(seconds: 10)); // the error message goes
    await t.pumpAndSettle();
  });

  testWidgets('managers add clients without a machine', (t) async {
    await _open(t, const AddClientPage(), role: AppRole.manager);
    expect(find.text('Installed machine'), findsNothing);
  });

  for (final size in const [Size(360, 3000), Size(1280, 1600)]) {
    testWidgets('machine page on ${size.width.toInt()} px', (t) async {
      await _open(t, const MachineDetailScreen(machineId: 'm1', clientId: 'c1'), size: size);
      expect(t.takeException(), isNull);
      for (final text in [
        'DRGEM GXR-40S', 'SN-48213', '15 months left', 'Second floor', 'E7884X-118', '192.168.8.188', //
        'S/N HV-55120', 'Get invoice', 'No phone number · On assignment', 'No phone number · Inactive', //
      ]) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      // The PC's own, and the one an older version kept as a free detail.
      expect(find.text('LAN ports'), findsNWidgets(2));
      expect(find.text('Printer'), findsNothing);
    });
  }
}
