// lib/core/shell/app_header.dart
//
// The bar on top of every page in the shell (desktop design): the page's
// section title on the left; theme, notifications and the account avatar
// in an outlined pill on the right. On phones the logo sits before the title.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../features/auth/presentation/bloc/auth_bloc.dart';
import '../../features/auth/presentation/confirm_logout.dart';
import '../../features/notifications/presentation/notifications_screen.dart';
import '../../shared/widgets/role_avatar.dart';
import '../constants/app_constants.dart';
import '../theme/app_theme.dart';
import '../theme/design_type.dart';
import '../theme/theme_controller.dart';
import 'portal.dart';
import 'shell_bar.dart';

/// Title color of the design (#00DFD5).
const headerCyan = Color(0xFF00DFD5);

/// The section a location belongs to, as the header shows it.
String pageTitle(String location) {
  if (salesTabs.any((t) => location.startsWith(t.path))) return 'Sales';
  const titles = {
    '/dashboard': 'Dashboard',
    '/clients': 'Clients',
    '/purchases': 'Purchases',
    '/inventory': 'Inventory',
    '/engineers': 'Engineers',
    '/approvals': 'Approvals',
    '/users': 'Users',
    '/trash': 'Trash',
    '/notifications': 'Notifications',
    '/profile': 'My Profile',
    '/change-password': 'Change Password',
    '/device-management': 'Device Security',
  };
  for (final e in titles.entries) {
    if (location.startsWith(e.key)) return e.value;
  }
  return '';
}

/// The logo mark with "client manager" beside it (or alone when [compact]).
class AppLogo extends StatelessWidget {
  const AppLogo({super.key, this.height = 40, this.compact = false});
  final double height;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final dark = ThemeController.isDarkMode;
    final mark = SvgPicture.asset(
      dark ? 'assets/icons/cm_mark_white.svg' : 'assets/icons/cm_mark.svg',
      height: height,
      semanticsLabel: AppStrings.appName,
    );
    if (compact) return mark;
    final style = GoogleFonts.comfortaa(
      fontSize: height * 0.3,
      height: 1.05,
      fontWeight: FontWeight.w700,
      color: dark ? Colors.white : Colors.black,
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        mark,
        const SizedBox(width: 8),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: [Text('client', style: style), Text('manager', style: style)],
        ),
      ],
    );
  }
}

/// Title on the left, [HeaderPill] on the right, a line below. The top
/// page's back button, title and actions ([shellHeader]) join it, so every
/// page has this one header.
class AppTopBar extends StatelessWidget {
  const AppTopBar({super.key, required this.title, this.leading, this.sections, this.crumb = true});

  /// The section, e.g. "Sales".
  final String title;

  /// Show [title] before the page's own title on desktop.
  final bool crumb;

  /// Shown when the page has no back button (the logo on phones).
  final Widget? leading;

  /// When given, the title opens a menu of these (label, path, open now).
  final List<(String, String, bool)>? sections;

  @override
  Widget build(BuildContext context) {
    final dark = ThemeController.isDarkMode;
    final top = MediaQuery.of(context).padding.top;
    final desktop = MediaQuery.of(context).size.width >= AppConstants.tabletBreakpoint;
    final big = GoogleFonts.interTight(fontSize: desktop ? 22 : 19, fontWeight: FontWeight.w700, color: headerCyan);
    final ink = dark ? AppColors.textPrimary : Colors.black;
    return Container(
      padding: EdgeInsets.fromLTRB(desktop ? AppSpacing.lg : 8, top + (desktop ? 12 : 6), 12, desktop ? 12 : 6),
      decoration: BoxDecoration(
        color: dark ? AppColors.surface0 : Colors.white,
        border: Border(bottom: BorderSide(color: dark ? AppColors.surface3 : const Color(0xFF231F20))),
      ),
      child: ValueListenableBuilder<ShellHeaderData?>(
        valueListenable: shellHeader,
        builder: (context, page, _) {
          final lead = page?.leading ?? leading;
          return IconTheme.merge(
            data: IconThemeData(color: ink),
            child: Row(
              children: [
                if (lead != null) ...[lead, const SizedBox(width: 6)] else if (desktop) const SizedBox(width: 8),
                Expanded(
                  child: page?.title == null && (sections?.length ?? 0) > 1
                      ? Align(
                          alignment: Alignment.centerLeft,
                          child: PopupMenuButton<String>(
                            tooltip: 'Portal section',
                            position: PopupMenuPosition.under,
                            onSelected: (path) => context.go(path),
                            itemBuilder: (_) => [
                              for (final (label, path, on) in sections!)
                                PopupMenuItem(
                                  value: path,
                                  enabled: !on,
                                  child: Text(label, style: TextStyle(fontWeight: on ? FontWeight.w800 : null)),
                                ),
                            ],
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: big)),
                                const Icon(Icons.keyboard_arrow_down_rounded, color: headerCyan),
                              ],
                            ),
                          ),
                        )
                      : page?.title == null
                          ? Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: big)
                          : Row(
                              children: [
                                // Desktop: "Sales  ›  INV0001"; phones: the page alone.
                                if (desktop && crumb && title.isNotEmpty) ...[
                                  Text(title, style: big),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 8),
                                    child: Icon(Icons.chevron_right_rounded, color: ink.withValues(alpha: 0.5)),
                                  ),
                                ],
                                Flexible(
                                  child: DefaultTextStyle(
                                    style: big.copyWith(color: desktop ? ink : headerCyan),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    child: page!.title!,
                                  ),
                                ),
                              ],
                            ),
                ),
                ...?page?.actions,
                const SizedBox(width: 6),
                // Phones: a page's own buttons need the room; theme and
                // notifications move into the avatar's menu.
                HeaderPill(compact: !desktop && (page?.actions.isNotEmpty ?? false)),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Theme toggle, notifications and the role avatar in an outlined pill
/// (design: 106.5 × 32.93 → 150 × 46, stroke #58595B). The avatar opens
/// the account menu.
class HeaderPill extends StatelessWidget {
  const HeaderPill({super.key, this.compact = false});

