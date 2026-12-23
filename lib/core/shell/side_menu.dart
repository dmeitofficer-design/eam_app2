// lib/core/shell/side_menu.dart
//
// The Menu tab: a panel that slides in from the right over a blurred page,
// like Facebook's menu. It holds the pages that left the bottom bar
// (Engineers, Approvals, Users), the Machine Library and account settings.

import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/data/models/user_profile.dart';
import '../../features/auth/presentation/bloc/auth_bloc.dart';
import '../../features/auth/presentation/confirm_logout.dart';
import '../../features/bills/presentation/screens/company_settings_page.dart';
import '../../features/clients/presentation/screens/machine_config_page.dart';
import '../../features/config/data/repositories/config_repository.dart';
import '../../features/config/presentation/bloc/config_bloc.dart';
import '../../features/config/presentation/widgets/developer_footer.dart';
import '../../features/notifications/presentation/notifications_cubit.dart';
import '../../shared/widgets/design_kit.dart';
import '../../shared/widgets/role_avatar.dart';
import '../constants/app_constants.dart';
import '../theme/app_theme.dart';
import '../theme/design_type.dart';
import '../theme/theme_controller.dart';
import 'sub_page.dart';

/// Routes reached from the menu; the Menu tab shows as selected on them.
const menuPaths = [
  '/engineers',
  '/approvals',
  '/users',
  '/trash',
  '/profile',
  '/change-password',
  '/device-management',
  '/notifications',
];

Future<void> showSideMenu(BuildContext context) {
  HapticFeedback.lightImpact();
  return showGeneralDialog<void>(
    context: context,
    useRootNavigator: true,
    barrierDismissible: true,
    barrierLabel: 'Close menu',
    barrierColor: Colors.black.withValues(alpha: 0.28),
    transitionDuration: const Duration(milliseconds: 320),
    pageBuilder: (_, __, ___) => const _SideMenu(),
    transitionBuilder: (context, anim, __, child) {
      final t = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
      return BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 8 * t.value, sigmaY: 8 * t.value),
        child: SlideTransition(
          position: Tween(begin: Offset(_fromLeft(context) ? -1 : 1, 0), end: Offset.zero).animate(t),
          child: child,
        ),
      );
    },
  );
}

/// Desktop: the Menu button is in the left sidebar, so the panel comes from
/// the left. Phones: from the right, above the bottom bar's Menu tab.
bool _fromLeft(BuildContext context) => MediaQuery.of(context).size.width >= AppConstants.tabletBreakpoint;

class _Entry {
  const _Entry(this.icon, this.label, this.onTap, {this.badge = 0});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final int badge;
}

class _SideMenu extends StatelessWidget {
  const _SideMenu();

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthBloc>().state;
    if (auth is! AuthAuthenticated) return const SizedBox.shrink();
    final me = auth.profile;
    final awaiting = context.select<NotificationsCubit, int>((c) => c.state.awaitingReview);
    final unread = context.select<NotificationsCubit, int>((c) => c.state.unread);
    final width = MediaQuery.of(context).size.width;
    final router = GoRouter.of(context);

    void go(String path) {
      HapticFeedback.selectionClick();
      Navigator.of(context).pop();
      // Pushed, so its back button returns here (see MenuReturnScope).
      router.push(path, extra: fromMenu);
    }

    void openLibrary() {
      HapticFeedback.selectionClick();
      final nav = Navigator.of(context);
      final repo = context.read<ConfigRepository>();
      nav.pop();
      nav.push(MaterialPageRoute<void>(
        builder: (_) => BlocProvider(
          create: (_) => ConfigBloc(repository: repo)..add(ConfigLoadRequested()),
          child: const MachineConfigPage(),
        ),
      ),).then((_) {
        // Back from the library lands on the menu again.
        if (nav.mounted) showSideMenu(nav.context);
      });
    }

    final shortcuts = [
      if (me.canSeeEngineers) _Entry(Icons.engineering_outlined, 'Engineers', () => go('/engineers')),
      if (me.isAdmin)
        _Entry(Icons.fact_check_outlined, 'Approvals', () => go('/approvals'), badge: awaiting),
      if (me.isAdmin) _Entry(Icons.manage_accounts_outlined, 'Users', () => go('/users')),
      if (me.isAdmin) _Entry(Icons.precision_manufacturing_outlined, 'Machine Library', openLibrary),
      if (me.isAdmin)
        _Entry(Icons.business_outlined, 'Company Settings', () {
          HapticFeedback.selectionClick();
          final nav = Navigator.of(context)..pop();
          nav.push(MaterialPageRoute<void>(builder: (_) => const CompanySettingsPage()));
        }),
      _Entry(Icons.notifications_outlined, 'Notifications', () => go('/notifications'), badge: unread),
      if (me.canSeeTrash) _Entry(Icons.delete_outlined, 'Trash', () => go('/trash')),
    ];
    final account = [
      _Entry(Icons.person_outlined, 'My Profile', () => go('/profile')),
      _Entry(Icons.lock_reset_outlined, 'Change Password', () => go('/change-password')),
      _Entry(Icons.gpp_good_outlined, 'Device Security', () => go('/device-management')),
    ];

