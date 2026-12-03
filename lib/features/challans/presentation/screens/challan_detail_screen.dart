// lib/features/challans/presentation/screens/challan_detail_screen.dart
//
// One challan: what will print, its approval / delete-request state, and
// the actions the signed-in portal role may take.

import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/error_formatter.dart';
import '../../../../core/utils/feedback.dart';
import '../../../approvals/presentation/approval_widgets.dart';
import '../../../approvals/presentation/delete_or_request.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../../data/challan_pdf.dart';
import '../../data/models/delivery_challan.dart';
import '../../data/repositories/challans_repository.dart';
import 'challan_form_page.dart';
import 'challans_screen.dart';

class ChallanDetailScreen extends StatefulWidget {
  const ChallanDetailScreen({super.key, required this.challanId, this.initial});
  final String challanId;
  final DeliveryChallan? initial;

  @override
  State<ChallanDetailScreen> createState() => _ChallanDetailScreenState();
}

class _ChallanDetailScreenState extends State<ChallanDetailScreen> {
  late DeliveryChallan? _c = widget.initial;
  String? _error;
  bool _busy = false;

  ChallansRepository get _repo => context.read<ChallansRepository>();

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final c = await _repo.getChallan(widget.challanId);
      if (mounted) {
        setState(() {
          _c = c;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = ErrorFormatter.format(e));
    }
  }

