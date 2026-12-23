import 'package:eam_platform/core/theme/app_theme.dart';
import 'package:eam_platform/core/theme/theme_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Page extends StatelessWidget {
  const _Page();

  @override
  Widget build(BuildContext context) => Material(
        child: Column(
          children: [
            ColoredBox(key: const Key('box'), color: AppColors.surface1),
            const TextField(),
          ],
        ),
      );
}

void main() {
  testWidgets('switching theme redraws const widgets and keeps typed text', (tester) async {
    final notifier = ThemeController.themeModeNotifier;
    await tester.pumpWidget(const MaterialApp(home: _Page()));
    await tester.enterText(find.byType(TextField), 'draft');

    void redraw() => ThemeController.redrawAll(tester.binding.rootElement!);
    notifier.addListener(redraw);
    addTearDown(() {
      notifier.removeListener(redraw);
      notifier.value = ThemeMode.light;
    });

    Color color() => tester.widget<ColoredBox>(find.byKey(const Key('box'))).color;
    expect(color(), AppColors.lightSurface1);
    notifier.value = ThemeMode.dark;
    await tester.pump();
    expect(color(), AppColors.darkSurface1);
    expect(find.text('draft'), findsOneWidget);
  });
}
