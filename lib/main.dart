// lib/main.dart

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'core/cache/offline_cache.dart';
import 'core/constants/app_constants.dart'; 
import 'core/theme/app_theme.dart';
import 'core/theme/theme_controller.dart'; 
import 'core/router/app_router.dart';
import 'core/desktop/desktop_tray.dart';

// Repositories
import 'features/auth/data/repositories/auth_repository.dart'; 
import 'features/clients/data/repositories/clients_repository.dart'; 
import 'features/machines/data/repositories/machines_repository.dart'; 
import 'features/dashboard/data/repositories/dashboard_repository.dart'; 
import 'features/engineers/data/repositories/engineers_repository.dart'; 
import 'features/config/data/repositories/config_repository.dart'; 
import 'features/users/data/repositories/users_repository.dart';
import 'features/approvals/data/repositories/approvals_repository.dart';
import 'features/notifications/data/notifications_repository.dart';

// BLoCs
import 'features/auth/presentation/bloc/auth_bloc.dart'; 
import 'features/clients/presentation/bloc/clients_bloc.dart'; 
import 'features/machines/presentation/bloc/machines_bloc.dart'; 
import 'features/dashboard/presentation/bloc/dashboard_bloc.dart'; 
import 'features/engineers/presentation/bloc/engineers_bloc.dart'; 
import 'features/config/presentation/bloc/config_bloc.dart'; 
import 'features/purchases/data/repositories/purchases_repository.dart';
import 'features/bills/data/repositories/bills_repository.dart';
import 'features/ledger/data/ledger_repository.dart';
import 'features/challans/data/repositories/challans_repository.dart';
import 'features/notifications/presentation/notifications_cubit.dart';
import 'features/notifications/presentation/push_notifications.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized(); //[cite: 6]

  // If start-up fails, show why instead of an endless white screen.
  try {
    // 1. Load the environment file assets safely from disk
    await dotenv.load(fileName: '.env'); //[cite: 6]

    // 2. Initialize Supabase using the loaded environment parameters once
    await Supabase.initialize(
      url: dotenv.env['SUPABASE_URL'] ?? '', //[cite: 6]
      anonKey: dotenv.env['SUPABASE_ANON_KEY'] ?? '', //[cite: 6]
    );
  } catch (e, st) {
    debugPrint('Start-up failed: $e\n$st');
    runApp(_StartupErrorApp(error: e));
    return;
  }

  // Initialize the theme state from local disk storage 
  await ThemeController.init(); //[cite: 6]
  await OfflineCache.init();
  await DesktopTray.instance.init();

  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]); //[cite: 6]

  runApp(const EamApp()); //[cite: 6]
}

class EamApp extends StatefulWidget {
  const EamApp({super.key});
  @override
  State<EamApp> createState() => _EamAppState();
}

class _EamAppState extends State<EamApp> with WidgetsBindingObserver {
  late final AuthRepository      _authRepo      = AuthRepository(); //[cite: 6]
  late final ClientsRepository   _clientsRepo   = ClientsRepository(); //[cite: 6]
  late final MachinesRepository  _machinesRepo  = MachinesRepository(); //[cite: 6]
  late final DashboardRepository _dashRepo      = DashboardRepository(); //[cite: 6]
  late final EngineersRepository _engineersRepo = EngineersRepository(); //[cite: 6]
  late final ConfigRepository    _configRepo    = ConfigRepository(); //[cite: 6]
  late final UsersRepository     _usersRepo     = UsersRepository();
  late final ApprovalsRepository _approvalsRepo = ApprovalsRepository();
  late final NotificationsRepository _notificationsRepo = NotificationsRepository();
  late final PurchasesRepository _purchasesRepo = PurchasesRepository();
  late final ChallansRepository _challansRepo = ChallansRepository();
  late final BillsRepository _billsRepo = BillsRepository();
  late final LedgerRepository _ledgerRepo = LedgerRepository();

  // 🌟 Removed inline cascade invocation to prevent race conditions during early navigation tree boots
  late final AuthBloc _authBloc = AuthBloc(authRepository: _authRepo); //[cite: 6]

  late final _router = buildRouter(_authBloc); //[cite: 6]

