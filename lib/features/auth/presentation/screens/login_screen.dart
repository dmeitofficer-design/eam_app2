// lib/features/auth/presentation/screens/login_screen.dart

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/design_type.dart';
import '../../../../core/utils/error_formatter.dart';
import '../../../../shared/widgets/design_kit.dart';
import '../../data/repositories/auth_repository.dart';
import '../bloc/auth_bloc.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

enum _LoginView { signIn, forgotPassword }

class _LoginScreenState extends State<LoginScreen> {
  _LoginView _view = _LoginView.signIn;

  // Sign In Controllers & Domain Selections
  final _emailCtrl = TextEditingController();
  final _passCtrl  = TextEditingController();
  bool _obscureSignIn = true;
  String _signInDomain = '@gmail.com'; // Default Domain Selector

  // Forgot Password Controllers
  final _resetEmailCtrl   = TextEditingController();
  final _resetCodeCtrl    = TextEditingController();
  final _resetPassCtrl    = TextEditingController();
  final _resetConfirmCtrl = TextEditingController();
  String _resetDomain = '@gmail.com';
  bool _resetCodeSent = false;
  bool _resetBusy = false;
  bool _obscureResetPass = true;

  // List of available domains
  final List<String> _domains = ['@gmail.com', '@dmebd.com', '@yahoo.com'];

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passCtrl.dispose();
    _resetEmailCtrl.dispose();
    _resetCodeCtrl.dispose();
    _resetPassCtrl.dispose();
    _resetConfirmCtrl.dispose();
    super.dispose();
  }

  /// A full address typed into the username field wins over the domain picker.
  String _composeEmail(String username, String domain) =>
      username.contains('@') ? username : '$username$domain';

  void _submitSignIn() {
    final username = _emailCtrl.text.trim();
    final pass  = _passCtrl.text;
    if (username.isEmpty || pass.isEmpty) return;

    final fullEmail = _composeEmail(username, _signInDomain);
    final currentPlatform = Theme.of(context).platform.toString();

    context.read<AuthBloc>().add(
      AuthLoginRequested(
        email: fullEmail, 
        password: pass,
        platform: currentPlatform,
      ),
    );
  }

  void _openForgotPassword() {
    setState(() {
      _view = _LoginView.forgotPassword;
      _resetCodeSent = false;
      _resetEmailCtrl.text = _emailCtrl.text.trim();
      _resetDomain = _signInDomain;
      _resetCodeCtrl.clear();
      _resetPassCtrl.clear();
      _resetConfirmCtrl.clear();
    });
  }

  String get _resetEmail =>
      _composeEmail(_resetEmailCtrl.text.trim(), _resetDomain);

  Future<void> _sendResetCode() async {
    if (_resetEmailCtrl.text.trim().isEmpty) {
      _showErrorSnackBar('Enter your username or email.');
      return;
    }
    setState(() => _resetBusy = true);
    try {
      await context.read<AuthRepository>().sendPasswordResetCode(_resetEmail);
      if (!mounted) return;
      setState(() => _resetCodeSent = true);
      _showSuccessSnackBar('A reset code was sent to $_resetEmail.');
    } catch (e) {
      if (mounted) _showErrorSnackBar(ErrorFormatter.format(e));
    } finally {
      if (mounted) setState(() => _resetBusy = false);
    }
  }

  Future<void> _submitNewPassword() async {
    final code = _resetCodeCtrl.text.trim();
    final pass = _resetPassCtrl.text;
    if (code.isEmpty) {
      _showErrorSnackBar('Enter the code from the email.');
      return;
    }
    if (pass.length < 8) {
      _showErrorSnackBar('Password must be at least 8 characters.');
      return;
    }
    if (pass != _resetConfirmCtrl.text) {
      _showErrorSnackBar('Passwords do not match. Please verify.');
      return;
    }
    setState(() => _resetBusy = true);
    try {
      await context.read<AuthRepository>().resetPasswordWithCode(
            email: _resetEmail,
            code: code,
            newPassword: pass,
          );
      if (!mounted) return;
      _showSuccessSnackBar('Password updated. Signing you in…');
      // The code signed the user in; load their profile and continue.
      context.read<AuthBloc>().add(AuthStarted());
    } catch (e) {
      if (mounted) _showErrorSnackBar(ErrorFormatter.format(e));
    } finally {
      if (mounted) setState(() => _resetBusy = false);
    }
  }

  void _showSuccessSnackBar(String message) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: AppColors.success,
        behavior: SnackBarBehavior.floating,
        content: Text(message),
      ),
    );
  }

  void _showErrorSnackBar(String message, {VoidCallback? onRetry}) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w500),
        ),
        backgroundColor: Colors.redAccent.shade700,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        action: onRetry != null
            ? SnackBarAction(
                label: 'RETRY',
                textColor: Colors.amberAccent,
                onPressed: onRetry,
              )
            : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.surface0,
      body: BlocConsumer<AuthBloc, AuthState>(
        listener: (context, state) {
          if (state is AuthError) {
            HapticFeedback.mediumImpact();
            _showErrorSnackBar(state.message, onRetry: _submitSignIn);
          }
        },
        builder: (context, state) {
          return SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: AppSpacing.lg),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 300),
                    switchInCurve: Curves.easeInOutCubic,
                    switchOutCurve: Curves.easeInOutCubic,
                    child: _view == _LoginView.forgotPassword
                        ? _buildForgotPasswordForm()
                        : _buildSignInForm(state),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  // ── Layout 1: Sign In View ──────────────────────────────────────────────
  Widget _buildSignInForm(AuthState state) {
    final isLoading = state is AuthLoading;

    return Column(
      key: const ValueKey('SignInForm'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), gradient: DesignLook.gradient),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 26, 20, 24),
            child: Row(
              children: [
                Container(
                  width: 62,
                  height: 62,
                  padding: const EdgeInsets.all(10),
                  decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                  child: SvgPicture.asset('assets/icons/dasgboard_logo.svg'),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Welcome back', style: DesignType.oddlini(25, Colors.white)),
                      const SizedBox(height: 4),
                      Text(
                        'DME Client Manager · sign in to continue',
                        style: DesignType.elms(13, Colors.white.withValues(alpha: 0.88), FontWeight.w300),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        DesignCard(
          padding: const EdgeInsets.fromLTRB(14, 20, 14, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _emailCtrl,
                enabled: !isLoading,
                keyboardType: TextInputType.text,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.username],
                style: designFieldText,
                decoration: designInput(
                  'Username',
                  hint: 'username',
                  prefix: const Icon(Icons.person_outline_rounded, color: DesignInk.muted, size: 20),
                  suffix: _buildDomainDropdown(_signInDomain, (newValue) {
                    if (newValue != null) setState(() => _signInDomain = newValue);
                  }),
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _passCtrl,
                enabled: !isLoading,
                obscureText: _obscureSignIn,
                textInputAction: TextInputAction.done,
                autofillHints: const [AutofillHints.password],
                onSubmitted: (_) => isLoading ? null : _submitSignIn(),
                style: designFieldText,
                decoration: designInput(
                  'Password',
                  prefix: const Icon(Icons.lock_outline_rounded, color: DesignInk.muted, size: 20),
                  suffix: IconButton(
                    tooltip: _obscureSignIn ? 'Show password' : 'Hide password',
                    onPressed: () => setState(() => _obscureSignIn = !_obscureSignIn),
                    icon: Icon(
                      _obscureSignIn ? Icons.visibility_off_rounded : Icons.visibility_rounded,
                      color: DesignInk.muted,
                      size: 20,
                    ),
                  ),
                ),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: isLoading ? null : _openForgotPassword,
                  child: Text(
                    'Forgot password?',
                    style: DesignType.elms(13.5, DesignLook.blueDeep, FontWeight.w600),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        DesignButton(
          label: 'Sign In',
          icon: Icons.login_rounded,
          busy: isLoading,
          onPressed: _submitSignIn,
        ),
        const SizedBox(height: 18),
        Text(
          'Need access? Ask your administrator to create an account.',
          textAlign: TextAlign.center,
          style: DesignType.elms(13, DesignInk.subtitle, FontWeight.w300),
        ),
      ],
    );
  }

  // ── Layout 2: Forgot Password (emailed code) ─────────────────────────────
  Widget _buildForgotPasswordForm() {
    final busy = _resetBusy;

    return Column(
      key: const ValueKey('ForgotPasswordForm'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DesignHeader(
          title: 'Reset Password',
          subtitle: _resetCodeSent
              ? 'Enter the code we emailed to $_resetEmail and choose a new password.'
              : 'We will email you a code to reset your password.',
          onBack: busy ? null : () => setState(() => _view = _LoginView.signIn),
        ),
        const SizedBox(height: 14),
        DesignCard(
          padding: const EdgeInsets.fromLTRB(14, 20, 14, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _resetEmailCtrl,
                enabled: !busy && !_resetCodeSent,
                keyboardType: TextInputType.text,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => busy || _resetCodeSent ? null : _sendResetCode(),
                style: designFieldText,
                decoration: designInput(
                  'Username',
                  hint: 'username',
                  prefix: const Icon(Icons.person_outline_rounded, color: DesignInk.muted, size: 20),
                  suffix: _buildDomainDropdown(_resetDomain, (newValue) {
                    if (newValue != null && !_resetCodeSent) setState(() => _resetDomain = newValue);
                  }),
                ),
              ),
              if (_resetCodeSent) ...[
                const SizedBox(height: 14),
                TextField(
                  controller: _resetCodeCtrl,
                  enabled: !busy,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.next,
                  style: designFieldText,
                  decoration: designInput(
                    'Code from email',
                    hint: '123456',
                    prefix: const Icon(Icons.pin_outlined, color: DesignInk.muted, size: 20),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _resetPassCtrl,
                  enabled: !busy,
                  obscureText: _obscureResetPass,
                  textInputAction: TextInputAction.next,
                  style: designFieldText,
                  decoration: designInput(
                    'New password',
                    hint: 'Minimum 8 characters',
                    prefix: const Icon(Icons.lock_outline_rounded, color: DesignInk.muted, size: 20),
                    suffix: IconButton(
                      tooltip: _obscureResetPass ? 'Show password' : 'Hide password',
                      onPressed: () => setState(() => _obscureResetPass = !_obscureResetPass),
                      icon: Icon(
                        _obscureResetPass ? Icons.visibility_off_rounded : Icons.visibility_rounded,
                        color: DesignInk.muted,
                        size: 20,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _resetConfirmCtrl,
                  enabled: !busy,
                  obscureText: _obscureResetPass,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => busy ? null : _submitNewPassword(),
                  style: designFieldText,
                  decoration: designInput(
                    'Confirm password',
                    hint: 'Re-enter new password',
                    prefix: const Icon(Icons.lock_outline_rounded, color: DesignInk.muted, size: 20),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        DesignButton(
          label: _resetCodeSent ? 'Set New Password' : 'Send Reset Code',
          icon: _resetCodeSent ? Icons.lock_reset_rounded : Icons.mail_outline_rounded,
          busy: busy,
          onPressed: _resetCodeSent ? _submitNewPassword : _sendResetCode,
        ),
        if (_resetCodeSent)
          Center(
            child: TextButton(
              onPressed: busy ? null : _sendResetCode,
              child: Text('Resend code', style: DesignType.elms(13.5, DesignInk.subtitle, FontWeight.w500)),
            ),
          ),
      ],
    );
  }

  // ── Embedded Domain Picker ───────────────────────────────────────────────
  Widget _buildDomainDropdown(String currentValue, ValueChanged<String?> onChanged) {
    return Padding(
      padding: const EdgeInsets.only(right: AppSpacing.sm),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: currentValue,
          onChanged: onChanged,
          icon: const Icon(Icons.arrow_drop_down, color: DesignInk.muted, size: 20),
          alignment: Alignment.centerRight,
          dropdownColor: DesignLook.surface,
          borderRadius: BorderRadius.circular(12),
          style: DesignType.elms(13.5, DesignInk.subtitle, FontWeight.w500),
          items: _domains
              .map((value) => DropdownMenuItem<String>(value: value, child: Text(value)))
              .toList(),
        ),
      ),
    );
  }
}
