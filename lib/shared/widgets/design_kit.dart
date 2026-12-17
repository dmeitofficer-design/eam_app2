// lib/shared/widgets/design_kit.dart
//
// Pieces of the Users / Engineers / Dashboard designs, shared by the account
// screens, the side menu and modals: the blue gradient header, pale cards,
// outlined fields, gradient pill buttons and the blurred centered modal.

import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/constants/app_constants.dart';
import '../../core/shell/shell_bar.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/design_type.dart';
import '../../core/theme/theme_controller.dart';

class DesignLook {
  DesignLook._();

  static bool get _dark => ThemeController.isDarkMode;

  /// #F1F1F2 cards and pills.
  static Color get fill => _dark ? AppColors.surface1 : const Color(0xFFF1F1F2);

  /// #EEEEEF field fill and #D1D3D4 its outline.
  static Color get field => _dark ? AppColors.surface2 : const Color(0xFFEEEEEF);
  static Color get fieldLine => _dark ? AppColors.surface4 : const Color(0xFFD1D3D4);

  /// Modal / sheet surface.
  static Color get surface => _dark ? AppColors.surface1 : Colors.white;

  static const blueDeep = Color(0xFF1C8FEA);
  static const blueLight = Color(0xFF2BC8FF);
  static const blueLine = Color(0xFF4CC3F2);
  static const gradient = LinearGradient(colors: [blueDeep, blueLight]);
  static const danger = DesignInk.delete;
}

/// Outlined field of the Users form.
InputDecoration designInput(String label, {String? hint, Widget? suffix, Widget? prefix, String? errorText}) {
  OutlineInputBorder line(Color color, [double width = 1]) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(9),
        borderSide: BorderSide(color: color, width: width),
      );
  return InputDecoration(
    labelText: label,
    hintText: hint,
    errorText: errorText,
    errorMaxLines: 2,
    labelStyle: DesignType.elms(14, DesignInk.muted, FontWeight.w300),
    floatingLabelStyle: DesignType.elms(13, DesignInk.primary, FontWeight.w400),
    hintStyle: DesignType.elms(14, DesignInk.muted, FontWeight.w300),
    filled: true,
    fillColor: DesignLook.field,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
    border: line(DesignLook.fieldLine),
    enabledBorder: line(DesignLook.fieldLine),
    disabledBorder: line(DesignLook.fieldLine),
    focusedBorder: line(DesignLook.blueLine, 1.4),
    errorBorder: line(DesignLook.danger),
    focusedErrorBorder: line(DesignLook.danger, 1.4),
    errorStyle: DesignType.elms(11.5, DesignLook.danger, FontWeight.w400),
    prefixIcon: prefix,
    suffixIcon: suffix,
  );
}

/// Text style for what is typed into a [designInput] field.
TextStyle get designFieldText => DesignType.elms(15, DesignInk.primary, FontWeight.w400);

/// Title on the blue gradient, as on Manage Users. [child] sits on a light
/// panel at the bottom of the band (a legend, a profile row…).
class DesignHeader extends StatelessWidget {
  const DesignHeader({super.key, required this.title, this.subtitle, this.onBack, this.trailing, this.child});

  final String title;
  final String? subtitle;
  final VoidCallback? onBack;
  final Widget? trailing;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    // In the shell: title, back and [trailing] go to the one top bar.
    if (ShellScope.inShell(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ShellHeaderSlot(
            title: Text(title),
            leading: onBack == null
                ? const SizedBox.shrink()
                : IconButton(tooltip: 'Back', onPressed: onBack, icon: const Icon(Icons.arrow_back_rounded)),
            actions: [
              if (trailing != null) IconTheme.merge(data: IconThemeData(color: DesignInk.primary), child: trailing!)
            ],
          ),
          if (subtitle != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
              child: Text(subtitle!, style: DesignType.elms(13, DesignInk.subtitle, FontWeight.w300)),
            ),
          if (child != null) DesignCard(padding: EdgeInsets.zero, child: child!),
        ],
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), gradient: DesignLook.gradient),
      child: Padding(
        padding: EdgeInsets.fromLTRB(5, 0, 5, child == null ? 0 : 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(onBack == null ? 10 : 0, 14, 6, 14),
              child: Row(
                children: [
                  if (onBack != null)
                    IconButton(
                      tooltip: 'Back',
                      onPressed: onBack,
                      icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                    ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: DesignType.oddlini(19, Colors.white),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (subtitle != null) ...[
                          const SizedBox(height: 3),
                          Text(
                            subtitle!,
                            style: DesignType.elms(12.5, Colors.white.withValues(alpha: 0.85), FontWeight.w300),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (trailing != null) trailing!,
                ],
              ),
            ),
            if (child != null)
              DecoratedBox(
                decoration: BoxDecoration(color: AppColors.surface0, borderRadius: BorderRadius.circular(6)),
                child: child,
              ),
          ],
        ),
      ),
    );
  }
}

/// Pale rounded card.
class DesignCard extends StatelessWidget {
  const DesignCard({super.key, required this.child, this.padding = const EdgeInsets.all(14)});
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Material(
        // A Material, not a DecoratedBox, so list rows inside still ripple.
        color: DesignLook.fill,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: Padding(padding: padding, child: child),
      );
}

/// "Client ─────" section title with a hairline, as on the dashboard.
class DesignSectionTitle extends StatelessWidget {
  const DesignSectionTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Text(text, style: DesignType.elms(19, DesignInk.primary, FontWeight.w300)),
          const SizedBox(width: 12),
          Expanded(child: Container(height: 0.6, margin: const EdgeInsets.only(top: 6), color: DesignInk.subtitle)),
          if (trailing != null) ...[const SizedBox(width: 10), trailing!],
        ],
      );
}

