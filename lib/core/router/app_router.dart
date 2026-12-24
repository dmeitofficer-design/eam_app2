// lib/core/router/app_router.dart

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/presentation/bloc/auth_bloc.dart';
import '../../features/auth/presentation/bloc/device_management_bloc.dart'; 
import '../../features/auth/presentation/screens/login_screen.dart';
import '../../features/auth/presentation/screens/splash_screen.dart';
import '../../features/auth/presentation/screens/change_password_page.dart';
import '../../features/auth/presentation/screens/device_management_screen.dart'; 
import '../../features/auth/presentation/screens/profile_screen.dart';
import '../../features/users/presentation/screens/users_screen.dart';
import '../../features/trash/presentation/trash_screen.dart';
import '../../features/approvals/presentation/screens/approvals_screen.dart';
import '../../features/notifications/presentation/notifications_screen.dart';
import '../../features/dashboard/presentation/screens/dashboard_screen.dart';
import '../../features/clients/presentation/screens/clients_screen.dart';
import '../../features/clients/presentation/screens/client_detail_screen.dart';
import '../../features/machines/presentation/screens/machine_detail_screen.dart';
import '../../features/machines/presentation/bloc/machines_bloc.dart';
import '../../features/config/data/repositories/config_repository.dart';
import '../../features/config/presentation/bloc/config_bloc.dart';
import '../../features/engineers/presentation/bloc/engineers_bloc.dart';
import '../../features/engineers/data/repositories/engineers_repository.dart';
import '../../features/engineers/presentation/screens/engineers_screen.dart';
import '../../features/purchases/data/models/purchase_bill.dart';
import '../../features/purchases/presentation/screens/purchases_screen.dart';
import '../../features/purchases/presentation/screens/purchase_bill_screen.dart';
import '../../features/bills/data/models/bill.dart';
import '../../features/bills/presentation/screens/bill_detail_screen.dart';
import '../../features/bills/presentation/screens/bills_screen.dart';
import '../../features/challans/data/models/delivery_challan.dart';
import '../../features/ledger/data/client_balance.dart';
import '../../features/ledger/presentation/client_ledger_screen.dart';
import '../../features/ledger/presentation/ledgers_screen.dart';
import '../../features/ledger/presentation/voucher_card.dart';
import '../../features/challans/presentation/screens/challans_screen.dart';
import '../../features/challans/presentation/screens/challan_detail_screen.dart';
import '../shell/app_shell.dart';
import '../shell/portal.dart';
import '../shell/sub_page.dart';

final GlobalKey<NavigatorState> _rootNavigatorKey =
    GlobalKey<NavigatorState>();
final GlobalKey<NavigatorState> _shellNavigatorKey =
    GlobalKey<NavigatorState>();

