// lib/features/notifications/presentation/push_notifications.dart

import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import '../../auth/presentation/bloc/auth_bloc.dart';
import '../data/notifications_repository.dart';

/// What one system notification shows; [link] opens when it is tapped.
typedef Pop = ({String title, String? body, String link});

/// One pop-up per item, or a single summary when many arrive at once
/// (e.g. after reconnecting), so the screen is not flooded.
List<Pop> popsFor(List<AppNotification> items) => items.length > 3
    ? [(title: '${items.length} new notifications', body: null, link: '/notifications')]
    : [
        for (final n in items)
          (title: n.title, body: n.body, link: n.link ?? '/notifications'),
      ];

/// With FCM on Android the system shows pushes itself unless the app is in
/// front, so popping up from the inbox as well would show them twice.
bool popLocally({required bool fcm, AppLifecycleState? lifecycle}) =>
    !fcm || lifecycle == AppLifecycleState.resumed;

/// System notifications for new inbox items (Windows, Android, web), and
/// Android pushes (FCM) while the app is closed.
class PushNotifications {
  PushNotifications({
    required this.authBloc,
    required this.repository,
    required this.open,
  });

  final AuthBloc authBloc;
  final NotificationsRepository repository;

  /// Brings the app forward and goes to [link].
  final void Function(String link) open;

  // Bridge to Firebase Messaging in android/app/src/main/kotlin/.../MainActivity.kt.
  static const _fcm = MethodChannel('eam/push');
  static const _details = NotificationDetails(
    android: AndroidNotificationDetails(
      'inbox', // FCM pushes use the same channel (AndroidManifest.xml).
      'Notifications',
      importance: Importance.high,
      priority: Priority.high,
    ),
  );

  static bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  final _plugin = FlutterLocalNotificationsPlugin();
  StreamSubscription<AuthState>? _authSub;
  String? _token; // this device's FCM token, once registered
  String? _pending; // link tapped before sign-in finished
  int _nextId = 0;

  Future<void> init() async {
    _authSub = authBloc.stream.listen(_onAuth);
    try {
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/launcher_icon'),
          windows: WindowsInitializationSettings(
            appName: 'Client Manager',
            appUserModelId: 'DME.ClientManager',
            guid: '36fdef24-8668-46b7-aa8a-1b92bcd28635',
          ),
          web: WebInitializationSettings(),
        ),
        onDidReceiveNotificationResponse: (r) => _tap(r.payload),
      );
      final launch = await _plugin.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp ?? false) {
        _tap(launch!.notificationResponse?.payload);
      }
      if (_isAndroid) {
        _fcm.setMethodCallHandler((call) async {
          if (call.method == 'open') _tap(call.arguments as String?);
        });
        _tap(await _fcm.invokeMethod<String>('takeLink'));
      }
    } catch (e) {
      debugPrint('System notifications unavailable: $e');
    }
    await _onAuth(authBloc.state);
  }

  Future<void> show(List<AppNotification> items) async {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (!popLocally(fcm: _token != null, lifecycle: lifecycle)) return;
    for (final p in popsFor(items)) {
      try {
        await _plugin.show(
          id: _nextId++,
          title: p.title,
          body: p.body,
          payload: p.link,
          notificationDetails: _details,
        );
      } catch (e) {
        debugPrint('Could not show a notification: $e');
      }
    }
  }

  /// Browsers only ask for permission after a click, so the inbox shows a
  /// button while this is true.
  bool get webNeedsPermission =>
      kIsWeb &&
      WebFlutterLocalNotificationsPlugin.isSupported &&
      _web?.permissionStatus == WebNotificationPermission.defaultPermissions;

  Future<void> askWebPermission() async => _web?.requestNotificationsPermission();

  WebFlutterLocalNotificationsPlugin? get _web => _plugin
      .resolvePlatformSpecificImplementation<WebFlutterLocalNotificationsPlugin>();

  void _tap(String? link) {
    if (link == null || link.isEmpty) return;
    if (authBloc.state is AuthAuthenticated) {
      open(link);
    } else {
      _pending = link;
    }
  }

  Future<void> _onAuth(AuthState state) async {
    if (state is AuthUnauthenticated) {
      final token = _token;
      _token = null;
      _pending = null;
      // Stop pushes for the signed-out user reaching this device.
      if (token != null) {
        await repository.unregisterPushToken(token).catchError((Object e) {
          debugPrint('Could not remove the push token: $e');
        });
      }
      return;
    }
    if (state is! AuthAuthenticated) return;
    final link = _pending;
    _pending = null;
    if (link != null) {
      // After the router has left the splash screen.
      WidgetsBinding.instance.addPostFrameCallback((_) => open(link));
    }
    if (_isAndroid && _token == null) await _registerAndroid();
  }

  Future<void> _registerAndroid() async {
    try {
      final android = _plugin
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      await android?.requestNotificationsPermission();
      // Pushes shown by the system while the app is closed use this channel too.
      await android?.createNotificationChannel(const AndroidNotificationChannel(
        'inbox',
        'Notifications',
        importance: Importance.high,
      ),);
      // Null when Firebase is not set up in .env: Realtime pop-ups still work.
      final token = await _fcm.invokeMethod<String>('token');
      if (token == null || authBloc.state is! AuthAuthenticated) return;
      await repository.registerPushToken(token);
      _token = token;
    } catch (e) {
      debugPrint('Push (FCM) registration failed: $e');
    }
  }

  void dispose() => _authSub?.cancel();
}