    return _panel(context, me, shortcuts, account, width, go);
  }

  Widget _panel(
    BuildContext context,
    UserProfile me,
    List<_Entry> shortcuts,
    List<_Entry> account,
    double width,
    void Function(String) go,
  ) {
    final left = _fromLeft(context);
    return Align(
      alignment: left ? Alignment.centerLeft : Alignment.centerRight,
      child: GestureDetector(
        // Swipe back towards the edge it came from to close.
        onHorizontalDragEnd: (d) {
          final v = d.primaryVelocity ?? 0;
          if (left ? v < -300 : v > 300) Navigator.of(context).pop();
        },
        child: Material(
          color: AppColors.surface0,
          elevation: 12,
          shadowColor: Colors.black45,
          borderRadius: left
              ? const BorderRadius.horizontal(right: Radius.circular(20))
              : const BorderRadius.horizontal(left: Radius.circular(20)),
          clipBehavior: Clip.antiAlias,
          child: SizedBox(
            width: width < 440 ? width * 0.88 : 380,
            height: double.infinity,
            child: SafeArea(
              left: left,
              right: !left,
              child: ListView(
                padding: const EdgeInsets.all(8),
                children: [
                  _ProfileHeader(profile: me, onTap: () => go('/profile')),
                  const _Label('Shortcuts'),
                  _Group(children: [for (final e in shortcuts) _Row(entry: e)]),
                  const _Label('Settings & account'),
                  _Group(children: [const _ThemeRow(), for (final e in account) _Row(entry: e)]),
                  const SizedBox(height: 16),
                  _LogoutButton(onPressed: () {
                    final nav = Navigator.of(context);
                    final shell = nav.context;
                    nav.pop();
                    confirmLogout(shell);
                  },),
                  const SizedBox(height: 8),
                  const Center(child: DeveloperFooter()),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ProfileHeader extends StatelessWidget {
  const _ProfileHeader({required this.profile, required this.onTap});
  final UserProfile profile;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: const BoxDecoration(gradient: DesignLook.gradient),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 4, 0),
              child: Row(
                children: [
                  Expanded(child: Text('Menu', style: DesignType.oddlini(20, Colors.white))),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded, color: Colors.white),
                  ),
                ],
              ),
            ),
            InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: Row(
                  children: [
                    // The avatar's own surface, so its figure shows in dark mode.
                    DecoratedBox(
                      decoration: BoxDecoration(color: AppColors.surface0, shape: BoxShape.circle),
                      child: Padding(
                        padding: const EdgeInsets.all(2),
                        child: RoleAvatar(role: profile.role, size: 44),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            profile.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: DesignType.elms(16, Colors.white, FontWeight.w600),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            [profile.role.label, if (profile.email != null) profile.email!].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: DesignType.elms(13, Colors.white, FontWeight.w400),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Icon(Icons.chevron_right_rounded, color: Colors.white, size: 20),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 20, 12, 8),
        child: Text(text, style: DesignType.elms(13, DesignInk.subtitle, FontWeight.w500)),
      );
}

/// Card of menu rows; one height, icon column and label column for all.
class _Group extends StatelessWidget {
  const _Group({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => DesignCard(
        padding: EdgeInsets.zero,
        child: ListTileTheme(
          data: ListTileTheme.of(context).copyWith(
            dense: true,
            minTileHeight: 44,
            minVerticalPadding: 0,
            horizontalTitleGap: 12,
            minLeadingWidth: 20,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
            shape: const RoundedRectangleBorder(),
          ),
          child: Column(children: children),
        ),
      );
}

class _Row extends StatelessWidget {
  const _Row({required this.entry});
  final _Entry entry;

  @override
  Widget build(BuildContext context) => ListTile(
        onTap: entry.onTap,
        leading: Icon(entry.icon, color: DesignInk.subtitle, size: 20),
        title: Text(entry.label, style: DesignType.elms(15, DesignInk.primary, FontWeight.w400)),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (entry.badge > 0) ...[
              Badge(
                label: Text(entry.badge > 99 ? '99+' : '${entry.badge}'),
                backgroundColor: DesignLook.action,
                textColor: DesignLook.onAction,
                largeSize: 20,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                textStyle: DesignType.elms(12, DesignLook.onAction, FontWeight.w600),
              ),
              const SizedBox(width: 8),
            ],
            Icon(Icons.chevron_right_rounded, color: DesignInk.subtitle, size: 20),
          ],
        ),
      );
}

class _ThemeRow extends StatelessWidget {
  const _ThemeRow();

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<ThemeMode>(
        valueListenable: ThemeController.themeModeNotifier,
        builder: (context, _, __) => SwitchListTile.adaptive(
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          value: ThemeController.isDarkMode,
          onChanged: (_) {
            HapticFeedback.selectionClick();
            ThemeController.toggleTheme();
          },
          secondary: Icon(Icons.dark_mode_outlined, color: DesignInk.subtitle, size: 20),
          title: Text('Dark mode', style: DesignType.elms(15, DesignInk.primary, FontWeight.w400)),
        ),
      );
}

class _LogoutButton extends StatelessWidget {
  const _LogoutButton({required this.onPressed});
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 44,
        child: OutlinedButton.icon(
          onPressed: onPressed,
          icon: const Icon(Icons.logout_rounded, size: 20),
          label: Text('Log out', style: DesignType.elms(15, DesignLook.dangerText, FontWeight.w500)),
          style: OutlinedButton.styleFrom(
            foregroundColor: DesignLook.dangerText,
            backgroundColor: DesignLook.surface,
            shape: const StadiumBorder(),
            side: BorderSide(color: DesignLook.fieldLine),
          ),
        ),
      );
}