/// Full-width gradient pill; presses in, shows a spinner while [busy].
class DesignButton extends StatefulWidget {
  const DesignButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.busy = false,
    this.color,
    this.height = 52,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool busy;

  /// A solid color instead of the blue gradient (red for destructive).
  final Color? color;
  final double height;

  @override
  State<DesignButton> createState() => _DesignButtonState();
}

class _DesignButtonState extends State<DesignButton> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null && !widget.busy;
    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.label,
      child: GestureDetector(
        onTapDown: enabled ? (_) => _set(true) : null,
        onTapUp: enabled ? (_) => _set(false) : null,
        onTapCancel: () => _set(false),
        onTap: enabled
            ? () {
                HapticFeedback.lightImpact();
                widget.onPressed!();
              }
            : null,
        child: AnimatedScale(
          scale: _down ? 0.96 : 1,
          duration: Duration(milliseconds: _down ? 90 : 380),
          curve: _down ? Curves.easeOut : Curves.elasticOut,
          child: AnimatedOpacity(
            opacity: widget.onPressed == null ? 0.45 : 1,
            duration: const Duration(milliseconds: 200),
            child: Container(
              height: widget.height,
              decoration: ShapeDecoration(
                shape: const StadiumBorder(),
                color: widget.color,
                gradient: widget.color == null ? DesignLook.gradient : null,
              ),
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                child: widget.busy
                    ? const SizedBox.square(
                        key: ValueKey('busy'),
                        dimension: 22,
                        child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white),
                      )
                    : Row(
                        key: const ValueKey('label'),
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (widget.icon != null) ...[
                            Icon(widget.icon, color: Colors.white, size: 22),
                            const SizedBox(width: 10),
                          ],
                          Flexible(
                            child: Text(
                              widget.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: DesignType.elms(16, Colors.white, FontWeight.w600),
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Outlined pill for the secondary choice (Cancel).
class DesignOutlineButton extends StatelessWidget {
  const DesignOutlineButton({super.key, required this.label, required this.onPressed, this.height = 52});
  final String label;
  final VoidCallback? onPressed;
  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: height,
        child: OutlinedButton(
          onPressed: onPressed == null
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  onPressed!();
                },
          style: OutlinedButton.styleFrom(
            shape: const StadiumBorder(),
            side: BorderSide(color: DesignLook.fieldLine, width: 1.2),
            backgroundColor: DesignLook.fill,
            foregroundColor: DesignInk.primary,
          ),
          child: Text(label, style: DesignType.elms(15, DesignInk.primary, FontWeight.w500)),
        ),
      );
}

/// Centered card over a blurred, dimmed backdrop; fades and scales in.
Future<T?> showBlurModal<T>(BuildContext context, {required WidgetBuilder builder, bool dismissible = true}) {
  return showGeneralDialog<T>(
    context: context,
    useRootNavigator: true,
    barrierDismissible: dismissible,
    barrierLabel: 'Close',
    barrierColor: Colors.black.withValues(alpha: 0.25),
    transitionDuration: const Duration(milliseconds: 260),
    pageBuilder: (ctx, __, ___) => builder(ctx),
    transitionBuilder: (_, anim, __, child) {
      final t = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
      return BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 10 * t.value, sigmaY: 10 * t.value),
        child: FadeTransition(
          opacity: t,
          child: ScaleTransition(scale: Tween(begin: 0.94, end: 1.0).animate(t), child: child),
        ),
      );
    },
  );
}

/// The card [showBlurModal] content sits in.
class DesignModalCard extends StatelessWidget {
  const DesignModalCard({super.key, required this.child, this.maxWidth = 420});
  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxWidth),
              child: Material(
                color: DesignLook.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(28),
                  side: BorderSide(color: DesignInk.primary.withValues(alpha: 0.25), width: 0.5),
                ),
                clipBehavior: Clip.antiAlias,
                child: child,
              ),
            ),
          ),
        ),
      );
}

/// A document's main action (Print, Make bill): a labelled button on
/// desktop, an icon with a tooltip on phones.
class DocButton extends StatelessWidget {
  const DocButton({super.key, required this.icon, required this.label, this.onPressed});
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.sizeOf(context).width < AppConstants.tabletBreakpoint) {
      return IconButton(tooltip: label, icon: Icon(icon), onPressed: onPressed);
    }
    return Padding(
      padding: const EdgeInsets.only(left: AppSpacing.sm),
      child: OutlinedButton.icon(
        onPressed: onPressed,
        icon: Icon(icon, size: 22),
        label: Text(label),
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 46),
          padding: const EdgeInsets.symmetric(horizontal: 18),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}

/// A document card's top: [title] and [subtitle], its [actions] and its
/// [status]. On phones the actions get a row of their own.
class DocHeader extends StatelessWidget {
  const DocHeader(
      {super.key, required this.title, required this.subtitle, required this.actions, required this.status});
  final String title;
  final String subtitle;
  final List<Widget> actions;
  final Widget status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final phone = MediaQuery.sizeOf(context).width < AppConstants.tabletBreakpoint;
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: theme.textTheme.titleLarge),
        Text(subtitle, style: theme.textTheme.bodySmall?.copyWith(color: AppColors.textTertiary)),
      ],
    );
    if (phone) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: text), status]),
          if (actions.isNotEmpty) Row(mainAxisAlignment: MainAxisAlignment.end, children: actions),
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [Expanded(child: text), ...actions, const SizedBox(width: AppSpacing.sm), status],
    );
  }
}
