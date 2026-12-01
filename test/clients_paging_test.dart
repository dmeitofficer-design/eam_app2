import 'dart:io';

import 'package:eam_platform/core/cache/offline_cache.dart';
import 'package:eam_platform/features/clients/data/repositories/clients_repository.dart';
import 'package:eam_platform/features/clients/presentation/bloc/clients_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

MachineRow _m(String client, String type, String model, {int months = 120}) => MachineRow(
      hospitalId: client,
      machineType: type,
      brand: 'DRGEM',
      model: model,
      installationDate: DateTime(2020),
      warrantyMonths: months,
    );

void main() {
  final index = [
    {'id': 'a', 'name': 'Alpha', 'created_at': '2024-01-01'},
    {'id': 'b', 'name': 'beta', 'created_at': '2024-03-01'},
    {'id': 'c', 'name': 'Gamma', 'created_at': '2024-02-01'},
  ];
  final machines = [
    _m('b', 'X-ray', 'GXR-E40S'),
    _m('b', 'X-ray', 'GXR-E40S', months: 12), // out of warranty
    _m('c', 'USG', 'Acclarix AX3'),
  ];

  test('machine sorts rank every client, ties by name', () {
    final s = const ClientsState().copyWith(machines: machines, sort: ClientSort.mostInstalls);
    expect(rankClientIds(s, index), ['b', 'c', 'a']);
    expect(rankClientIds(s.copyWith(sort: ClientSort.fewestInstalls), index), ['a', 'c', 'b']);
    expect(rankClientIds(s.copyWith(sort: ClientSort.warrantyExpired), index).first, 'b');
    expect(rankClientIds(s.copyWith(sort: ClientSort.newest), index), ['b', 'c', 'a']);
  });

  test('machine filters keep only clients with a matching machine', () {
    final s = const ClientsState().copyWith(machines: machines, machineTypeFilter: () => 'USG');
    expect(s.ranksLocally, isTrue);
    expect(rankClientIds(s, index), ['c']);
    expect(rankClientIds(s.copyWith(machineTypeFilter: () => null, modelFilter: () => 'DRGEM GXR-E40S'), index), ['b']);
  });

  test('name and date orders page on the server', () {
    const s = ClientsState(sort: ClientSort.newest);
    expect(s.ranksLocally, isFalse);
    expect((s.query.orderBy, s.query.ascending), ('created_at', false));
  });

  test('offline, the last copy is returned and the app is marked offline', () async {
    expect(await OfflineCache.get('k', () async => [1, 2]), [1, 2]);
    expect(OfflineCache.online.value, isTrue);

    final offline = await OfflineCache.get('k', () async => throw const SocketException('down'));
    expect(offline, [1, 2]);
    expect(OfflineCache.online.value, isFalse);

    // Not a network problem: the error still surfaces.
    expect(OfflineCache.get('k', () async => throw StateError('bug')), throwsStateError);
    // A tab switch reuses memory without asking the server.
    expect(await OfflineCache.get('k', () async => throw StateError('not called'), refresh: false), [1, 2]);
  });
}
