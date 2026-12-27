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
import '../../features/notifications/presentation/notifications_cubit.dart';

// Import your Blocs/Events to access them inside the refresh action
import '../../features/dashboard/presentation/bloc/dashboard_bloc.dart';
import '../../features/clients/presentation/bloc/clients_bloc.dart';
import 'app_header.dart';
import 'offline_banner.dart';
import 'portal.dart';
import 'section_wheel.dart';
import 'shell_bar.dart';
import 'side_menu.dart';

class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    final isDesktop = width >= AppConstants.tabletBreakpoint;
    final authState = context.watch<AuthBloc>().state;
    final me = authState is AuthAuthenticated ? authState.profile : null;
    final isAdmin = me?.isAdmin ?? false;
    final hasPortal = (me?.canUsePortal ?? false) || (me?.canManagePurchases ?? false);
    final awaitingReview =
        context.select<NotificationsCubit, int>((c) => c.state.awaitingReview);
    // The router's state, not the shell's: pages pushed on top count too.
    final location = GoRouter.of(context).state.matchedLocation;
    // Engineers, Approvals and Users live in the Menu (always last).
    final destinations = [
      const _NavDest(svg: 'nav_dashboard', label: 'Dashboard', path: '/dashboard'),
      const _NavDest(svg: 'nav_clients', label: 'Clients', path: '/clients'),
      if (hasPortal)
        _NavDest(
          svg: 'nav_challans',
          label: 'Portal',
          path: portalHome(context),
          wheel: portalSections(context, location),
        ),
      _NavDest(
        svg: 'nav_menu',
        label: 'Menu',
        path: _menuPath,
        badge: isAdmin ? awaitingReview : 0,
        // The menu itself comes first: a slow tap still opens it.
        wheel: [
          ('Menu', _menuPath, false),
          ('Notifications', '/notifications', false),
          if (isAdmin) ('Approvals', '/approvals', false),
          ('My Profile', '/profile', false),
        ],
      ),
    ];
    var selectedIdx = inPortal(location)
        ? destinations.indexWhere((d) => d.label == 'Portal')
        : destinations.indexWhere((d) => location.startsWith(d.path));
    // Pages opened from the menu keep the Menu tab lit.
    if (selectedIdx < 0) selectedIdx = menuPaths.any(location.startsWith) ? destinations.length - 1 : 0;

    // The shell's header takes the status bar inset; pages below it don't.
    // Read below the shell's Scaffold: above it the keyboard's height is still
    // in the MediaQuery, and every page would make room for it a second time.
    final page = ShellScope(
      child: Builder(
        builder: (context) => MediaQuery.removePadding(context: context, removeTop: true, child: child),
      ),
    );
    final header = [
      AppTopBar(
        title: pageTitle(location),
        // Only pages inside a section (/bills/<id>) get "Section › page".
        crumb: location.split('/').where((s) => s.isNotEmpty).length > 1,
        leading: isDesktop ? null : const AppLogo(height: 30, compact: true),
        // Phones have no sidebar: the title picks the Portal section.
        sections: !isDesktop && inPortal(location) ? portalSections(context, location) : null,
      ),
      PortalTabs(location: location),
    ];

    if (isDesktop) {
      return _DesktopShell(
        destinations: destinations,
        selectedIndex: selectedIdx,
        location: location,
        header: header,
        child: page,
      );
    }
    return _MobileShell(
      destinations: destinations,
      selectedIndex: selectedIdx,
      header: header,
      child: page,
    );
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

/// A page picked on the wheel of a bottom bar button.
void _openFromWheel(BuildContext context, String path) {
  final router = GoRouter.of(context);
  if (path == _menuPath) {
    showSideMenu(context);
  } else if (!menuPaths.contains(path)) {
    router.go(path);
  } else if (router.state.matchedLocation != path) {
    // Pushed, so back returns to the page the wheel was opened on.
    router.push(path);
  }
}

// ── Desktop: the sidebar of the desktop design ─────────────

class _DesktopShell extends StatefulWidget {
  const _DesktopShell({
    required this.destinations,
    required this.selectedIndex,
    required this.location,
    required this.header,
    required this.child,
  });

  final List<_NavDest> destinations;
  final int selectedIndex;
  final String location;
  final List<Widget> header;
  final Widget child;

  @override
  State<_DesktopShell> createState() => _DesktopShellState();
}

class _DesktopShellState extends State<_DesktopShell> {
  /// Portal opened or closed by hand; otherwise open while in it.
  bool? _portalOpen;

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
    final isDark = ThemeController.isDarkMode;
    final loc = widget.location;
    final portalOpen = _portalOpen ?? inPortal(loc);
    final sections = portalSections(context, loc);

