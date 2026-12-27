// lib/features/notifications/presentation/notifications_screen.dart

import '../../../core/shell/shell_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/design_type.dart';
import '../../../core/utils/error_formatter.dart';
import '../../../core/utils/feedback.dart';
import '../../../shared/widgets/confirm_dialog.dart';
import '../../../shared/widgets/design_kit.dart';
import '../data/notifications_repository.dart';
import 'notifications_cubit.dart';
import 'push_notifications.dart';
import '../../../core/shell/sub_page.dart';

/// Heading a notification is listed under.
String notificationDay(DateTime at, DateTime now) {
  final day = DateUtils.dateOnly(at);
  if (!day.isBefore(DateUtils.dateOnly(now))) return 'Today';
  if (day == DateTime(now.year, now.month, now.day - 1)) return 'Yesterday';
  return 'Earlier';
}

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  @override
  void initState() {
    super.initState();
    context.read<NotificationsCubit>().refresh();
  }

  Future<void> _guard(Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      if (mounted) AppFeedback.error(context, ErrorFormatter.format(e));
    }
  }

  void _open(AppNotification n) {
    final cubit = context.read<NotificationsCubit>();
    cubit.markRead(n);
    final link = n.link;
    if (link != null && link.isNotEmpty) context.push(link);
  }

  Future<void> _allowPopUps() async {
    await context.read<PushNotifications>().askWebPermission();
    if (mounted) setState(() {});
  }

  Future<void> _clearAll() async {
    final cubit = context.read<NotificationsCubit>();
    final ok = await ConfirmDialog.show(
      context,
      title: 'Clear all notifications?',
      message: 'They are deleted for good. Approvals and requests still waiting are not affected.',
      confirmLabel: 'Clear all',
      destructive: true,
    );
    if (ok) await _guard(cubit.clearAll);
  }

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<NotificationsCubit>();
    final push = context.read<PushNotifications>();

    final menuText = DesignType.elms(15, DesignInk.primary, FontWeight.w400);

    return Scaffold(
      backgroundColor: AppColors.surface0,
      appBar: ShellBar(
        leading: const SubPageBackButton(),
        title: const Text('Notifications'),
        actions: [
          BlocBuilder<NotificationsCubit, NotificationsState>(
            builder: (context, state) => PopupMenuButton<String>(
              enabled: state.items.isNotEmpty,
              onSelected: (value) {
                if (value == 'read') _guard(cubit.markAllRead);
                if (value == 'clear') _clearAll();
              },
              itemBuilder: (_) => [
                if (state.unread > 0)
                  PopupMenuItem(value: 'read', child: Text('Mark all as read', style: menuText)),
                PopupMenuItem(value: 'clear', child: Text('Clear all', style: menuText)),
              ],
            ),
          ),
        ],
      ),
      body: BlocBuilder<NotificationsCubit, NotificationsState>(
        builder: (context, state) {
          final now = DateTime.now();
          final days = <String, List<AppNotification>>{};
          for (final n in state.items) {
            days.putIfAbsent(notificationDay(n.createdAt.toLocal(), now), () => []).add(n);
          }
          return RefreshIndicator(
            onRefresh: cubit.refresh,
            child: ListView(
              padding: const EdgeInsets.all(AppSpacing.md),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (push.webNeedsPermission) _AllowPopUps(onAllow: _allowPopUps),
                        if (state.items.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 120),
                            child: Text(
                              'No notifications',
                              textAlign: TextAlign.center,
                              style: DesignType.elms(16, DesignInk.subtitle, FontWeight.w400),
                            ),
                          ),
                        for (final MapEntry(key: day, value: items) in days.entries) ...[
                          Padding(
                            padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                            child: Text(day, style: DesignType.elms(16, DesignInk.primary, FontWeight.w500)),
                          ),
                          DesignRowCard(
                            children: [
                              for (final n in items)
                                Dismissible(
                                  key: ValueKey(n.id),
                                  background: const _ClearBackground(Alignment.centerLeft),
                                  secondaryBackground: const _ClearBackground(Alignment.centerRight),
                                  onDismissed: (_) {
                                    HapticFeedback.lightImpact();
                                    _guard(() => cubit.clear(n));
                                  },
                                  child: _NotificationRow(
                                    notification: n,
                                    showDate: day == 'Earlier',
                                    onTap: () => _open(n),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: AppSpacing.lg),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Web only: a browser shows notifications only after the user allows it.
class _AllowPopUps extends StatelessWidget {
  const _AllowPopUps({required this.onAllow});
  final VoidCallback onAllow;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.lg),
        child: DesignCard(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Get pop-ups in this browser', style: DesignType.elms(16, DesignInk.primary, FontWeight.w500)),
                    const SizedBox(height: 4),
                    Text(
                      'For new approvals, payments and requests',
                      style: DesignType.elms(14, DesignInk.subtitle, FontWeight.w400).copyWith(height: 1.35),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              ElevatedButton(
                onPressed: onAllow,
                style: DesignLook.pill(DesignLook.action),
                child: const Text('Allow'),
              ),
            ],
          ),
        ),
      );
}

/// Shows behind a notification while it is swiped away.
class _ClearBackground extends StatelessWidget {
  const _ClearBackground(this.side);
  final Alignment side;

  @override
  Widget build(BuildContext context) => Container(
        color: DesignLook.dangerText.withValues(alpha: 0.12),
        alignment: side,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Text('Clear', style: DesignType.elms(15, DesignLook.dangerText, FontWeight.w500)),
      );
}

class _NotificationRow extends StatelessWidget {
  const _NotificationRow({required this.notification, required this.showDate, required this.onTap});
  final AppNotification notification;
  final bool showDate;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final n = notification;
    final small = DesignType.elms(14, DesignInk.subtitle, FontWeight.w400).copyWith(height: 1.35);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: SizedBox.square(
                dimension: 8,
                child: n.isRead
                    ? null
                    : Semantics(
                        label: 'Unread',
                        child: DecoratedBox(decoration: BoxDecoration(color: DesignLook.link, shape: BoxShape.circle)),
                      ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          n.title,
                          style: DesignType.elms(16, DesignInk.primary, n.isRead ? FontWeight.w400 : FontWeight.w600),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        DateFormat(showDate ? 'd MMM, h:mm a' : 'h:mm a').format(n.createdAt.toLocal()),
                        style: small.copyWith(fontSize: 13, fontFeatures: const [FontFeature.tabularFigures()]),
                      ),
                      // Kept when there is nothing to open, so the times line up.
                      SizedBox(
                        width: 24,
                        child: n.link == null
                            ? null
                            : Align(
                                alignment: Alignment.topRight,
                                child: Icon(Icons.chevron_right_rounded, size: 20, color: DesignInk.subtitle),
                              ),
                      ),
                    ],
                  ),
                  if (n.body?.isNotEmpty ?? false) ...[
                    const SizedBox(height: 4),
                    Text(n.body!, style: small),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Bell with unread count; opens the notifications screen.
class NotificationsBell extends StatelessWidget {
  const NotificationsBell({
    super.key,
    this.color,
    this.icon = Icons.notifications_rounded,
    this.size,
  });
  final Color? color;
  final IconData icon;
  final double? size;

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<NotificationsCubit, NotificationsState>(
      buildWhen: (p, c) => p.unread != c.unread,
      builder: (context, state) => IconButton(
        tooltip: 'Notifications',
        onPressed: () => context.push('/notifications'),
        icon: Badge(
          isLabelVisible: state.unread > 0,
          label: Text(state.unread > 99 ? '99+' : '${state.unread}'),
          child: Icon(icon, color: color, size: size),
        ),
      ),
    );
  }
}
