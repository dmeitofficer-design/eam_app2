// lib/features/approvals/presentation/delete_or_request.dart

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/design_type.dart';
import '../../../core/utils/error_formatter.dart';
import '../../../core/utils/feedback.dart';
import '../../../shared/widgets/confirm_dialog.dart';
import '../../auth/presentation/bloc/auth_bloc.dart';
import '../data/repositories/approvals_repository.dart';
import '../../../shared/widgets/design_kit.dart';

/// Delete flow shared by every screen:
/// - super admin: confirm, then [deleteNow]
/// - submitter withdrawing their own unapproved item ([ownSubmission]):
///   confirm, then [deleteNow]
/// - admin: ask for an optional reason and send a deletion request
///
/// Returns true only when the record was actually deleted.
Future<bool> deleteOrRequest(
  BuildContext context, {
  required DeletionTarget target,
  required String id,
  required String label,
  String? link,
  bool ownSubmission = false,
  String? consequence,
  required Future<void> Function() deleteNow,
}) async {
  final auth = context.read<AuthBloc>().state;
  if (auth is! AuthAuthenticated) return false;
  final profile = auth.profile;

  if (profile.canDelete || ownSubmission) {
    final ok = await ConfirmDialog.show(
      context,
      title: ownSubmission && !profile.canDelete ? 'Withdraw submission?' : 'Delete $label?',
      message: '${consequence ?? 'It is removed for everyone.'}\n\n'
          'It goes to the Trash, where a super admin can restore it until it is deleted for good.',
      confirmLabel: ownSubmission && !profile.canDelete ? 'Withdraw' : 'Delete',
      destructive: true,
    );
    if (!ok || !context.mounted) return false;
    try {
      await deleteNow();
      return true;
    } catch (e) {
      if (context.mounted) AppFeedback.error(context, ErrorFormatter.format(e));
      return false;
    }
  }

  if (!profile.isAdmin) return false;

  final reason = await askForText(
    context,
    title: 'Request deletion',
    message: 'A super admin must approve deleting "$label".',
    hint: 'Reason (optional)',
    confirmLabel: 'Send Request',
  );
  if (reason == null || !context.mounted) return false;
  try {
    await context.read<ApprovalsRepository>().requestDeletion(
          target: target,
          id: id,
          label: label,
          link: link,
          reason: reason,
        );
    if (context.mounted) {
      AppFeedback.success(context, 'Sent to a super admin for approval.');
    }
  } catch (e) {
    if (context.mounted) AppFeedback.error(context, ErrorFormatter.format(e));
  }
  return false;
}

/// Dialog with one optional text field. Returns null when cancelled,
/// otherwise the (possibly empty) text.
Future<String?> askForText(
  BuildContext context, {
  required String title,
  required String message,
  required String hint,
  required String confirmLabel,
  bool destructive = false,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _TextPromptDialog(
      title: title,
      message: message,
      hint: hint,
      confirmLabel: confirmLabel,
      destructive: destructive,
    ),
  );
}

class _TextPromptDialog extends StatefulWidget {
  const _TextPromptDialog({
    required this.title,
    required this.message,
    required this.hint,
    required this.confirmLabel,
    required this.destructive,
  });

  final String title;
  final String message;
  final String hint;
  final String confirmLabel;
  final bool destructive;

  @override
  State<_TextPromptDialog> createState() => _TextPromptDialogState();
}

class _TextPromptDialogState extends State<_TextPromptDialog> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = DesignType.elms(15, DesignInk.primary, FontWeight.w400);
    return AlertDialog(
      backgroundColor: DesignLook.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
      contentPadding: const EdgeInsets.symmetric(horizontal: 24),
      actionsPadding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
      title: Text(widget.title, style: DesignType.oddlini(20, DesignInk.primary)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.message, style: text.copyWith(color: DesignInk.subtitle, height: 1.4)),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _ctrl,
            autofocus: true,
            maxLines: 3,
            minLines: 1,
            style: text,
            decoration: InputDecoration(
              hintText: widget.hint,
              hintStyle: text.copyWith(color: DesignInk.subtitle),
              focusedBorder: OutlineInputBorder(
                borderRadius: AppRadius.inputField,
                borderSide: BorderSide(color: DesignLook.link, width: 1.5),
              ),
            ),
          ),
        ],
      ),
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.of(context).pop(),
          style: DesignLook.outlinePill(DesignInk.primary),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: () => Navigator.of(context).pop(_ctrl.text),
          style: DesignLook.pill(widget.destructive ? DesignLook.destroy : DesignLook.action),
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}