GoRouter buildRouter(AuthBloc authBloc) {
  return GoRouter(
    navigatorKey: _rootNavigatorKey,
    initialLocation: '/',
    refreshListenable: GoRouterAuthNotifier(authBloc),
    redirect: (context, state) {
      final auth = authBloc.state;
      final isLoggedIn = auth is AuthAuthenticated;
      final isInitialBoot = auth is AuthInitial || auth is AuthLoading;
      
      final isSplash = state.matchedLocation == '/';
      final isLoggingIn = state.matchedLocation == '/login';

      // 1. Hold on the splash screen ONLY while the session integrity validation is checking
      if (isInitialBoot) {
        return isSplash ? null : '/';
      }

      // 2. Cold-boot completion routing resolution from Splash Screen
      if (isSplash) {
        return isLoggedIn ? '/dashboard' : '/login';
      }

      // 3. Standard active runtime security layer gates
      if (!isLoggedIn && !isLoggingIn) return '/login';
      if (isLoggedIn && isLoggingIn) return '/dashboard';

      // 4. Role / profile gates
      if (auth is AuthAuthenticated) {
        final location = state.matchedLocation;
        // Every change is attributed to a name, so ask for one first.
        if (!auth.profile.hasName && location != '/profile') return '/profile';
        final adminOnly = location.startsWith('/users') ||
            location.startsWith('/approvals');
        if (adminOnly && !auth.profile.isAdmin) return '/dashboard';
        if (location.startsWith('/trash') && !auth.profile.canSeeTrash) return '/dashboard';
        const portalOnly = ['/challans', '/bills', '/sales', '/quotations', '/inventory', '/ledger'];
        final isLedger = location.startsWith('/clients/') && location.endsWith('/ledger');
        if ((isLedger || portalOnly.any(location.startsWith)) && !auth.profile.canUsePortal) {
          return '/dashboard';
        }
        if (location.startsWith('/engineers') && !auth.profile.canSeeEngineers) {
          return '/dashboard';
        }
        if (location.startsWith('/purchases') && !auth.profile.canManagePurchases) {
          return '/dashboard';
        }
      }

      return null;
    },
    routes: [
      GoRoute(
        path: '/',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const SplashScreen(),
      ),
      GoRoute(
        path: '/login',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const LoginScreen(),
      ),
      ShellRoute(
        navigatorKey: _shellNavigatorKey,
        builder: (context, state, child) => AppShell(child: child),
        routes: [
          GoRoute(
            path: '/dashboard',
            pageBuilder: (context, state) => _noTransition(
              const DashboardScreen(),
              state.pageKey,
            ),
          ),
          GoRoute(
            path: '/clients',
            pageBuilder: (context, state) => _noTransition(
              const ClientsScreen(),
              state.pageKey,
            ),
            routes: [
              GoRoute(
                path: ':clientId',
                builder: (context, state) => ClientDetailScreen(
                  clientId: state.pathParameters['clientId']!,
                ),
                routes: [
                  GoRoute(
                    path: 'ledger',
                    builder: (context, state) =>
                        ClientLedgerScreen(clientId: state.pathParameters['clientId']!),
                  ),
                  GoRoute(
                    path: 'machine/:machineId',
                        builder: (context, state) {
                      final clientId = state.pathParameters['clientId']!;
                      final machineId = state.pathParameters['machineId']!;
                      return MultiBlocProvider(
                        providers: [
                          BlocProvider(
                            create: (_) => MachinesBloc(
                              repository: context.read(),
                            ),
                          ),
                          BlocProvider(
                            create: (_) => EngineersBloc(
                              repository: context.read<EngineersRepository>(),
                            ),
                          ),
                          BlocProvider(
                            create: (_) => ConfigBloc(
                              repository: context.read<ConfigRepository>(),
                            )..add(ConfigLoadRequested()),
                          ),
                        ],
                        child: MachineDetailScreen(
                          machineId: machineId,
                          clientId: clientId,
                        ),
                      );
                    },
                  ),
                ],
              ),
            ],
          ),
          
          GoRoute(
            path: '/engineers',
            pageBuilder: (context, state) => _noTransition(
              const MenuReturnScope(child: EngineersScreen()),
              state.pageKey,
            ),
          ),

          GoRoute(
            path: '/change-password',
            pageBuilder: (context, state) => _noTransition(
              const MenuReturnScope(child: ChangePasswordPage()),
              state.pageKey,
            ),
          ),

          GoRoute(
            path: '/profile',
            pageBuilder: (context, state) => _noTransition(
              const MenuReturnScope(child: ProfileScreen()),
              state.pageKey,
            ),
          ),

          GoRoute(
            path: '/approvals',
            pageBuilder: (context, state) => _noTransition(
              const MenuReturnScope(child: ApprovalsScreen()),
              state.pageKey,
            ),
          ),

          GoRoute(
            path: '/purchases',
            pageBuilder: (context, state) => _noTransition(
              const PurchasesScreen(),
              state.pageKey,
            ),
            routes: [
              GoRoute(
                path: ':billId',
                builder: (context, state) => PurchaseBillScreen(
                  billId: state.pathParameters['billId']!,
                  initial: state.extra is PurchaseBill ? state.extra as PurchaseBill : null,
                ),
              ),
            ],
          ),

          GoRoute(
            path: '/challans',
            pageBuilder: (context, state) => _noTransition(
              const ChallansScreen(),
              state.pageKey,
            ),
            routes: [
              GoRoute(
                path: ':challanId',
                builder: (context, state) => ChallanDetailScreen(
                  challanId: state.pathParameters['challanId']!,
                  initial: state.extra is DeliveryChallan ? state.extra as DeliveryChallan : null,
                ),
              ),
            ],
          ),

          GoRoute(
            path: '/bills',
            pageBuilder: (context, state) => _noTransition(
              const BillsScreen(),
              state.pageKey,
            ),
            routes: [
              GoRoute(
                path: ':billId',
                builder: (context, state) => BillDetailScreen(
                  billId: state.pathParameters['billId']!,
                  initial: state.extra is Bill ? state.extra as Bill : null,
                ),
              ),
            ],
          ),

          GoRoute(
            path: '/sales',
            pageBuilder: (context, state) => _noTransition(const SalesOverviewScreen(), state.pageKey),
          ),
          GoRoute(
            path: '/ledger',
            pageBuilder: (context, state) => _noTransition(
              LedgersScreen(
                filter: state.uri.queryParameters['show'] == 'advance' ? BalanceFilter.advance : BalanceFilter.due,
              ),
              state.pageKey,
            ),
            routes: [
              GoRoute(path: 'waiting', builder: (context, state) => const WaitingScreen()),
            ],
          ),
          GoRoute(
            path: '/quotations',
            pageBuilder: (context, state) => _noTransition(const ComingSoonScreen(what: 'Quotation'), state.pageKey),
          ),
          GoRoute(
            path: '/inventory',
            pageBuilder: (context, state) => _noTransition(const ComingSoonScreen(what: 'Inventory'), state.pageKey),
          ),

          GoRoute(
            path: '/notifications',
            pageBuilder: (context, state) => _noTransition(
              const MenuReturnScope(child: NotificationsScreen()),
              state.pageKey,
            ),
          ),

          GoRoute(
            path: '/trash',
            pageBuilder: (context, state) => _noTransition(
              const MenuReturnScope(child: TrashScreen()),
              state.pageKey,
            ),
          ),

          GoRoute(
            path: '/users',
            pageBuilder: (context, state) => _noTransition(
              const MenuReturnScope(child: UsersScreen()),
              state.pageKey,
            ),
          ),

          GoRoute(
            path: '/device-management',
            pageBuilder: (context, state) => _noTransition(
              MenuReturnScope(
                child: BlocProvider(
                  create: (context) => DeviceManagementBloc(context.read()),
                  child: const DeviceManagementScreen(),
                ),
              ),
              state.pageKey,
            ),
          ),
        ],
      ),
    ],
    errorBuilder: (context, state) => Scaffold(
      body: Center(child: Text('Page not found: ${state.error}')),
    ),
  );
}

Page<dynamic> _noTransition(Widget child, ValueKey<String> key) {
  return CustomTransitionPage(
    key: key,
    child: child,
    transitionsBuilder: (_, __, ___, child) => child,
  );
}

class GoRouterAuthNotifier extends ChangeNotifier {
  GoRouterAuthNotifier(AuthBloc bloc) {
    bloc.stream.listen((_) => notifyListeners());
  }
}