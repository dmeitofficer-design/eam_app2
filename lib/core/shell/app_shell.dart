// lib/core/shell/app_shell.dart

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import '../theme/app_theme.dart';
import '../theme/theme_controller.dart';
import '../constants/app_constants.dart';
import '../../features/auth/presentation/bloc/auth_bloc.dart';
import '../../features/auth/presentation/confirm_logout.dart';
import '../../features/config/presentation/widgets/developer_tile.dart';
import '../../features/notifications/presentation/notifications_cubit.dart';
import '../../features/notifications/presentation/notifications_screen.dart';

// Import your Blocs/Events to access them inside the refresh action
import '../../features/dashboard/presentation/bloc/dashboard_bloc.dart';
import '../../features/clients/presentation/bloc/clients_bloc.dart';
import 'offline_banner.dart';
import 'side_menu.dart';

class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.child});
  final Widget child;

  static const _destinations = [
    _NavDest(
      icon: Icons.grid_view_rounded,
      svg: 'nav_dashboard',
      label: 'Dashboard',
      path: '/dashboard',
    ),
    _NavDest(
      icon: Icons.local_hospital_rounded,
      svg: 'nav_clients',
      label: 'Clients',
      path: '/clients',
    ),
  ];

  int _selectedIndex(BuildContext context, List<_NavDest> destinations) {
    // The router's state, not the shell's: pages pushed on top count too.
    final location = GoRouter.of(context).state.matchedLocation;
    final idx = destinations.indexWhere((d) => location.startsWith(d.path));
    if (idx >= 0) return idx;
    // Pages opened from the menu keep the Menu tab lit.
    final inMenu = menuPaths.any(location.startsWith);
    return inMenu ? destinations.length - 1 : 0;
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    final isDesktop = width >= AppConstants.tabletBreakpoint;
    final authState = context.watch<AuthBloc>().state;
    final isAdmin = authState is AuthAuthenticated && authState.profile.isAdmin;
    final canPurchases = authState is AuthAuthenticated && authState.profile.canManagePurchases;
    final canPortal = authState is AuthAuthenticated && authState.profile.canUsePortal;
    final awaitingReview =
        context.select<NotificationsCubit, int>((c) => c.state.awaitingReview);
    // Engineers, Approvals and Users live in the Menu (always last).
    final destinations = [
      ..._destinations,
      if (canPurchases)
        const _NavDest(
          icon: Icons.receipt_long_rounded,
          svg: 'nav_purchases',
          label: 'Purchases',
          path: '/purchases',
        ),
      if (canPortal)
        const _NavDest(
          icon: Icons.local_shipping_rounded,
          svg: 'nav_challans',
          label: 'Challans',
          path: '/challans',
        ),
      _NavDest(
        icon: Icons.menu_rounded,
        svg: 'nav_menu',
        label: 'Menu',
        path: _menuPath,
        badge: isAdmin ? awaitingReview : 0,
      ),
    ];
    final selectedIdx = _selectedIndex(context, destinations);

    if (isDesktop) {
      return _DesktopShell(
        destinations: destinations,
        selectedIndex: selectedIdx,
        child: child,
      );
    } else {
      return _MobileShell(
        destinations: destinations,
        selectedIndex: selectedIdx,
        child: child,
      );
    }
  }
}

/// Not a route: the Menu tab opens the side menu.
const _menuPath = '/menu';

void _openDest(BuildContext context, _NavDest dest) {
  if (dest.path == _menuPath) {
    showSideMenu(context);
  } else {
    context.go(dest.path);
  }
}

// ── Desktop: persistent NavigationRail ──────────────────────

class _DesktopShell extends StatefulWidget {
  const _DesktopShell({
    required this.destinations,
    required this.selectedIndex,
    required this.child,
  });

  final List<_NavDest> destinations;
  final int selectedIndex;
  final Widget child;

  @override
  State<_DesktopShell> createState() => _DesktopShellState();
}

