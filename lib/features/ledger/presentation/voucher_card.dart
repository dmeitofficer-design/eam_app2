// lib/features/ledger/presentation/voucher_card.dart
//
// A transaction waiting for its second person: everything that was recorded,
// with Approve / Reject for whoever may review it and Withdraw for whoever
// recorded it. WaitingScreen lists every client's.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../core/shell/shell_bar.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/design_type.dart';
import '../../../core/utils/error_formatter.dart';
import '../../../core/utils/feedback.dart';
import '../../../shared/widgets/design_kit.dart';
import '../../approvals/presentation/delete_or_request.dart';
import '../../auth/data/models/user_profile.dart';
import '../../auth/presentation/bloc/auth_bloc.dart';
import '../../bills/data/models/bill.dart';
import '../data/client_ledger.dart';
import '../data/ledger_repository.dart';
import '../data/ledger_voucher.dart';

UserProfile? _me(BuildContext context) {
  final auth = context.watch<AuthBloc>().state;
  return auth is AuthAuthenticated ? auth.profile : null;
}

/// Asks why, then sends the reversal of an entry or a bill payment for
/// approval. True when it went through.
Future<bool> askToReverse(BuildContext context, String what, {String? entryId, String? paymentId}) async {
  final reason = await askForText(
    context,
    title: 'Reverse this entry?',
    message: '$what\n\nThe entry stays in the ledger with its reversal below it. A second person must approve.',
    hint: 'Reason (required)',
    confirmLabel: 'Request reversal',
    destructive: true,
  );
  if (reason == null || !context.mounted) return false;
  if (reason.trim().isEmpty) {
    AppFeedback.warning(context, 'Give a reason for the reversal.');
    return false;
  }
  try {
    await context.read<LedgerRepository>().reverse(entryId: entryId, paymentId: paymentId, reason: reason);
    if (context.mounted) AppFeedback.success(context, 'Reversal sent for approval.');
    return true;
  } catch (e) {
    if (context.mounted) AppFeedback.error(context, ErrorFormatter.format(e));
    return false;
  }
}

class VoucherCard extends StatefulWidget {
  const VoucherCard({super.key, required this.voucher, required this.onChanged, this.showClient = false});
  final LedgerVoucher voucher;

  /// After it was approved, rejected or withdrawn.
  final VoidCallback onChanged;
  final bool showClient;

  @override
  State<VoucherCard> createState() => _VoucherCardState();
}

class _VoucherCardState extends State<VoucherCard> {
  bool _busy = false;