    return Scaffold(
      backgroundColor: isDark ? AppColors.surface0 : AppColors.lightSurface0,
      body: Row(
        children: [
          Container(
            width: 230,
            color: isDark ? AppColors.surface1 : const Color(0xFFF1F2F2),
            child: ListView(
              padding: const EdgeInsets.only(top: AppSpacing.lg, bottom: AppSpacing.md),
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: InkWell(
                      onTap: () => _handleGlobalRefresh(context),
                      borderRadius: BorderRadius.circular(AppRadius.xs),
                      child: const AppLogo(height: 44),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.xl),
                for (final (idx, dest) in widget.destinations.indexed) ...[
                  _RailItem(
                    dest: dest,
                    isSelected: idx == widget.selectedIndex && dest.label != 'Portal',
                    trailing: dest.label == 'Portal'
                        ? AnimatedRotation(
                            turns: portalOpen ? 0 : -0.25,
                            duration: const Duration(milliseconds: 200),
                            child: const Icon(Icons.keyboard_arrow_down_rounded, size: 22),
                          )
                        : null,
                    onTap: dest.label == 'Portal'
                        ? () => setState(() => _portalOpen = !portalOpen)
                        : () => _openDest(context, dest),
                  ),
                  if (dest.label == 'Portal')
                    AnimatedSize(
                      duration: const Duration(milliseconds: 200),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment.topCenter,
                      child: portalOpen
                          ? Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                for (final (label, path, on) in sections)
                                  _SubItem(label: label, selected: on, onTap: () => context.go(path)),
                              ],
                            )
                          : const SizedBox(width: double.infinity),
                    ),
                ],
              ],
            ),
          ),
          Expanded(
            child: Column(
              children: [
                ...widget.header,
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

/// Dashboard, Clients, Portal, Menu: big grey labels (design: Inter Tight
/// bold 16, #58595B); the open page gets the black tile.
class _RailItem extends StatelessWidget {
  const _RailItem({
    required this.dest,
    required this.isSelected,
    required this.onTap,
    this.trailing,
  });
  final _NavDest dest;
  final bool isSelected;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final isDark = ThemeController.isDarkMode;
    final grey = isDark ? AppColors.textSecondary : const Color(0xFF58595B);
    final color = isSelected ? headerCyan : grey;
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.sm, 2, AppSpacing.sm, 2),
      child: Material(
        color: isSelected ? (isDark ? AppColors.surface3 : Colors.black) : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: 10),
            child: IconTheme(
              data: IconThemeData(color: color),
              child: Row(
                children: [
                  // Same drawings as the phone's bottom bar.
                  SvgPicture.asset(
                    'assets/icons/dashboard/${dest.svg}.svg',
                    height: 26,
                    colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Flexible(
                    child: Text(
                      dest.label,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.interTight(fontSize: 19, fontWeight: FontWeight.w700, color: color),
                    ),
                  ),
                  if (trailing != null) ...[const SizedBox(width: 6), trailing!],
                  if (dest.badge > 0) ...[
                    const Spacer(),
                    Badge(label: Text('${dest.badge}'), backgroundColor: AppColors.warning),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Sales / Purchases / Inventory under Portal; the open one is a black
/// tile with cyan text running to the sidebar's edge.
class _SubItem extends StatelessWidget {
  const _SubItem({required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = ThemeController.isDarkMode;
    return Padding(
      padding: const EdgeInsets.only(left: 56, top: 3, bottom: 3),
      child: Material(
        color: selected ? (isDark ? AppColors.surface3 : Colors.black) : Colors.transparent,
        borderRadius: const BorderRadius.horizontal(left: Radius.circular(6)),
        child: InkWell(
          onTap: selected ? null : onTap,
          borderRadius: const BorderRadius.horizontal(left: Radius.circular(6)),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: 8),
            child: Text(
              label,
              style: GoogleFonts.interTight(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: selected ? headerCyan : (isDark ? AppColors.textSecondary : const Color(0xFF606060)),
              ),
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
    required this.header,
    required this.child,
  });

  final List<_NavDest> destinations;
  final int selectedIndex;
  final List<Widget> header;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final isDark = ThemeController.isDarkMode;
    return Scaffold(
      backgroundColor: isDark ? AppColors.surface0 : AppColors.lightSurface0,
      body: Column(children: [...header, Expanded(child: child)]),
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

  /// Hold and slide up for the pages behind a button, where there are some.
  Widget _held(BuildContext context, _NavDest dest, Widget item) => dest.wheel.length < 2
      ? item
      : HoldWheel(
          above: true,
          pages: dest.wheel,
          onPick: (path) => _openFromWheel(context, path),
          builder: (_, __) => item,
        );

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
                          child: _held(
                            context,
                            destinations[i],
                            _BarItem(
                              dest: destinations[i],
                              selected: i == selectedIndex,
                              onTap: () {
                                HapticFeedback.selectionClick();
                                if (i != selectedIndex || destinations[i].path == _menuPath) onSelect(i);
                              },
                            ),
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
      hint: dest.wheel.length < 2 ? null : 'Hold and slide up for its pages',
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
    required this.svg,
    required this.label,
    required this.path,
    this.badge = 0,
    this.wheel = const [],
  });
  final int badge;

  /// Bottom bar: the pages to pick from while the button is held.
  final List<WheelPage> wheel;

  /// Bottom bar icon in assets/icons/dashboard.
  final String svg;
  final String label;
  final String path;
}
