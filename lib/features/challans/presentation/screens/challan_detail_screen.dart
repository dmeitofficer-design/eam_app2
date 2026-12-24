// lib/features/challans/presentation/screens/challan_detail_screen.dart
//
// One challan: what will print, its approval / delete-request state, and
// the actions the signed-in portal role may take.

import '../../../../core/shell/shell_bar.dart';
import 'dart:async';

import 'package:printing/printing.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../../../core/widgets/a4_box.dart';
import '../../../../core/theme/design_type.dart';
import '../../../../shared/widgets/design_kit.dart';
import '../../../../shared/widgets/document_list.dart';
import '../../../purchases/presentation/widgets/purchase_widgets.dart' show formatBillDate;
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/error_formatter.dart';
import '../../../../core/utils/feedback.dart';
import '../../../approvals/presentation/approval_widgets.dart';
import '../../../approvals/presentation/delete_or_request.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../../../bills/data/repositories/bills_repository.dart';
import '../../../bills/presentation/screens/bill_form_page.dart';
import '../../data/models/delivery_challan.dart';
import '../../data/repositories/challans_repository.dart';
import '../widgets/challan_preview.dart';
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

  /// Billed quantity per line id, and the bill numbers.
  Map<String, Billed> _billed = const {};

  ChallansRepository get _repo => context.read<ChallansRepository>();

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final bills = context.read<BillsRepository>();
      final c = await _repo.getChallan(widget.challanId);
      final billed = await bills.billed([c.id!]);
      if (mounted) {
        setState(() {
          _c = c;
          _billed = billed;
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

  Future<void> _makeBill(DeliveryChallan c) async {
    final id = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => BillFormPage(fromChallan: c)),
    );
    if (id == null || !mounted) return;
    await context.push('/bills/$id');
    if (mounted) await _load();
  }

  Future<void> _print() async {
    setState(() => _busy = true);
    try {
      // Read again: someone may have edited it since this screen opened.
      final c = await _repo.getChallan(widget.challanId);
      if (!mounted) return;
      setState(() => _c = c);
      if (!c.canSavePdf) {
        AppFeedback.warning(context, '${c.challanNo} can be printed once it is approved.');
        return;
      }
      final bytes = await context.read<BillsRepository>().challanPdf(c);
      // The system print dialog; its printer list also offers saving as PDF.
      await Printing.layoutPdf(
        name: '${c.challanNo}_${c.clientName.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_')}',
        onLayout: (_) async => bytes,
      );
    } catch (e) {
      if (mounted) AppFeedback.error(context, 'Could not print: ${ErrorFormatter.format(e)}');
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
  Widget build(BuildContext context) => DesignFormTheme(child: Builder(builder: _page));

  Widget _page(BuildContext context) {
    final auth = context.watch<AuthBloc>().state;
    final me = auth is AuthAuthenticated ? auth.profile : null;
    final c = _c;
    final approver = me?.canApproveChallans ?? false;
    final billNos = {for (final b in _billed.values) ...b.billNos.split(', ')}.join(', ');
    final billed = billNos.isNotEmpty;
    final leftToBill = c != null && c.canSavePdf && !c.isVoid && c.items.any((i) => i.qty > (_billed[i.id]?.qty ?? 0));

    return Scaffold(
      backgroundColor: AppColors.surface0,
      appBar: ShellBar(title: Text(c?.challanNo ?? 'Challan')),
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
                          ...notes(c, approver, billed, billNos, leftToBill),
                          _Document(
                            challan: c,
                            actions: [
                              DocButton(
                                label: 'Print',
                                icon: Icons.print_rounded,
                                onPressed: _busy ? null : _print,
                              ),
                              if (leftToBill)
                                Padding(
                                  padding: const EdgeInsets.only(left: AppSpacing.sm),
                                  child: ElevatedButton(
                                    onPressed: _busy ? null : () => _makeBill(c),
                                    style: DesignLook.pill(DesignLook.action),
                                    child: const Text('Make bill'),
                                  ),
                                ),
                              if (!c.isVoid && !billed)
                                IconButton(
                                  tooltip: 'Edit',
                                  icon: const Icon(Icons.edit_rounded),
                                  onPressed: _busy ? null : () => _edit(c),
                                ),
                              // A billed challan can't be voided or deleted (the database refuses).
                              if (!billed)
                                PopupMenuButton<String>(
                                  enabled: !_busy,
                                  onSelected: (v) => switch (v) {
                                    'void' => _void(c),
                                    _ => _delete(c, direct: approver),
                                  },
                                  itemBuilder: (_) => [
                                    if (approver && !c.isVoid) const PopupMenuItem(value: 'void', child: Text('Void')),
                                    if (approver || !c.deleteRequested)
                                      PopupMenuItem(
                                        value: 'delete',
                                        child: Text(approver ? 'Delete' : 'Ask to delete'),
                                      ),
                                  ],
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  /// Void, billed, delete-request and approval notes above the document.
  List<Widget> notes(DeliveryChallan c, bool approver, bool billed, String billNos, bool leftToBill) => [
        if (c.isVoid) DocNote(status: 'Void', color: DesignInk.subtitle, text: c.voidReason ?? ''),
        if (billed)
          DocNote(
            status: leftToBill ? 'Partly billed' : 'Billed',
            color: leftToBill ? DesignLook.warnText : DesignLook.approveText,
            text: 'On $billNos. Void or delete the bill to edit this challan.',
          ),
        if (c.deleteRequested)
          DocNote(
            status: 'Delete requested',
            color: DesignLook.dangerText,
            text: 'By ${c.deleteRequestedByName}${c.deleteReason == null ? '' : ': ${c.deleteReason}'}',
            actions: approver
                ? [
                    OutlinedButton(
                      onPressed: _busy ? null : () => _reviewDelete(c, false),
                      style: DesignLook.outlinePill(DesignInk.primary),
                      child: const Text('Keep it'),
                    ),
                    ElevatedButton(
                      onPressed: _busy ? null : () => _reviewDelete(c, true),
                      style: DesignLook.pill(DesignLook.destroy),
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
      ];
}

/// Number, status and who did what around the real PDF.
class _Document extends StatelessWidget {
  const _Document({required this.challan, required this.actions});
  final DeliveryChallan challan;

  /// Print, Make bill, Edit, ⋮: beside the number.
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = challan;
    final muted = theme.textTheme.bodySmall;

    return DesignCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DocHeader(
            title: c.challanNo ?? '',
            subtitle: [c.clientName, formatBillDate(c.date), if (c.fileNo != null) 'File ${c.fileNo}'].join(' · '),
            actions: actions,
            status: DocStatus(challanStatuses(c, null).first),
          ),
          Divider(height: AppSpacing.lg, color: DesignLook.hairline),
          // The approver sees exactly what will print.
          A4Box(child: ChallanPreview(draft: () => c)),
          Divider(height: AppSpacing.lg, color: DesignLook.hairline),
          Text(
            [
              if (c.createdByName != null) 'Prepared by ${c.createdByName}',
              if (c.updatedByName != null && c.updatedAt != null)
                'last changed by ${c.updatedByName}, ${DateFormat('d MMM yyyy, h:mm a').format(c.updatedAt!.toLocal())}',
              if (c.reviewedByName != null && !c.isPending) 'reviewed by ${c.reviewedByName}',
            ].join(' · '),
            style: muted,
          ),
        ],
      ),
    );
  }
}