class _DesktopShellState extends State<_DesktopShell> {
  // Dynamic refresh routing execution method
  void _handleGlobalRefresh(BuildContext context) {
    final location = GoRouterState.of(context).matchedLocation;

    if (location.startsWith('/dashboard')) {
      context.read<DashboardBloc>().add(const DashboardFetchRequested(forceRefresh: true));
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Refreshing dashboard data...'), duration: Duration(milliseconds: 600)),
      );
    } else if (location.startsWith('/clients')) {
      context.read<ClientsBloc>().add(const ClientsFetchRequested(forceRefresh: true)); 
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Refreshing client registries...'), duration: Duration(milliseconds: 600)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final authState = context.watch<AuthBloc>().state;
    final profile = authState is AuthAuthenticated ? authState.profile : null;
    final isDark = ThemeController.isDarkMode;

    return Scaffold(
      backgroundColor: isDark ? AppColors.surface0 : AppColors.lightSurface0,
      body: Row(
        children: [
          // Rail Sidebar
          Container(
            width: 230,
            color: isDark ? AppColors.surface1 : AppColors.lightSurface1,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: AppSpacing.xl),
                // Brand Wrapper
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                  child: Row(
                    children: [
                      InkWell(
                        onTap: () => _handleGlobalRefresh(context),
                        borderRadius: BorderRadius.circular(AppRadius.xs),
                        splashColor: AppColors.accent.withValues(alpha: 0.3),
                        child: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: AppColors.accent,
                            borderRadius: BorderRadius.circular(AppRadius.xs),
                          ),
                          child: const Icon(
                            Icons.account_tree,
                            color: Colors.white,
                            size: 20,
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'DME Client Manager',
                              style: theme.textTheme.titleSmall,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              'EAM Platform',
                              style: theme.textTheme.labelSmall,
                            ),
                          ],
                        ),
                      ),
                      NotificationsBell(
                        color: isDark ? AppColors.textSecondary : AppColors.lightTextSecondary,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.xl),

                // Core Navigation Destination Items
                ...widget.destinations.asMap().entries.map((entry) {
                  final idx = entry.key;
                  final dest = entry.value;
                  final isSelected = idx == widget.selectedIndex;
                  return _RailItem(
                    dest: dest,
                    isSelected: isSelected,
                    onTap: () => _openDest(context, dest),
                  );
                }),

                const Spacer(),
                
                // ── Theme / Preferences Panel ─────────────────────
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        isDark ? 'Dark Mode' : 'Light Mode',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: isDark ? AppColors.textSecondary : AppColors.lightTextSecondary,
                        ),
                      ),
                      Switch.adaptive(
                        value: isDark,
                        activeColor: AppColors.accent,
                        onChanged: (value) {
                          setState(() {
                            ThemeController.toggleTheme();
                          });
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                const Divider(indent: 16, endIndent: 16),

                // ── Developer Info Section ────────────────────────
                const DeveloperTile(),
                
                const Divider(indent: 16, endIndent: 16),

                // ── Consolidated Account/Profile Footer ───────────
                if (profile != null)
                  Padding(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Row(
                      children: [
                        // Dynamic GitHub Avatar
                        ClipRRect(
                          borderRadius: BorderRadius.circular(16), 
                          child: SizedBox(
                            width: 32,
                            height: 32,
                            child: Image.network(
                              'https://avatars.githubusercontent.com/u/89613146?v=4',
                              fit: BoxFit.cover,
                              cacheWidth: 64,
                              errorBuilder: (context, error, stackTrace) {
                                return Container(
                                  color: isDark ? AppColors.accentSurface : const Color(0xFFE0F2FE),
                                  alignment: Alignment.center,
                                  child: Text(
                                    (profile.fullName?.isNotEmpty == true ? profile.fullName![0] : 'U').toUpperCase(),
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: const Color.fromARGB(255, 99, 198, 255),
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        // User Context Information
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                profile.displayName,
                                style: theme.textTheme.labelMedium,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                profile.role.label.toUpperCase(),
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: const Color.fromARGB(255, 99, 198, 255),
                                  letterSpacing: 0.8,
                                ),
                              ),
                            ],
                          ),
                        ),
                        // Identity Control Menu (Change Password & Logout Actions)
                        PopupMenuButton<String>(
                          icon: Icon(
                            Icons.more_vert_rounded,
                            size: 18,
                            color: isDark ? AppColors.textTertiary : AppColors.lightTextTertiary,
                          ),
                          tooltip: 'Account Options',
                          position: PopupMenuPosition.under,
                          onSelected: (value) {
                            if (value == 'profile') {
                              context.push('/profile');
                            } else if (value == 'password') {
                              context.push('/change-password');
                            } else if (value == 'security') {
                              context.push('/device-management');
                            } else if (value == 'logout') {
                              confirmLogout(context);
                            }
                          },
                          itemBuilder: (BuildContext context) => [
                            const PopupMenuItem<String>(
                              value: 'profile',
                              child: Row(
                                children: [
                                  Icon(Icons.person_rounded, size: 18),
                                  SizedBox(width: 8),
                                  Text('My Profile'),
                                ],
                              ),
                            ),
                            const PopupMenuItem<String>(
                              value: 'password',
                              child: Row(
                                children: [
                                  Icon(Icons.lock_reset_rounded, size: 18),
                                  SizedBox(width: 8),
                                  Text('Change Password'),
                                ],
                              ),
                            ),
                            const PopupMenuItem<String>(
                              value: 'security',
                              child: Row(
                                children: [
                                  Icon(Icons.gpp_good_rounded, size: 18),
                                  SizedBox(width: 8),
                                  Text('Device Security'),
                                ],
                              ),
                            ),
                            const PopupMenuDivider(),
                            const PopupMenuItem<String>(
                              value: 'logout',
                              child: Row(
                                children: [
                                  Icon(Icons.logout_rounded, size: 18, color: Colors.redAccent),
                                  SizedBox(width: 8),
                                  Text('Sign Out', style: TextStyle(color: Colors.redAccent)),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: AppSpacing.xs),
              ],
            ),
          ),
          // Vertical layout divider separator line
          Container(width: 1, color: isDark ? AppColors.surface2 : AppColors.lightSurface2),
          // Primary Sub-Tree Content Viewport
          Expanded(
            child: Column(
              children: [
                Expanded(child: widget.child),
                const OfflineBanner(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RailItem extends StatelessWidget {
  const _RailItem({
    required this.dest,
    required this.isSelected,
    required this.onTap,
  });
  final _NavDest dest;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = ThemeController.isDarkMode;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xxs,
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: AppRadius.card,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm,
              vertical: AppSpacing.sm,
            ),
            decoration: BoxDecoration(
              color: isSelected
                  ? (isDark ? AppColors.accentSurface : const Color(0xFFE0F2FE))
                  : Colors.transparent,
              borderRadius: AppRadius.card,
            ),
            child: Row(
              children: [
                Icon(
                  dest.icon,
                  size: 20,
                  color: isSelected
                      ? const Color.fromARGB(255, 99, 211, 255)
                      : (isDark ? AppColors.textTertiary : AppColors.lightTextTertiary),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    dest.label,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: isSelected
                          ? const Color.fromARGB(255, 56, 199, 255)
                          : (isDark ? AppColors.textSecondary : AppColors.lightTextSecondary),
                      fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ),
                if (dest.badge > 0)
                  Badge(
                    label: Text('${dest.badge}'),
                    backgroundColor: AppColors.warning,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── Mobile: the design's bottom bar ─────────────────────────

class _MobileShell extends StatelessWidget {
  const _MobileShell({
    required this.destinations,
    required this.selectedIndex,
    required this.child,
  });

  final List<_NavDest> destinations;
  final int selectedIndex;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final isDark = ThemeController.isDarkMode;
    return Scaffold(
      backgroundColor: isDark ? AppColors.surface0 : AppColors.lightSurface0,
      body: child,
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const OfflineBanner(),
          _BottomBar(
            destinations: destinations,
            selectedIndex: selectedIndex,
            onSelect: (idx) => _openDest(context, destinations[idx]),
          ),
        ],
      ),
    );
  }
}

/// Bottom bar from the navbar design: a rounded #FAFCFF panel with a thin
/// outline (47.5 units → 67 dp, radius 7.58 → 10.7). The pale blue tile
/// glides to the tapped item with a slight overshoot.
class _BottomBar extends StatelessWidget {
  const _BottomBar({required this.destinations, required this.selectedIndex, required this.onSelect});
  final List<_NavDest> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelect;

  static const double height = 67;

  @override
  Widget build(BuildContext context) {
    final isDark = ThemeController.isDarkMode;
    final bottom = MediaQuery.of(context).padding.bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(4, 0, 4, 4 + bottom),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: isDark ? AppColors.surface1 : const Color(0xFFFAFCFF),
          borderRadius: BorderRadius.circular(10.7),
          border: Border.all(color: isDark ? AppColors.surface4 : const Color(0xFF231F20), width: 0.7),
        ),
        child: SizedBox(
          height: height,
          child: LayoutBuilder(
            builder: (context, box) {
              final itemW = box.maxWidth / destinations.length;
              final tileW = math.min(itemW - 4, 60.0);
              return Stack(
                children: [
                  AnimatedPositioned(
                    duration: const Duration(milliseconds: 420),
                    curve: Curves.easeOutBack,
                    left: itemW * selectedIndex + (itemW - tileW) / 2,
                    top: 4,
                    width: tileW,
                    height: height - 8,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: isDark ? AppColors.accentSurface : const Color(0xFFE9F4FF),
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      for (var i = 0; i < destinations.length; i++)
                        Expanded(
                          child: _BarItem(
                            dest: destinations[i],
                            selected: i == selectedIndex,
                            onTap: () {
                              HapticFeedback.selectionClick();
                              if (i != selectedIndex || destinations[i].path == _menuPath) onSelect(i);
                            },
                          ),
                        ),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _BarItem extends StatefulWidget {
  const _BarItem({required this.dest, required this.selected, required this.onTap});
  final _NavDest dest;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_BarItem> createState() => _BarItemState();
}

class _BarItemState extends State<_BarItem> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = ThemeController.isDarkMode;
    // Outlined #231F20 icons and #808285 labels; the selected tab is blue.
    final iconColor = widget.selected
        ? const Color(0xFF00AEEF)
        : (isDark ? AppColors.textPrimary : const Color(0xFF231F20));
    final labelColor = widget.selected
        ? const Color(0xFF00AEEF)
        : (isDark ? AppColors.textSecondary : const Color(0xFF808285));
    final dest = widget.dest;

    return Semantics(
      button: true,
      selected: widget.selected,
      label: dest.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _set(true),
        onTapUp: (_) => _set(false),
        onTapCancel: () => _set(false),
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _down ? 0.86 : 1,
          duration: Duration(milliseconds: _down ? 90 : 380),
          curve: _down ? Curves.easeOut : Curves.elasticOut,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 6),
              AnimatedScale(
                scale: widget.selected ? 1.06 : 1,
                duration: const Duration(milliseconds: 320),
                curve: Curves.easeOutBack,
                child: Badge(
                  isLabelVisible: dest.badge > 0,
                  label: Text('${dest.badge}'),
                  backgroundColor: AppColors.warning,
                  child: TweenAnimationBuilder<Color?>(
                    tween: ColorTween(end: iconColor),
                    duration: const Duration(milliseconds: 220),
                    builder: (context, c, _) => SvgPicture.asset(
                      'assets/icons/dashboard/${dest.svg}.svg',
                      height: 34,
                      colorFilter: ColorFilter.mode(c ?? iconColor, BlendMode.srcIn),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 3),
              AnimatedDefaultTextStyle(
                duration: const Duration(milliseconds: 220),
                style: GoogleFonts.poppins(
                  fontSize: 11.3,
                  fontWeight: widget.selected ? FontWeight.w400 : FontWeight.w300,
                  color: labelColor,
                  height: 1.1,
                ),
                child: Text(dest.label, maxLines: 1, overflow: TextOverflow.fade, softWrap: false),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavDest {
  const _NavDest({
    required this.icon,
    required this.svg,
    required this.label,
    required this.path,
    this.badge = 0,
  });
  final int badge;
  final IconData icon;

  /// Bottom bar icon in assets/icons/dashboard.
  final String svg;
  final String label;
  final String path;
}
