// lib/features/auth/presentation/screens/change_password_page.dart

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/shell/sub_page.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/design_type.dart';
import '../../../../core/utils/error_formatter.dart';
import '../../../../core/utils/feedback.dart';
import '../../../../shared/widgets/design_kit.dart';
import '../../data/repositories/auth_repository.dart';
import '../bloc/change_password_bloc.dart';
import '../bloc/change_password_event.dart';
import '../bloc/change_password_state.dart';

class ChangePasswordPage extends StatelessWidget {
  const ChangePasswordPage({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => ChangePasswordBloc(
        authRepository: context.read<AuthRepository>(),
      ),
      child: const _ChangePasswordView(),
    );
  }
}

class _ChangePasswordView extends StatefulWidget {
  const _ChangePasswordView();

  @override
  State<_ChangePasswordView> createState() => _ChangePasswordViewState();
}

class _ChangePasswordViewState extends State<_ChangePasswordView> {
  final _formKey = GlobalKey<FormState>();
  
  final _currentPasswordCtrl = TextEditingController();
  final _newPasswordCtrl = TextEditingController();
  final _confirmPasswordCtrl = TextEditingController();

  bool _obscureCurrent = true;
  bool _obscureNew = true;
  bool _obscureConfirm = true;

  // 🌟 Dynamic Inline Auth Error State Tracking
  String? _currentPasswordError;
  String? _generalError;

  @override
  void dispose() {
    _currentPasswordCtrl.dispose();
    _newPasswordCtrl.dispose();
    _confirmPasswordCtrl.dispose();
    super.dispose();
  }

  void _clearInlineErrors() {
    if (_currentPasswordError != null || _generalError != null) {
      setState(() {
        _currentPasswordError = null;
        _generalError = null;
      });
    }
  }

  void _submitForm() {
    _clearInlineErrors();
    if (!_formKey.currentState!.validate()) return;

    context.read<ChangePasswordBloc>().add(
          ChangePasswordSubmitted(
            currentPassword: _currentPasswordCtrl.text.trim(),
            newPassword: _newPasswordCtrl.text.trim(),
          ),
        );
  }

  void _handleFailure(String rawError) {
    final formattedMessage = ErrorFormatter.format(rawError);
    final lowerError = rawError.toLowerCase();

    setState(() {
      // Direct inline feedback for incorrect current credentials
      if (lowerError.contains('incorrect') || 
          lowerError.contains('invalid login') || 
          lowerError.contains('wrong password')) {
        _currentPasswordError = 'Incorrect current password. Please check and try again.';
        _currentPasswordCtrl.clear(); // Reset sensitive invalid input
      } else {
        // Fallback banner for connection drops or generic auth failures
        _generalError = formattedMessage;
      }
    });
  }

  void _leave() => goBack(context);

  @override
  Widget build(BuildContext context) {
    final isDesktop = MediaQuery.of(context).size.width >= 900;

    return Scaffold(
      backgroundColor: AppColors.surface0,
      body: SafeArea(
        child: BlocListener<ChangePasswordBloc, ChangePasswordState>(
          listener: (context, state) {
            if (state is ChangePasswordSuccess) {
              HapticFeedback.lightImpact();
              AppFeedback.success(context, 'Password updated successfully.');
              _leave();
            } else if (state is ChangePasswordFailure) {
              HapticFeedback.mediumImpact();
              _handleFailure(state.error);
            }
          },
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: isDesktop ? 560 : double.infinity),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 24),
                children: [
                  DesignHeader(
                    title: 'Change Password',
                    subtitle: 'Confirm your current password, then choose a new one',
                    onBack: _leave,
                  ),
                  const SizedBox(height: 14),
                  if (_generalError != null) ...[
                    _ErrorBanner(
                      message: _generalError!,
                      onDismiss: () => setState(() => _generalError = null),
                    ),
                    const SizedBox(height: 12),
                  ],
                  DesignCard(
                    padding: const EdgeInsets.fromLTRB(14, 18, 14, 16),
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _PasswordField(
                            label: 'Current password',
                            controller: _currentPasswordCtrl,
                            obscureText: _obscureCurrent,
                            errorText: _currentPasswordError,
                            onChanged: (_) => _clearInlineErrors(),
                            onToggleVisibility: () => setState(() => _obscureCurrent = !_obscureCurrent),
                            validator: (v) => (v == null || v.isEmpty) ? 'Required field' : null,
                          ),
                          const SizedBox(height: 18),
                          _PasswordField(
                            label: 'New password',
                            hintText: 'At least 6 characters',
                            controller: _newPasswordCtrl,
                            obscureText: _obscureNew,
                            onChanged: (_) => _clearInlineErrors(),
                            onToggleVisibility: () => setState(() => _obscureNew = !_obscureNew),
                            validator: (v) {
                              if (v == null || v.isEmpty) return 'Required field';
                              if (v.length < 6) return 'Password must be at least 6 characters';
                              if (v == _currentPasswordCtrl.text) {
                                return 'New password must be different from current password';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 12),
                          _PasswordField(
                            label: 'Confirm new password',
                            controller: _confirmPasswordCtrl,
                            obscureText: _obscureConfirm,
                            onChanged: (_) => _clearInlineErrors(),
                            onToggleVisibility: () => setState(() => _obscureConfirm = !_obscureConfirm),
                            validator: (v) => v != _newPasswordCtrl.text ? 'Passwords do not match' : null,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  BlocBuilder<ChangePasswordBloc, ChangePasswordState>(
                    builder: (context, state) => DesignButton(
                      label: 'Update Password',
                      icon: Icons.lock_rounded,
                      busy: state is ChangePasswordLoading,
                      onPressed: _submitForm,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message, required this.onDismiss});

  final String message;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
      decoration: BoxDecoration(
        color: DesignLook.danger.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: DesignLook.danger.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline_rounded, color: DesignLook.danger, size: 20),
          const SizedBox(width: 10),
          Expanded(child: Text(message, style: DesignType.elms(13.5, DesignInk.primary, FontWeight.w400))),
          IconButton(
            tooltip: 'Dismiss',
            icon: const Icon(Icons.close_rounded, size: 18),
            color: DesignInk.subtitle,
            onPressed: onDismiss,
          ),
        ],
      ),
    );
  }
}

class _PasswordField extends StatelessWidget {
  const _PasswordField({
    required this.label,
    required this.controller,
    required this.obscureText,
    required this.onToggleVisibility,
    required this.validator,
    this.hintText,
    this.errorText,
    this.onChanged,
  });

  final String label;
  final String? hintText;
  final TextEditingController controller;
  final bool obscureText;
  final String? errorText;
  final ValueChanged<String>? onChanged;
  final VoidCallback onToggleVisibility;
  final String? Function(String?) validator;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      obscureText: obscureText,
      onChanged: onChanged,
      style: designFieldText,
      validator: validator,
      decoration: designInput(
        label,
        hint: hintText,
        errorText: errorText,
        prefix: const Icon(Icons.lock_outline_rounded, color: DesignInk.muted, size: 20),
        suffix: IconButton(
          tooltip: obscureText ? 'Show password' : 'Hide password',
          icon: Icon(obscureText ? Icons.visibility_off_rounded : Icons.visibility_rounded, size: 20),
          onPressed: onToggleVisibility,
          color: DesignInk.muted,
        ),
      ),
    );
  }
}