  Future<void> _run(Future<void> Function(LedgerRepository) action, String done) async {
    setState(() => _busy = true);
    try {
      await action(context.read<LedgerRepository>());
      if (!mounted) return;
      unawaited(HapticFeedback.lightImpact());
      AppFeedback.success(context, done);
      widget.onChanged();
    } catch (e) {
      if (!mounted) return;
      unawaited(HapticFeedback.mediumImpact());
      AppFeedback.error(context, ErrorFormatter.format(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reject() async {
    final reason = await askForText(
      context,
      title: 'Reject ${widget.voucher.title.toLowerCase()}?',
      message: '${widget.voucher.createdByName ?? 'The recorder'} sees your reason and can record it again.',
      hint: 'Reason (required)',
      confirmLabel: 'Reject',
      destructive: true,
    );
    if (reason == null || !mounted) return;
    if (reason.trim().isEmpty) {
      AppFeedback.warning(context, 'Give a reason for rejecting.');
      return;
    }
    await _run((r) => r.review(widget.voucher.id, approve: false, reason: reason), 'Rejected.');
  }

  /// (label, value) of everything the reviewer must check.
  List<(String, String)> _details(LedgerVoucher v) {
    if (v.kind == VoucherKind.reversal) {
      final e = v.originalEntry;
      final p = v.originalPayment;
      return [
        (
          'Reverses',
          e != null
              ? '${ClientLedger.linesOf(e).first.$2.title}, ${billDate(e.date)}'
              : [p!.receiptNo ?? p.method, billDate(p.paidOn)].join(', ')
        ),
        ('Reason', v.payload['reason'] as String? ?? ''),
      ];
    }
    final e = v.entry;
    return [
      (v.kind == VoucherKind.openingDue ? 'Contract date' : 'Date', billDate(v.date)),
      if (e.contractValue != null) ...[
        ('Contract value', 'Tk ${taka(e.contractValue!)}'),
        for (final p in e.priorPayments)
          ('Already paid', [
              'Tk ${taka(p.amount)}',
              billDate(p.date),
              p.method,
              if (p.bankAccount != null) p.bankAccount!.label,
              if (p.reference != null) p.reference!,
            ].join(', ')),
      ],
      if (v.payload['source_no'] != null) ('From advance', v.payload['source_no'] as String),
      if (e.linkText != null) ('Against', e.linkText!),
      if (e.itemsText != null) ('Products', e.itemsText!),
      if (e.method != null) ('Paid by', e.method!),
      if (e.bankAccount != null) ('Our account', '${e.bankAccount!.accountName}, ${e.bankAccount!.label}'),
      if (e.reference != null) (v.kind == VoucherKind.openingDue ? 'Contract no.' : 'Reference', e.reference!),
      if (e.note != null) ('Note', e.note!),
    ];
  }

  @override
  Widget build(BuildContext context) => DesignFormTheme(child: Builder(builder: _card));

  Widget _card(BuildContext context) {
    final v = widget.voucher;
    final me = _me(context);
    final text = Theme.of(context).textTheme;
    final canReview = me != null && v.canReview(me);
    final mine = me != null && v.createdBy == me.id;
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: DesignLook.surface,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: DesignLook.warnText.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(v.title, style: text.titleSmall),
                    if (widget.showClient) Text(v.clientName, style: text.bodyMedium),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('Tk ${taka(v.amount)}', style: text.titleMedium),
                  if (v.kind == VoucherKind.openingDue) Text('left to pay', style: text.bodySmall),
                ],
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          for (final (label, value) in _details(v))
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 116, child: Text(label, style: text.bodySmall)),
                  Expanded(child: Text(value, style: text.bodyMedium)),
                ],
              ),
            ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Recorded by ${v.createdByName ?? 'someone'}, ${billDate(v.createdAt.toLocal())}. '
            '${canReview ? 'Check it against the papers, then approve.' : 'Waits for ${v.waitsFor}.'}',
            style: text.bodySmall?.copyWith(color: DesignLook.warnText),
          ),
          if (canReview || mine) ...[
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              children: [
                if (canReview) ...[
                  ElevatedButton.icon(
                    style: DesignLook.pill(DesignLook.approve),
                    onPressed: _busy
                        ? null
                        : () => _run((r) => r.review(v.id, approve: true), 'Approved. It is in the ledger now.'),
                    icon: const Icon(Icons.check_rounded, size: 18),
                    label: const Text('Approve'),
                  ),
                  OutlinedButton(
                    style: DesignLook.outlinePill(DesignLook.dangerText),
                    onPressed: _busy ? null : _reject,
                    child: const Text('Reject'),
                  ),
                ] else
                  OutlinedButton(
                    style: DesignLook.outlinePill(DesignInk.primary),
                    onPressed: _busy ? null : () => _run((r) => r.withdraw(v.id), 'Withdrawn.'),
                    child: const Text('Withdraw'),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Every client's waiting transactions: those the signed-in user can approve
/// first.
class WaitingScreen extends StatefulWidget {
  const WaitingScreen({super.key});

  @override
  State<WaitingScreen> createState() => _WaitingScreenState();
}

class _WaitingScreenState extends State<WaitingScreen> {
  List<LedgerVoucher>? _all;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final all = await context.read<LedgerRepository>().waiting();
      if (mounted) {
        setState(() {
          _all = all;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = ErrorFormatter.format(e));
    }
  }

  @override
  Widget build(BuildContext context) => DesignFormTheme(child: Builder(builder: _page));

  Widget _page(BuildContext context) {
    final me = _me(context);
    final text = Theme.of(context).textTheme;
    final all = _all;
    final forMe = [for (final v in all ?? const <LedgerVoucher>[]) if (me != null && v.canReview(me)) v];
    final others = [for (final v in all ?? const <LedgerVoucher>[]) if (!forMe.contains(v)) v];
    List<Widget> group(String title, List<LedgerVoucher> list) => [
          if (list.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: Text('$title (${list.length})', style: text.titleMedium),
            ),
            for (final v in list) VoucherCard(key: ValueKey(v.id), voucher: v, showClient: true, onChanged: _load),
            const SizedBox(height: AppSpacing.md),
          ],
        ];
    return Scaffold(
      backgroundColor: AppColors.surface0,
      appBar: const ShellBar(title: Text('Waiting for approval')),
      body: all == null
          ? Center(
              child: _error == null
                  ? const CircularProgressIndicator()
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!, textAlign: TextAlign.center),
                        TextButton(onPressed: _load, child: const Text('Try again')),
                      ],
                    ),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(AppSpacing.md),
                children: [
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 760),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (all.isEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 80),
                              child: Text('Nothing is waiting.', textAlign: TextAlign.center, style: text.bodyLarge),
                            ),
                          ...group('For you to approve', forMe),
                          ...group('Waiting for someone else', others),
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
