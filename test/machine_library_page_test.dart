import 'package:eam_platform/features/clients/presentation/screens/machine_config_page.dart';
import 'package:eam_platform/features/config/data/models/machine_config.dart';
import 'package:eam_platform/features/config/data/repositories/config_repository.dart';
import 'package:eam_platform/features/config/presentation/bloc/config_bloc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

MachineConfig _c(String type, String value, {String? brand, String? genre}) => MachineConfig(
      id: '$type-$value',
      configType: type,
      value: value,
      sortOrder: 0,
      isActive: true,
      brand: brand,
      genre: genre,
    );

class _Repo implements ConfigRepository {
  @override
  Future<List<MachineConfig>> getAll({bool refresh = true}) async => [
        _c('brand', 'DRGEM'),
        _c('brand', 'Siemens'),
        _c('genre', '500mA X-ray'),
        _c('model', 'GXR-E40S With A Very Long Model Name', brand: 'DRGEM', genre: '500mA X-ray With A Long Rating'),
        _c('model', 'GXR-C32S', brand: 'DRGEM', genre: '500mA X-ray'),
        _c('model', 'Somatom', brand: 'Siemens'),
      ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('machine library fits a phone, counts models and opens the editor', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 740);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider(
          create: (_) => ConfigBloc(repository: _Repo())..add(ConfigLoadRequested()),
          child: const MachineConfigPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('GXR-C32S'));
    await tester.pumpAndSettle();
    expect(find.text('Edit model'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Brands'));
    await tester.pumpAndSettle();
    expect(find.text('2 models'), findsOneWidget);
    expect(find.text('1 model'), findsOneWidget);
  });
}