  /// Runs [action], shows [done], reloads (or leaves when [leave]).
  Future<void> _run(Future<void> Function() action, String done, {bool leave = false}) async {
    setState(() => _busy = true);
    try {
      await action();
      if (!mounted) return;
      unawaited(HapticFeedback.lightImpact());
      AppFeedback.success(context, done);
      if (leave) {
        Navigator.of(context).pop();
        return;
      }
      await _load();
    } catch (e) {
      if (!mounted) return;
      unawaited(HapticFeedback.mediumImpact());
      AppFeedback.error(context, ErrorFormatter.format(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _edit(DeliveryChallan c) async {
    final id = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => ChallanFormPage(existing: c)),
    );
    if (id != null && mounted) await _load();
  }

  Future<void> _savePdf() async {
    setState(() => _busy = true);
    try {
      // Read again: someone may have edited it since this screen opened.
      final c = await _repo.getChallan(widget.challanId);
      if (!mounted) return;
      setState(() => _c = c);
      if (!c.canSavePdf) {
        AppFeedback.warning(context, 'The PDF can be saved once ${c.challanNo} is approved.');
        return;
      }
      final bytes = await buildChallanPdf(c);
      final path = await FilePicker.saveFile(
        dialogTitle: 'Save challan',
        fileName: '${c.challanNo}_${c.clientName.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_')}.pdf',
        type: FileType.custom,
        allowedExtensions: const ['pdf'],
        bytes: bytes,
      );
      if (path != null && mounted) AppFeedback.success(context, 'Saved ${c.challanNo}.pdf');
    } catch (e) {
      if (mounted) AppFeedback.error(context, 'Could not save the PDF: ${ErrorFormatter.format(e)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _void(DeliveryChallan c) async {
    final reason = await askForText(
      context,
      title: 'Void ${c.challanNo}?',
      message: 'The number stays used and the challan stays in the list, marked void.',
      hint: 'Reason (required)',
      confirmLabel: 'Void',
      destructive: true,
    );
    if (reason == null || !mounted) return;
    if (reason.trim().isEmpty) {
      AppFeedback.warning(context, 'Give a reason for voiding.');
      return;
    }
    await _run(() => _repo.voidChallan(c.id!, reason), '${c.challanNo} is void.');
  }

  Future<void> _delete(DeliveryChallan c, {required bool direct}) async {
    final reason = await askForText(
      context,
      title: direct ? 'Delete ${c.challanNo}?' : 'Ask to delete ${c.challanNo}?',
      message: direct
          ? 'It goes to the Trash, where a manager or admin can restore it.'
          : 'A manager or admin has to accept the request.',
      hint: 'Reason (optional)',
      confirmLabel: direct ? 'Delete' : 'Send request',
      destructive: true,
    );
    if (reason == null || !mounted) return;
    await _run(
      () => _repo.delete(c.id!, reason: reason),
      direct ? '${c.challanNo} moved to the Trash.' : 'Delete request sent.',
      leave: direct,
    );
  }

  Future<void> _reviewDelete(DeliveryChallan c, bool approve) async {
    String? note;
    if (!approve) {
      note = await askForText(
        context,
        title: 'Keep ${c.challanNo}?',
        message: 'The request is rejected and the challan stays.',
        hint: 'Note for ${c.deleteRequestedByName} (optional)',
        confirmLabel: 'Reject request',
      );
      if (note == null || !mounted) return;
    }
    await _run(
      () => _repo.reviewDelete(c.id!, approve: approve, note: note),
      approve ? '${c.challanNo} moved to the Trash.' : 'Request rejected.',
      leave: approve,
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthBloc>().state;
    final me = auth is AuthAuthenticated ? auth.profile : null;
    final c = _c;
    final approver = me?.canApproveChallans ?? false;

    return Scaffold(
      backgroundColor: AppColors.surface0,
      appBar: AppBar(
        title: Text(c?.challanNo ?? 'Challan'),
        actions: c == null
            ? null
            : [
                IconButton(
                  tooltip: 'Save as PDF',
                  icon: const Icon(Icons.picture_as_pdf_rounded),
                  onPressed: _busy ? null : _savePdf,
                ),
                if (!c.isVoid)
                  IconButton(
                    tooltip: 'Edit',
                    icon: const Icon(Icons.edit_rounded),
                    onPressed: _busy ? null : () => _edit(c),
                  ),
                PopupMenuButton<String>(
                  enabled: !_busy,
                  onSelected: (v) => switch (v) {
                    'void' => _void(c),
                    _ => _delete(c, direct: approver),
                  },
                  itemBuilder: (_) => [
                    if (approver && !c.isVoid) const PopupMenuItem(value: 'void', child: Text('Void')),
                    if (approver || !c.deleteRequested)
                      PopupMenuItem(value: 'delete', child: Text(approver ? 'Delete' : 'Ask to delete')),
                  ],
                ),
              ],
      ),
      body: c == null
          ? Center(child: _error == null ? const CircularProgressIndicator() : Text(_error!))
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.all(AppSpacing.md),
                children: [
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 860),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (c.isVoid)
                            _Note(color: AppColors.textTertiary, text: 'Void: ${c.voidReason ?? ''}'),
                          if (c.deleteRequested)
                            _Note(
                              color: AppColors.error,
                              text: '${c.deleteRequestedByName} asked to delete this'
                                  '${c.deleteReason == null ? '' : ': ${c.deleteReason}'}',
                              actions: approver
                                  ? [
                                      TextButton(
                                        onPressed: _busy ? null : () => _reviewDelete(c, false),
                                        child: const Text('Keep it'),
                                      ),
                                      ElevatedButton(
                                        onPressed: _busy ? null : () => _reviewDelete(c, true),
                                        child: const Text('Delete'),
                                      ),
                                    ]
                                  : const [],
                            ),
                          if (c.isPending || c.isRejected)
                            Padding(
                              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                              child: ApprovalBanner(
                                status: c.approvalStatus,
                                rejectionReason: c.rejectionReason,
                                submittedBy: c.updatedByName,
                                canReview: approver,
                                review: ({required bool approve, String? reason}) =>
                                    _repo.review(c.id!, approve: approve, reason: reason),
                                onReviewed: _load,
                                rejectMessage: c.editsApproved
                                    ? 'The approved version comes back and this edit is lost. '
                                        'The submitter will see your reason.'
                                    : 'The submitter will see your reason.',
                              ),
                            ),
                          _Document(challan: c),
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

class _Note extends StatelessWidget {
  const _Note({required this.color, required this.text, this.actions = const []});
  final Color color;
  final String text;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: AppSpacing.sm),
        padding: const EdgeInsets.all(AppSpacing.sm),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(AppRadius.sm),
          border: Border.all(color: color.withValues(alpha: 0.4)),
        ),
        child: Row(
          children: [
            Expanded(child: Text(text, style: Theme.of(context).textTheme.bodyMedium)),
            ...actions,
          ],
        ),
      );
}

/// The challan laid out like the print.
class _Document extends StatelessWidget {
  const _Document({required this.challan});
  final DeliveryChallan challan;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = challan;
    final muted = theme.textTheme.bodySmall?.copyWith(color: AppColors.textTertiary);
    const gap = SizedBox(height: AppSpacing.sm);

    Widget kv(String k, String? v) => v == null || v.trim().isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text.rich(TextSpan(children: [
              TextSpan(text: '$k: ', style: muted),
              TextSpan(text: v, style: theme.textTheme.bodyMedium),
            ],),),
          );

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.surface1,
        borderRadius: AppRadius.card,
        border: Border.all(color: AppColors.surface2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(c.challanNo ?? '', style: theme.textTheme.titleLarge)),
              ChallanStatusChip(challan: c),
            ],
          ),
          Text('${challanDate(c.date)}${c.fileNo == null ? '' : '  ·  File ${c.fileNo}'}', style: muted),
          const Divider(height: AppSpacing.lg),
          if (c.toDept != null) Text(c.toDept!, style: theme.textTheme.bodySmall),
          Text(c.clientName, style: theme.textTheme.titleMedium),
          Text(c.clientAddress, style: theme.textTheme.bodyMedium),
          gap,
          kv('Final destination', c.deliveryAddress),
          kv('Contact', [c.contactName, c.contactPhone].whereType<String>().join(', ')),
          kv('Subject', c.subject),
          for (final r in c.printedRefs) kv('Ref', r),
          const Divider(height: AppSpacing.lg),
          for (final (i, item) in c.items.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 28, child: Text((i + 1).toString().padLeft(2, '0'), style: muted)),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(item.printedLines.first, style: theme.textTheme.titleSmall),
                        for (final l in item.printedLines.skip(1)) Text(l, style: theme.textTheme.bodySmall),
                        if (item.warrantyMonths != null)
                          Text('Warranty ${warrantyText(item.warrantyMonths!)}', style: theme.textTheme.bodySmall),
                        if (item.remarks != null) Text(item.remarks!, style: muted),
                      ],
                    ),
                  ),
                  Text(item.printedQty, style: theme.textTheme.titleSmall),
                ],
              ),
            ),
          if (c.note != null) ...[const Divider(height: AppSpacing.lg), kv('Note', c.note)],
          const Divider(height: AppSpacing.lg),
          Text(
            [
              if (c.createdByName != null) 'Prepared by ${c.createdByName}',
              if (c.updatedByName != null && c.updatedAt != null)
                'last changed by ${c.updatedByName}, ${DateFormat('d MMM yyyy, h:mm a').format(c.updatedAt!.toLocal())}',
              if (c.reviewedByName != null && !c.isPending) 'reviewed by ${c.reviewedByName}',
            ].join('  ·  '),
            style: muted,
          ),
        ],
      ),
    );
  }
}
