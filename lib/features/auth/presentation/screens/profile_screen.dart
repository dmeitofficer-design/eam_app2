// lib/features/auth/presentation/screens/profile_screen.dart

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/shell/sub_page.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/design_type.dart';
import '../../../../core/utils/error_formatter.dart';
import '../../../../core/utils/feedback.dart';
import '../../../../shared/widgets/design_kit.dart';
import '../../../../shared/widgets/role_avatar.dart';
import '../../data/repositories/auth_repository.dart';
import '../bloc/auth_bloc.dart';
import '../confirm_logout.dart';

/// The signed-in user's own account. Users without a name are sent here
/// first: the name is shown as the author of every change they make.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _nameCtrl = TextEditingController();
  bool _saving = false;
  String? _nameError;

  @override
  void initState() {
    super.initState();
    final state = context.read<AuthBloc>().state;
    if (state is AuthAuthenticated) _nameCtrl.text = state.profile.fullName ?? '';
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveName() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      unawaited(HapticFeedback.mediumImpact());
      setState(() => _nameError = 'Please enter your name.');
      return;
    }
    setState(() {
      _saving = true;
      _nameError = null;
    });
    try {
      final profile = await context.read<AuthRepository>().updateFullName(name);
      if (!mounted) return;
      context.read<AuthBloc>().add(AuthProfileUpdated(profile));
      AppFeedback.success(context, 'Name saved.');
    } catch (e) {
      if (mounted) AppFeedback.error(context, ErrorFormatter.format(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = context.watch<AuthBloc>().state;
    if (authState is! AuthAuthenticated) return const SizedBox.shrink();
    final profile = authState.profile;
    final isDesktop = MediaQuery.of(context).size.width >= AppConstants.tabletBreakpoint;

    return Scaffold(
      backgroundColor: AppColors.surface0,
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: isDesktop ? 720 : double.infinity),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 24),
              children: [
                DesignHeader(
                  title: 'My Profile',
                  subtitle: 'Your name is shown next to everything you add or change',
                  // Without a name there is nowhere to go back to yet.
                  onBack: profile.hasName ? () => goBack(context) : null,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        RoleAvatar(role: profile.role, size: 58),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                profile.displayName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: DesignType.elms(17, DesignInk.primary, FontWeight.w600),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                profile.email ?? '—',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: DesignType.elms(13, DesignInk.subtitle, FontWeight.w300),
                              ),
                              const SizedBox(height: 6),
                              _RolePill(label: profile.role.label, color: RoleAvatar.ringColor(profile.role)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                if (!profile.hasName) ...[
                  const _Notice(
                    'Please add your name to continue. It is shown next to the data you add or change.',
                  ),
                  const SizedBox(height: 12),
                ],
                DesignCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('Name', style: DesignType.elms(14, DesignInk.subtitle, FontWeight.w500)),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _nameCtrl,
                        enabled: !_saving,
                        style: designFieldText,
                        textCapitalization: TextCapitalization.words,
                        textInputAction: TextInputAction.done,
                        onChanged: (_) {
                          if (_nameError != null) setState(() => _nameError = null);
                        },
                        onSubmitted: (_) => _saving ? null : _saveName(),
                        decoration: designInput('Full name', errorText: _nameError),
                      ),
                      const SizedBox(height: 14),
                      DesignButton(
                        label: 'Update name',
                        icon: Icons.check_rounded,
                        busy: _saving,
                        height: 48,
                        onPressed: _saveName,
                      ),
                    ],
                  ),
                ),
                if (profile.hasName) ...[
                  const SizedBox(height: 12),
                  DesignCard(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Column(
                      children: [
                        _LinkRow(
                          icon: Icons.lock_reset_rounded,
                          label: 'Change Password',
                          onTap: () => context.push('/change-password'),
                        ),
                        _LinkRow(
                          icon: Icons.gpp_good_rounded,
                          label: 'Device Security',
                          onTap: () => context.push('/device-management'),
                        ),
                        if (profile.isAdmin)
                          _LinkRow(
                            icon: Icons.manage_accounts_rounded,
                            label: 'Manage Users',
                            onTap: () => context.push('/users'),
                          ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                SizedBox(
                  height: 50,
                  child: OutlinedButton.icon(
                    onPressed: () => confirmLogout(context),
                    icon: const Icon(Icons.logout_rounded, size: 20),
                    label: Text('Log out', style: DesignType.elms(15, DesignLook.danger, FontWeight.w600)),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: DesignLook.danger,
                      shape: const StadiumBorder(),
                      side: BorderSide(color: DesignLook.danger.withValues(alpha: 0.6), width: 1.2),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RolePill extends StatelessWidget {
  const _RolePill({required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: ShapeDecoration(
          shape: StadiumBorder(side: BorderSide(color: color, width: 1.2)),
          color: color.withValues(alpha: 0.12),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
          child: Text(label, style: DesignType.elms(12, DesignInk.primary, FontWeight.w500)),
        ),
      );
}

class _Notice extends StatelessWidget {
  const _Notice(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.warning.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.warning.withValues(alpha: 0.5)),
        ),
        child: Row(
          children: [
            const Icon(Icons.badge_rounded, color: AppColors.warning),
            const SizedBox(width: 10),
            Expanded(child: Text(text, style: DesignType.elms(13.5, DesignInk.primary, FontWeight.w400))),
          ],
        ),
      );
}

class _LinkRow extends StatelessWidget {
  const _LinkRow({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
        onTap: onTap,
        dense: true,
        visualDensity: VisualDensity.compact,
        leading: Icon(icon, color: DesignLook.blueDeep),
        title: Text(label, style: DesignType.elms(15, DesignInk.primary, FontWeight.w400)),
        trailing: Icon(Icons.chevron_right_rounded, color: DesignInk.subtitle),
      );
}
