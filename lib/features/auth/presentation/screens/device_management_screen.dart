// lib/features/auth/presentation/screens/device_management_screen.dart
//
// Device Security, in the Users / Profile look: the blue header, a card to
// sign out every other device, and one card per signed-in session.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:shimmer/shimmer.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/shell/sub_page.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/design_type.dart';
import '../../../../core/utils/error_formatter.dart';
import '../../../../core/utils/feedback.dart';
import '../../../../shared/widgets/confirm_dialog.dart';
import '../../../../shared/widgets/design_kit.dart';
import '../bloc/device_management_bloc.dart';
import '../bloc/device_management_event.dart';
import '../bloc/device_management_state.dart';

class DeviceManagementScreen extends StatefulWidget {
  const DeviceManagementScreen({super.key});

  @override
  State<DeviceManagementScreen> createState() => _DeviceManagementScreenState();
}

class _DeviceManagementScreenState extends State<DeviceManagementScreen> {
  /// Last list shown, kept on screen while an action reloads it.
  List<Map<String, dynamic>>? _sessions;

  DeviceManagementBloc get _bloc => context.read<DeviceManagementBloc>();

  @override
  void initState() {
    super.initState();
    _fetchSessions();
  }

  void _fetchSessions() => _bloc.add(FetchSessionsRequested());

  Future<void> _refresh() async {
    _fetchSessions();
    await _bloc.stream.firstWhere((s) => s is! DeviceManagementLoading);
  }

  Future<void> _signOutOthers() async {
    final ok = await ConfirmDialog.show(
      context,
      title: 'Sign out other devices?',
      message: 'Every other phone or computer signed in to your account is logged out. '
          'This device stays signed in.',
      confirmLabel: 'Sign out',
      destructive: true,
      icon: Icons.phonelink_erase_rounded,
    );
    if (ok && mounted) _bloc.add(LogOutOtherDevicesRequested());
  }

  Future<void> _remove(String id) async {
    final ok = await ConfirmDialog.show(
      context,
      title: 'Sign out this device?',
      message: 'That session is logged out and will need the password to sign in again.',
      confirmLabel: 'Sign out',
      destructive: true,
      icon: Icons.devices_other_rounded,
    );
    if (ok && mounted) _bloc.add(TerminateSessionRequested(id));
  }

  @override
  Widget build(BuildContext context) {
    final isDesktop = MediaQuery.of(context).size.width >= AppConstants.tabletBreakpoint;

    return Scaffold(
      backgroundColor: AppColors.surface0,
      body: SafeArea(
        child: BlocConsumer<DeviceManagementBloc, DeviceManagementState>(
          listener: (context, state) {
            if (state is SessionsLoaded) setState(() => _sessions = state.sessions);
            if (state is SessionActionSuccess) {
              unawaited(HapticFeedback.lightImpact());
              AppFeedback.success(context, state.message);
              _fetchSessions();
            }
            if (state is DeviceManagementFailure && _sessions != null) {
              unawaited(HapticFeedback.mediumImpact());
              AppFeedback.error(context, ErrorFormatter.format(state.error));
            }
          },
          builder: (context, state) {
            final busy = state is DeviceManagementLoading;
            return Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: isDesktop ? 720 : double.infinity),
                child: RefreshIndicator(
                  color: DesignLook.blueDeep,
                  backgroundColor: AppColors.surface1,
                  onRefresh: _refresh,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(8, 8, 8, 24),
                    children: [
                      DesignHeader(
                        title: 'Device Security',
                        subtitle: 'Phones and computers signed in to your account',
                        onBack: () => goBack(context),
                        trailing: IconButton(
                          tooltip: 'Refresh',
                          onPressed: busy ? null : _fetchSessions,
                          icon: const Icon(Icons.refresh_rounded, color: Colors.white),
                        ),
                      ),
                      const SizedBox(height: 14),
                      _SignOutOthersCard(busy: busy, onPressed: _signOutOthers),
                      const SizedBox(height: 22),
                      DesignSectionTitle(
                        _sessions == null ? 'Active sessions' : 'Active sessions · ${_sessions!.length}',
                      ),
                      const SizedBox(height: 10),
                      ..._sessionList(state),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  List<Widget> _sessionList(DeviceManagementState state) {
    final sessions = _sessions;
    if (sessions == null) {
      if (state is DeviceManagementFailure) {
        return [_ErrorCard(message: ErrorFormatter.format(state.error), onRetry: _fetchSessions)];
      }
      return const [_SessionSkeleton()];
    }
    if (sessions.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 32),
          child: Text(
            'No signed-in devices found.',
            textAlign: TextAlign.center,
            style: DesignType.elms(14, DesignInk.muted, FontWeight.w300),
          ),
        ),
      ];
    }
    return [
      for (var i = 0; i < sessions.length; i++) ...[
        _SessionCard(
          session: sessions[i],
          // The server lists this device's session first.
          current: i == 0,
          onRemove: () => _remove(sessions[i]['session_id']?.toString() ?? ''),
        ),
        const SizedBox(height: 8),
      ],
    ];
  }
}

class _SignOutOthersCard extends StatelessWidget {
  const _SignOutOthersCard({required this.busy, required this.onPressed});
  final bool busy;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return DesignCard(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: DesignLook.danger.withValues(alpha: 0.12),
                ),
                child: const Icon(Icons.phonelink_erase_rounded, color: DesignLook.danger, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Sign out other devices', style: DesignType.elms(16, DesignInk.primary, FontWeight.w600)),
                    const SizedBox(height: 4),
                    Text(
                      'Lost a phone or used a shared computer? Log out everywhere except here.',
                      style: DesignType.elms(13, DesignInk.subtitle, FontWeight.w300),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          DesignButton(
            label: 'Sign out others',
            icon: Icons.logout_rounded,
            color: DesignLook.danger,
            height: 46,
            busy: busy,
            onPressed: onPressed,
          ),
        ],
      ),
    );
  }
}

class _SessionCard extends StatelessWidget {
  const _SessionCard({required this.session, required this.current, required this.onRemove});
  final Map<String, dynamic> session;
  final bool current;
  final VoidCallback onRemove;