  late final _push = PushNotifications(
    authBloc: _authBloc,
    repository: _notificationsRepo,
    open: (link) {
      DesktopTray.instance.show();
      _router.push(link);
    },
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ThemeController.themeModeNotifier.addListener(_onThemeChanged);
    // 🌟 Safely kick off token validation sequence after initial layout evaluation context is established
    _authBloc.add(AuthStarted());
    _push.init();
  }

  void _onThemeChanged() => ThemeController.redrawAll(context);

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Re-validate the session whenever the app returns to the foreground,
    // e.g. after it was terminated from another device.
    if (state == AppLifecycleState.resumed) {
      _authBloc.add(AuthSessionCheckRequested());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ThemeController.themeModeNotifier.removeListener(_onThemeChanged);
    _push.dispose();
    _authBloc.close(); //[cite: 6]
    super.dispose(); //[cite: 6]
  }

  @override
  Widget build(BuildContext context) {
    return MultiRepositoryProvider(
      providers: [
        RepositoryProvider<AuthRepository>.value(value: _authRepo), //[cite: 6]
        RepositoryProvider<ClientsRepository>.value(value: _clientsRepo), //[cite: 6]
        RepositoryProvider<MachinesRepository>.value(value: _machinesRepo), //[cite: 6]
        RepositoryProvider<DashboardRepository>.value(value: _dashRepo), //[cite: 6]
        RepositoryProvider<EngineersRepository>.value(value: _engineersRepo), //[cite: 6]
        RepositoryProvider<ConfigRepository>.value(value: _configRepo), //[cite: 6]
        RepositoryProvider<UsersRepository>.value(value: _usersRepo),
        RepositoryProvider<ApprovalsRepository>.value(value: _approvalsRepo),
        RepositoryProvider<NotificationsRepository>.value(value: _notificationsRepo),
        RepositoryProvider<PurchasesRepository>.value(value: _purchasesRepo),
        RepositoryProvider<ChallansRepository>.value(value: _challansRepo),
        RepositoryProvider<BillsRepository>.value(value: _billsRepo),
        RepositoryProvider<LedgerRepository>.value(value: _ledgerRepo),
        RepositoryProvider<PushNotifications>.value(value: _push),
      ],
      child: MultiBlocProvider(
        providers: [
          BlocProvider<AuthBloc>.value(value: _authBloc), //[cite: 6]
          BlocProvider<NotificationsCubit>(
            lazy: false,
            create: (_) => NotificationsCubit(
              repository: _notificationsRepo,
              approvals: _approvalsRepo,
              authBloc: _authBloc,
              onArrived: _push.show,
            ),
          ),
          BlocProvider<DashboardBloc>(
            create: (_) => DashboardBloc(repository: _dashRepo), //[cite: 6]
          ),
          BlocProvider<ClientsBloc>(
            create: (_) => ClientsBloc(repository: _clientsRepo), //[cite: 6]
          ),
          BlocProvider<MachinesBloc>(
            create: (_) => MachinesBloc(repository: _machinesRepo), //[cite: 6]
          ),
          BlocProvider<EngineersBloc>(
            create: (_) => EngineersBloc(repository: _engineersRepo), //[cite: 6]
          ),
          BlocProvider<ConfigBloc>(
            create: (_) =>
                ConfigBloc(repository: _configRepo)..add(ConfigLoadRequested()), //[cite: 6]
          ),
        ],
        child: ValueListenableBuilder<ThemeMode>(
          valueListenable: ThemeController.themeModeNotifier, //[cite: 6]
          builder: (context, themeMode, _) {
            return MaterialApp.router(
              title: AppStrings.appName, //[cite: 6]
              debugShowCheckedModeBanner: false, //[cite: 6]
              theme: AppTheme.light(), //[cite: 6]
              darkTheme: AppTheme.dark(), //[cite: 6]
              themeMode: themeMode, 
              themeAnimationDuration: Duration.zero,
              routerConfig: _router, //[cite: 6]
            );
          },
        ),
      ),
    );
  }
}

/// Shown when the app cannot start (e.g. missing config), instead of a
/// blank white screen.
class _StartupErrorApp extends StatelessWidget {
  const _StartupErrorApp({required this.error});
  final Object error;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.error_outline, size: 48, color: Colors.red),
                const SizedBox(height: 16),
                const Text(
                  'The app could not start',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                SelectableText('$error', textAlign: TextAlign.center),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