  /// Only the avatar; its menu also has notifications and the theme.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final ink = DesignInk.primary;
    final auth = context.watch<AuthBloc>().state;
    final profile = auth is AuthAuthenticated ? auth.profile : null;
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: ThemeController.themeModeNotifier,
      builder: (context, _, __) {
        final isDark = ThemeController.isDarkMode;
        return Container(
          height: 46,
          padding: EdgeInsets.only(left: compact ? 3 : 6, right: compact ? 3 : 4),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(23),
            border: Border.all(color: isDark ? AppColors.textTertiary : DesignInk.outline, width: 1.4),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!compact)
                IconButton(
                  tooltip: isDark ? 'Switch to Light Mode' : 'Switch to Dark Mode',
                  onPressed: () {
                    HapticFeedback.mediumImpact();
                    ThemeController.toggleTheme();
                  },
                  icon: isDark
                      ? Icon(Icons.dark_mode_rounded, size: 22, color: ink)
                      : SizedBox.square(dimension: 22, child: CustomPaint(painter: _SunPainter(ink))),
                ),
              if (!compact) ...[
                NotificationsBell(icon: Icons.notifications_active_rounded, size: 24, color: ink),
                const SizedBox(width: 4),
              ],
              if (profile != null)
                PopupMenuButton<String>(
                  tooltip: '${profile.displayName} · ${profile.role.label}',
                  position: PopupMenuPosition.under,
                  padding: EdgeInsets.zero,
                  onSelected: (v) => switch (v) {
                    'logout' => confirmLogout(context),
                    'theme' => ThemeController.toggleTheme(),
                    _ => context.push(v),
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem<String>(
                      enabled: false,
                      child: Text('${profile.displayName}\n${profile.role.label}'),
                    ),
                    const PopupMenuDivider(),
                    if (compact) ...[
                      PopupMenuItem(
                        value: 'theme',
                        child: Row(
                          children: [
                            Icon(isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded, size: 18),
                            const SizedBox(width: 8),
                            Text(isDark ? 'Light mode' : 'Dark mode'),
                          ],
                        ),
                      ),
                      const PopupMenuItem(
                        value: '/notifications',
                        child: Row(children: [
                          Icon(Icons.notifications_rounded, size: 18),
                          SizedBox(width: 8),
                          Text('Notifications'),
                        ],),
                      ),
                    ],
                    for (final (path, icon, label) in [
                      ('/profile', Icons.person_rounded, 'My Profile'),
                      ('/change-password', Icons.lock_reset_rounded, 'Change Password'),
                      ('/device-management', Icons.gpp_good_rounded, 'Device Security'),
                    ])
                      PopupMenuItem(
                        value: path,
                        child: Row(children: [Icon(icon, size: 18), const SizedBox(width: 8), Text(label)]),
                      ),
                    const PopupMenuDivider(),
                    const PopupMenuItem(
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
                  child: RoleAvatar(role: profile.role, size: 38),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// The design's sun: filled center (r 2.72) with eight round-capped rays.
class _SunPainter extends CustomPainter {
  _SunPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final k = size.width / 14.4; // design sun spans ~14.4 units
    canvas.drawCircle(c, 2.72 * k, Paint()..color = color);
    final ray = Paint()
      ..color = color
      ..strokeWidth = 1.0 * k
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 8; i++) {
      final a = i * math.pi / 4;
      final dir = Offset(math.cos(a), math.sin(a));
      canvas.drawLine(c + dir * (4.6 * k), c + dir * (7.2 * k), ray);
    }
  }

  @override
  bool shouldRepaint(_SunPainter old) => old.color != color;
}