  static final _fmt = DateFormat('d MMM yyyy, h:mm a');

  static String _when(Object? iso) {
    final t = DateTime.tryParse(iso?.toString() ?? '');
    return t == null ? 'Unknown' : _fmt.format(t.toLocal());
  }

  /// This device's kind; other sessions don't say what they run on.
  (String, IconData) _device(BuildContext context) {
    if (!current) return ('Signed-in session', Icons.devices_other_rounded);
    return switch (Theme.of(context).platform) {
      TargetPlatform.android => ('Android phone', Icons.phone_android_rounded),
      TargetPlatform.iOS => ('iPhone / iPad', Icons.phone_iphone_rounded),
      TargetPlatform.windows => ('Windows PC', Icons.desktop_windows_rounded),
      TargetPlatform.macOS => ('Mac', Icons.desktop_mac_rounded),
      TargetPlatform.linux => ('Linux PC', Icons.computer_rounded),
      _ => ('Web browser', Icons.language_rounded),
    };
  }

  @override
  Widget build(BuildContext context) {
    final (name, icon) = _device(context);
    final id = session['session_id']?.toString() ?? '';
    final ink = DesignInk.primary;
    return DesignCard(
      padding: const EdgeInsets.fromLTRB(12, 12, 6, 12),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: current ? DesignLook.gradient : null,
              color: current ? null : AppColors.surface0,
            ),
            child: Icon(icon, color: current ? Colors.white : DesignInk.subtitle, size: 24),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: DesignType.elms(15.5, ink, FontWeight.w600),
                      ),
                    ),
                    if (current) ...[
                      const SizedBox(width: 8),
                      DecoratedBox(
                        decoration: ShapeDecoration(
                          shape: const StadiumBorder(side: BorderSide(color: DesignLook.blueLine)),
                          color: DesignLook.blueLine.withValues(alpha: 0.12),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          child: Text('This device', style: DesignType.elms(11, ink, FontWeight.w500)),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Signed in ${_when(session['login_time'])}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DesignType.elms(12.5, DesignInk.subtitle, FontWeight.w300),
                ),
                Text(
                  'Last active ${_when(session['last_active'])}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DesignType.elms(12.5, DesignInk.subtitle, FontWeight.w300),
                ),
              ],
            ),
          ),
          if (!current && id.isNotEmpty)
            IconButton(
              tooltip: 'Sign out this device',
              onPressed: onRemove,
              icon: const Icon(Icons.logout_rounded, color: DesignLook.danger),
            )
          else
            const SizedBox(width: 8),
        ],
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => DesignCard(
        padding: const EdgeInsets.all(18),
        child: Column(
          children: [
            const Icon(Icons.wifi_off_rounded, size: 40, color: DesignInk.muted),
            const SizedBox(height: 10),
            Text(
              message,
              textAlign: TextAlign.center,
              style: DesignType.elms(14, DesignInk.subtitle, FontWeight.w300),
            ),
            const SizedBox(height: 14),
            DesignButton(label: 'Retry', icon: Icons.refresh_rounded, height: 44, onPressed: onRetry),
          ],
        ),
      );
}

class _SessionSkeleton extends StatelessWidget {
  const _SessionSkeleton();

  @override
  Widget build(BuildContext context) => Shimmer.fromColors(
        baseColor: DesignLook.fill,
        highlightColor: AppColors.surface0,
        child: Column(
          children: [
            for (var i = 0; i < 3; i++)
              Container(
                height: 72,
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(color: DesignLook.fill, borderRadius: BorderRadius.circular(12)),
              ),
          ],
        ),
      );
}
