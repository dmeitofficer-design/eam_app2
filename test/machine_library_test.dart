import 'package:eam_platform/features/clients/data/models/hospital_client.dart';
import 'package:eam_platform/features/clients/data/repositories/clients_repository.dart';
import 'package:eam_platform/features/clients/presentation/screens/client_export.dart';
import 'package:eam_platform/features/config/data/models/machine_config.dart';
import 'package:eam_platform/features/config/presentation/bloc/config_bloc.dart';
import 'package:eam_platform/features/config/presentation/widgets/library_field.dart';
import 'package:flutter_test/flutter_test.dart';

MachineConfig _c(String type, String value, {String? brand, String? genre}) =>
    MachineConfig(
      id: '$type-$value',
      configType: type,
      value: value,
      sortOrder: 0,
      isActive: true,
      brand: brand,
      genre: genre,
    );

void main() {
  final cfg = ConfigState(items: [
    _c('brand', 'DRGEM'),
    _c('brand', 'EDAN'),
    _c('genre', '500mA X-ray'),
    _c('genre', 'FPD'),
    _c('genre', 'USG'),
    _c('model', 'GXR-E40S', brand: 'DRGEM', genre: '500mA X-ray'),
    _c('model', 'Mano4343T', brand: 'DRGEM', genre: 'FPD'),
    _c('model', 'Acclarix AX3', brand: 'EDAN', genre: 'USG'),
  ]);

  test('brand narrows genres and models', () {
    expect(cfg.genresFor('DRGEM'), ['500mA X-ray', 'FPD']);
    expect(cfg.modelOptions('', brand: 'drgem').map((o) => o.model),
        ['GXR-E40S', 'Mano4343T']);
    expect(cfg.brandsFor('USG'), ['EDAN']);
    expect(cfg.genresFor(''), hasLength(3));
  });

  test('typing "500 ma" in genre offers the DRGEM model', () {
    final opts = cfg.genreOptions('500 ma');
    expect(opts.first.label, '500mA X-ray');
    final model = opts.firstWhere((o) => o.isModel);
    expect((model.brand, model.model, model.fill), ('DRGEM', 'GXR-E40S', '500mA X-ray'));
  });

  test('export rows aggregate machines per client', () {
    final client = HospitalClient(
      id: 'h1',
      name: 'City Hospital',
      address: 'Road 1',
      district: 'Dhaka',
      genre: '500mA X-ray',
      division: DivisionType.dhaka,
      facilityType: FacilityType.hospital,
      contactPersonName: 'A',
      contactPersonDesignation: 'B',
      contactPersonPhone: '1',
      createdAt: DateTime(2024),
    );
    final m = MachineRow(
      hospitalId: 'h1',
      machineType: 'X-ray',
      brand: 'DRGEM',
      model: 'GXR-E40S',
      installationDate: DateTime(2020),
      warrantyMonths: 12,
    );
    final rows = buildExportRows(
      [client],
      {'h1': [m, m]},
      [ExportColumn.name, ExportColumn.machineCount, ExportColumn.models, ExportColumn.warrantyExpired],
    );
    expect(rows, [
      ['Name', 'Machines', 'Brand & model', 'Warranty expired'],
      ['City Hospital', 2, 'DRGEM GXR-E40S', 2],
    ]);
    expect(buildXlsx(rows).length, greaterThan(0));
  });

  test('user list groups machines by type, oldest first', () {
    HospitalClient client(String id, String code) => HospitalClient(
          id: id,
          clientCode: code,
          name: 'Client $id',
          address: 'Road',
          district: 'Dhaka',
          genre: '',
          division: DivisionType.dhaka,
          facilityType: FacilityType.hospital,
          contactPersonName: '',
          contactPersonDesignation: '',
          contactPersonPhone: '',
          createdAt: DateTime(2024),
        );
    MachineRow m(String h, String type, int year) => MachineRow(
          hospitalId: h,
          machineType: type,
          brand: 'B',
          model: 'M',
          installationDate: DateTime(year),
          warrantyMonths: 12,
        );
    final rows = buildUserListRows(
      [client('a', 'CS0002'), client('b', 'CS0001'), client('c', 'CS0003')],
      {
        'a': [m('a', 'FPD', 2020), m('a', 'X-ray', 2019)],
        'b': [m('b', 'X-ray', 2016)],
      },
    );
    expect(rows, [
      userListHeader,
      ['X-ray Systems'],
      [1, 'CS0001', 'Client b', 'Road', '', 'Dhaka', '', 'X-ray', 'B', 'M', 2016],
      [2, 'CS0002', 'Client a', 'Road', '', 'Dhaka', '', 'X-ray', 'B', 'M', 2019],
      ['FPD'],
      [3, 'CS0002', 'Client a', 'Road', '', 'Dhaka', '', 'FPD', 'B', 'M', 2020],
      ['No machines installed'],
      [4, 'CS0003', 'Client c', 'Road', '', 'Dhaka', '', '', '', '', ''],
    ]);
    expect(buildUserListXlsx(rows).length, greaterThan(0));
  });

  test('genre picks the machine type', () {
    final types = ConfigState(items: [
      for (final t in ['X-ray', 'Ultrasonogram', 'FPD', 'Printer', 'OPG'])
        _c('machine_type', t),
    ]);
    expect(types.machineTypeForGenre('500mA X-ray'), 'X-ray');
    expect(types.machineTypeForGenre('Portable X-ray'), 'X-ray');
    expect(types.machineTypeForGenre('FPD'), 'FPD');
    expect(types.machineTypeForGenre('USG'), 'Ultrasonogram');
    expect(types.machineTypeForGenre('Dry Imager'), 'Printer');
    expect(types.machineTypeForGenre('OPG'), 'OPG');
    expect(types.machineTypeForGenre('C-arm'), isNull);
    expect(types.machineTypeForGenre(null), isNull);
  });
}
