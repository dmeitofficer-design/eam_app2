// lib/core/desktop/desktop_tray.dart

import 'package:flutter/foundation.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

/// Windows: closing the window hides it to the tray, so notifications keep
/// arriving. The tray icon opens the app again; its menu can quit it.
class DesktopTray with TrayListener, WindowListener {
  DesktopTray._();
  static final instance = DesktopTray._();

  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  Future<void> init() async {
    if (!supported) return;
    try {
      await windowManager.ensureInitialized();
      await windowManager.setPreventClose(true);
      windowManager.addListener(this);
      await trayManager.setIcon('assets/icons/favicon.ico');
      await trayManager.setToolTip('Client Manager');
      await trayManager.setContextMenu(Menu(items: [
        MenuItem(key: 'open', label: 'Open Client Manager'),
        MenuItem.separator(),
        MenuItem(key: 'quit', label: 'Quit'),
      ],),);
      trayManager.addListener(this);
    } catch (e) {
      // Without the tray, closing the window must still close the app.
      debugPrint('Tray unavailable: $e');
      await windowManager.setPreventClose(false).catchError((_) {});
    }
  }

  Future<void> show() async {
    if (!supported) return;
    await windowManager.show();
    await windowManager.focus();
  }

  Future<void> _quit() async {
    await trayManager.destroy();
    await windowManager.setPreventClose(false);
    await windowManager.close();
  }

  @override
  void onWindowClose() => windowManager.hide();

  @override
  void onTrayIconMouseDown() => show();

  @override
  void onTrayIconRightMouseDown() => trayManager.popUpContextMenu();

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    if (menuItem.key == 'open') show();
    if (menuItem.key == 'quit') _quit();
  }
}
