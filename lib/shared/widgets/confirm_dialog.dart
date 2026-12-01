// lib/shared/widgets/confirm_dialog.dart

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/theme/design_type.dart';
import 'design_kit.dart';

/// Centered card over a blurred backdrop: icon, title, message, and
/// Cancel / confirm pills (red when [destructive]).
class ConfirmDialog extends StatelessWidget {
  const ConfirmDialog({
    super.key,
    required this.title,
    required this.message,
    this.confirmLabel = 'Confirm',
    this.cancelLabel  = 'Cancel',
    this.destructive  = false,
    this.icon,
  });

  final String title;
  final String message;
  final String confirmLabel;
  final String cancelLabel;
  final bool destructive;
  final IconData? icon;

  /// Shows the dialog and returns true if confirmed, false otherwise.
  static Future<bool> show(
    BuildContext context, {
    required String title,
    required String message,
    String confirmLabel = 'Confirm',
    String cancelLabel  = 'Cancel',
    bool destructive    = false,
    IconData? icon,
  }) async {
    unawaited(HapticFeedback.mediumImpact());
    final result = await showBlurModal<bool>(
      context,
      builder: (_) => ConfirmDialog(
        title: title,
        message: message,
        confirmLabel: confirmLabel,
        cancelLabel: cancelLabel,
        destructive: destructive,
        icon: icon,
      ),
    );
    return result ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final tint = destructive ? DesignLook.danger : DesignLook.blueDeep;
    return DesignModalCard(
      maxWidth: 380,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 26, 22, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(shape: BoxShape.circle, color: tint.withValues(alpha: 0.12)),
              child: Icon(
                icon ?? (destructive ? Icons.warning_amber_rounded : Icons.help_outline_rounded),
                color: tint,
                size: 28,
              ),
            ),
            const SizedBox(height: 14),
            Text(title, textAlign: TextAlign.center, style: DesignType.oddlini(20, DesignInk.primary)),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: DesignType.elms(14, DesignInk.subtitle, FontWeight.w300),
            ),
            const SizedBox(height: 22),
            Row(
              children: [
                Expanded(
                  child: DesignOutlineButton(
                    label: cancelLabel,
                    height: 48,
                    onPressed: () => Navigator.of(context).pop(false),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: DesignButton(
                    label: confirmLabel,
                    height: 48,
                    color: destructive ? DesignLook.danger : null,
                    onPressed: () => Navigator.of(context).pop(true),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
