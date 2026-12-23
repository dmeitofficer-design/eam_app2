// lib/features/bills/presentation/screens/bill_detail_screen.dart
//
// One bill: the real PDF, its approval state, and the actions the
// signed-in portal role may take.

import '../../../../core/shell/shell_bar.dart';
import 'dart:async';

import 'package:printing/printing.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:syncfusion_flutter_pdfviewer/pdfviewer.dart';
import '../../../../core/widgets/a4_box.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/error_formatter.dart';
import '../../../../core/utils/feedback.dart';
import '../../../approvals/presentation/approval_widgets.dart';
import '../../../approvals/presentation/delete_or_request.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../../../auth/data/models/user_profile.dart';
import '../../../../shared/widgets/date_field.dart';
import '../../../../shared/widgets/design_kit.dart';
import '../../../ledger/data/client_ledger.dart';
import '../../../ledger/data/ledger_repository.dart';
import '../../../ledger/presentation/ledger_sheets.dart';
import '../../data/models/bill.dart';
import '../../data/models/company_settings.dart';
import '../../data/receipt_pdf.dart';
import '../../data/repositories/bills_repository.dart';
import 'bill_form_page.dart';
import 'bills_screen.dart';

class BillDetailScreen extends StatefulWidget {
  const BillDetailScreen({super.key, required this.billId, this.initial});
  final String billId;
  final Bill? initial;

  @override
  State<BillDetailScreen> createState() => _BillDetailScreenState();
}

class _BillDetailScreenState extends State<BillDetailScreen> {
  late Bill? _b = widget.initial;
  String? _error;
  bool _busy = false;

  /// The client's ledger, for advances to use on this bill.
  ClientLedger? _ledger;

  BillsRepository get _repo => context.read<BillsRepository>();

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final b = await _repo.getBill(widget.billId);
      if (mounted) {
        setState(() {
          _b = b;
          _error = null;
        });
        unawaited(_loadLedger(b));
      }
    } catch (e) {
      if (mounted) setState(() => _error = ErrorFormatter.format(e));
    }
  }

  /// Only while the bill is owed; without it the bill just offers no advance.
  Future<void> _loadLedger(Bill b) async {
    final auth = context.read<AuthBloc>().state;
    final canUse = auth is AuthAuthenticated && auth.profile.canRecordPayments;
    final ledger = canUse && b.isOwed && b.clientId != null
        ? await context.read<LedgerRepository>().forClient(b.clientId!).then<ClientLedger?>((l) => l, onError: (_) => null)
        : null;
    if (mounted) setState(() => _ledger = ledger);
  }

  Future<void> _useAdvance(Bill b, ClientLedger ledger) async {
    final use = await showUseAdvanceSheet(
      context,
      ledger: ledger,
      advances: ledger.usableAdvances(b),
      on: b.billNo!,
      owed: b.outstanding,
    );
    if (use == null || !mounted) return;
    await _run(
      () => context.read<LedgerRepository>().useAdvance(use.id, billId: b.id, amount: use.amount),
      use.amount == b.outstanding
          ? '${b.billNo} is paid in full.'
          : 'Tk ${taka(use.amount)} of the advance used on ${b.billNo}.',
    );
  }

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

  Future<void> _edit(Bill b) async {
    final id = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => BillFormPage(existing: b)),
    );
    if (id != null && mounted) await _load();
  }

  Future<void> _print() async {
    setState(() => _busy = true);
    try {
      final b = await _repo.getBill(widget.billId);
      if (!mounted) return;
      setState(() => _b = b);
      if (!b.canSavePdf) {
        AppFeedback.warning(context, '${b.billNo} can be printed once it is approved.');
        return;
      }
      final bytes = await _repo.billPdf(b);
      // The system print dialog; its printer list also offers saving as PDF.
      await Printing.layoutPdf(
        name: '${b.billNo}_${b.clientName.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_')}',
        onLayout: (_) async => bytes,
      );
    } catch (e) {
      if (mounted) AppFeedback.error(context, 'Could not print: ${ErrorFormatter.format(e)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _printReceipt(Bill b, BillPayment p) async {
    setState(() => _busy = true);
    try {
      final bytes = await _repo.receiptPdf(b, p);
      await Printing.layoutPdf(name: receiptNo(b, p), onLayout: (_) async => bytes);
    } catch (e) {
      if (mounted) AppFeedback.error(context, 'Could not print the receipt: ${ErrorFormatter.format(e)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _recordPayment(Bill b) async {
    final p = await showModalBottomSheet<BillPayment>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _PaymentSheet(bill: b),
    );
    if (p == null || !mounted) return;
    await _run(
      () => _repo.addPayment(b.id!, p),
      p.amount == b.outstanding ? '${b.billNo} is paid in full.' : 'Payment of Tk ${taka(p.amount)} recorded.',
    );
  }

  Future<void> _removePayment(Bill b, BillPayment p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove this payment?'),
        content: Text('Tk ${taka(p.amount)} by ${p.method} on ${billDate(p.paidOn)}. '
            '${p.advanceId == null ? '' : 'The money goes back to the client\'s advance. '}'
            'Managers and admins are told.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Remove')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _run(() => _repo.deletePayment(p.id!), 'Payment removed.');
  }

  Future<void> _void(Bill b) async {
    final reason = await askForText(
      context,
      title: 'Void ${b.billNo}?',
      message: 'The number stays used, the bill stays in the list marked void, '
          'and its challan quantities can be billed again.',
      hint: 'Reason (required)',
      confirmLabel: 'Void',
      destructive: true,
    );
    if (reason == null || !mounted) return;
    if (reason.trim().isEmpty) {
      AppFeedback.warning(context, 'Give a reason for voiding.');
      return;
    }
    await _run(() => _repo.voidBill(b.id!, reason), '${b.billNo} is void.');
  }

  Future<void> _delete(Bill b) async {
    final ok = await askForText(
      context,
      title: 'Delete ${b.billNo}?',
      message: 'It was never approved, so it is deleted for good.',
      hint: 'Type DELETE',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (ok == null || !mounted) return;
    if (ok.trim() != 'DELETE') {
      AppFeedback.warning(context, 'Nothing was deleted: type DELETE to confirm.');
      return;
    }
    await _run(() => _repo.delete(b.id!), '${b.billNo} deleted.', leave: true);
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthBloc>().state;
    final me = auth is AuthAuthenticated ? auth.profile : null;
    final b = _b;
    final approver = me?.canApproveChallans ?? false;
    final muted = Theme.of(context).textTheme.bodySmall?.copyWith(color: AppColors.textTertiary);

    return Scaffold(
      backgroundColor: AppColors.surface0,
      appBar: ShellBar(title: Text(b?.billNo ?? 'Bill')),
      body: b == null
          ? Center(child: _error == null ? const CircularProgressIndicator() : Text(_error!))
          : _body(b, me, approver, muted, [
              DocButton(
                label: 'Print',
                icon: Icons.print_rounded,
                onPressed: _busy ? null : _print,
              ),
              if (!b.isVoid)
                IconButton(
                  tooltip: 'Edit',
                  icon: const Icon(Icons.edit_rounded),
                  onPressed: _busy ? null : () => _edit(b),
                ),
              if ((approver && !b.isVoid && b.payments.isEmpty) || !b.everApproved)
                PopupMenuButton<String>(
                  enabled: !_busy,
                  onSelected: (v) => v == 'void' ? _void(b) : _delete(b),
                  itemBuilder: (_) => [
                    // A bill with payments can't be voided (the database refuses).
                    if (approver && !b.isVoid && b.payments.isEmpty)
                      const PopupMenuItem(value: 'void', child: Text('Void')),
                    if (!b.everApproved) const PopupMenuItem(value: 'delete', child: Text('Delete')),
                  ],
                ),
            ]),
    );
  }

  Widget _body(Bill b, UserProfile? me, bool approver, TextStyle? muted, List<Widget> actions) => RefreshIndicator(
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
                    if (b.isVoid)
                      Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                        child: Text('Void: ${b.voidReason ?? ''}', style: muted),
                      ),
                    if (b.isPending || b.isRejected)
                      Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                        child: ApprovalBanner(
                          status: b.approvalStatus,
                          rejectionReason: b.rejectionReason,
                          submittedBy: b.updatedByName,
                          canReview: approver,
                          review: ({required bool approve, String? reason}) =>
                              _repo.review(b.id!, approve: approve, reason: reason),
                          onReviewed: _load,
                        ),
                      ),
                    if (b.canSavePdf || b.payments.isNotEmpty)
                      _Payments(
                        bill: b,
                        canRecord: (me?.canRecordPayments ?? false) && b.isOwed && !_busy,
                        canRemove: (p) => approver || (me?.canRecordPayments ?? false) && p.createdBy == me?.id,
                        onRecord: () => _recordPayment(b),
                        advance: _ledger?.unusedAdvance ?? 0,
                        onUseAdvance: () => _useAdvance(b, _ledger!),
                        onRemove: (p) => _removePayment(b, p),
                        onReceipt: _busy ? null : (p) => _printReceipt(b, p),
                      ),
                    Container(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      decoration: BoxDecoration(
                        color: AppColors.surface1,
                        borderRadius: AppRadius.card,
                        border: Border.all(color: AppColors.surface2),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          DocHeader(
                            title: '${b.billNo}  ·  Tk ${taka(b.net)}',
                            subtitle: '${billDate(b.date)}  ·  ${b.clientName}',
                            actions: actions,
                            status: BillStatusChip(bill: b),
                          ),
                          const Divider(height: AppSpacing.lg),
                          A4Box(child: BillPdfView(bill: b)),
                          const Divider(height: AppSpacing.lg),
                          Text(
                            [
                              if (b.createdByName != null) 'Made by ${b.createdByName}',
                              if (b.updatedByName != null && b.updatedAt != null)
                                'last changed by ${b.updatedByName}, '
                                    '${DateFormat('d MMM yyyy, h:mm a').format(b.updatedAt!.toLocal())}',
                              if (b.reviewedByName != null && !b.isPending) 'reviewed by ${b.reviewedByName}',
                            ].join('  ·  '),
                            style: muted,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
}

/// The bill's PDF, drawn once per version of the bill.
class BillPdfView extends StatefulWidget {
  const BillPdfView({super.key, required this.bill, this.settings});
  final Bill bill;

  /// Today's company details, for a bill not saved yet.
  final CompanySettings? settings;

  @override
  State<BillPdfView> createState() => _BillPdfViewState();
}

class _BillPdfViewState extends State<BillPdfView> {
  late Future<Uint8List> _pdf = _build();

  Future<Uint8List> _build() => context.read<BillsRepository>().billPdf(widget.bill, settings: widget.settings);

  @override
  void didUpdateWidget(BillPdfView old) {
    super.didUpdateWidget(old);
    if (old.bill != widget.bill) _pdf = _build();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
        future: _pdf,
        builder: (_, s) => s.hasError
            ? Center(child: Text('Could not draw the bill: ${ErrorFormatter.format(s.error!)}'))
            : !s.hasData
                ? const Center(child: CircularProgressIndicator())
                : ExcludeFocus(
                    child: SfPdfViewer.memory(s.data!, enableTextSelection: false, canShowScrollHead: false),
                  ),
      );
}

/// Phones and the form: the bill on its own page.
class BillPreviewPage extends StatelessWidget {
  const BillPreviewPage({super.key, required this.bill, this.settings});
  final Bill bill;
  final CompanySettings? settings;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Preview')),
        body: SafeArea(child: BillPdfView(bill: bill, settings: settings)),
      );
}

/// Paid / owed, the payments, and Record payment.
class _Payments extends StatelessWidget {
  const _Payments({
    required this.bill,
    required this.canRecord,
    required this.canRemove,
    required this.onRecord,
    required this.advance,
    required this.onUseAdvance,
    required this.onRemove,
    required this.onReceipt,
  });
  final Bill bill;
  final bool canRecord;
  final bool Function(BillPayment) canRemove;
  final VoidCallback onRecord;

  /// The client's unused advance, in paisa.
  final int advance;
  final VoidCallback onUseAdvance;
  final void Function(BillPayment) onRemove;
  final void Function(BillPayment)? onReceipt;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final b = bill;
    final muted = theme.textTheme.bodySmall?.copyWith(color: AppColors.textTertiary);
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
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
              Expanded(child: Text('Payments', style: theme.textTheme.titleMedium)),
              PayStatusChip(bill: b),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.lg,
            runSpacing: AppSpacing.xs,
            children: [
              Text('Bill  Tk ${taka(b.net)}'),
              Text('Paid  Tk ${taka(b.paid)}'),
              Text('Owed  Tk ${taka(b.outstanding)}', style: theme.textTheme.titleSmall),
            ],
          ),
          // Transparent Material: list tile ripples show on the card colour.
          Material(
            type: MaterialType.transparency,
            child: Column(
              children: [
                for (final p in b.payments)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title:
                        Text('Tk ${taka(p.amount)}  ·  ${p.method}${p.reference == null ? '' : '  ·  ${p.reference}'}'),
                    subtitle: Text(
                      [
                        billDate(p.paidOn),
                        if (p.createdByName != null) 'by ${p.createdByName}',
                        if (p.note != null) p.note!,
                      ].join('  ·  '),
                      style: muted,
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // An advance got its receipt when the money came in.
                        if (p.advanceId == null)
                          IconButton(
                            tooltip: 'Print money receipt',
                            icon: const Icon(Icons.receipt_long_rounded),
                            onPressed: onReceipt == null ? null : () => onReceipt!(p),
                          ),
                        if (canRemove(p))
                          IconButton(
                            tooltip: 'Remove payment',
                            icon: const Icon(Icons.delete_outline_rounded),
                            onPressed: () => onRemove(p),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          if (canRecord) ...[
            const SizedBox(height: AppSpacing.sm),
            Align(
              alignment: Alignment.centerLeft,
              child: Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  OutlinedButton.icon(
                    onPressed: onRecord,
                    icon: const Icon(Icons.payments_rounded),
                    label: const Text('Record payment'),
                  ),
                  if (advance > 0)
                    OutlinedButton.icon(
                      onPressed: onUseAdvance,
                      icon: const Icon(Icons.savings_rounded),
                      label: Text('Use advance (Tk ${taka(advance)} available)'),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class PayStatusChip extends StatelessWidget {
  const PayStatusChip({super.key, required this.bill});
  final Bill bill;

  @override
  Widget build(BuildContext context) {
    final s = bill.payStatus;
    final color = switch (s) {
      PayStatus.paid => AppColors.success,
      PayStatus.partly => AppColors.warning,
      PayStatus.unpaid => AppColors.error,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppRadius.xs),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(s.label, style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w700)),
    );
  }
}

/// Bottom sheet: amount (starts at what is owed), date, method, reference.
class _PaymentSheet extends StatefulWidget {
  const _PaymentSheet({required this.bill});
  final Bill bill;

  @override
  State<_PaymentSheet> createState() => _PaymentSheetState();
}

class _PaymentSheetState extends State<_PaymentSheet> {
  late final _amount = TextEditingController(text: (widget.bill.outstanding / 100).toStringAsFixed(2));
  final _reference = TextEditingController();
  final _note = TextEditingController();
  DateTime _date = DateTime.now();
  String _method = 'Bank transfer';
  String? _problem;

  @override
  void dispose() {
    _amount.dispose();
    _reference.dispose();
    _note.dispose();
    super.dispose();
  }

  void _done() {
    final v = double.tryParse(_amount.text.replaceAll(',', '').trim());
    final paisa = v == null ? null : (v * 100).round();
    final owed = widget.bill.outstanding;
    setState(
      () => _problem = paisa == null || paisa <= 0
          ? 'Type the amount received.'
          : paisa > owed
              ? 'Only Tk ${taka(owed)} is owed.'
              : null,
    );
    if (_problem != null) return;
    Navigator.pop(
      context,
      BillPayment(paidOn: _date, amount: paisa!, method: _method, reference: _reference.text, note: _note.text),
    );
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.bill;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.md,
        0,
        AppSpacing.md,
        MediaQuery.of(context).viewInsets.bottom + AppSpacing.md,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Payment on ${b.billNo}', style: Theme.of(context).textTheme.titleLarge),
            Text('Owed: Tk ${taka(b.outstanding)}', style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: 'Amount received (Tk)', errorText: _problem),
            ),
            const SizedBox(height: AppSpacing.sm),
            DateField(label: 'Paid on', date: _date, onChanged: (d) => setState(() => _date = d)),
            const SizedBox(height: AppSpacing.sm),
            DropdownButtonFormField<String>(
              initialValue: _method,
              decoration: const InputDecoration(labelText: 'Method'),
              items: [for (final m in BillPayment.methods) DropdownMenuItem(value: m, child: Text(m))],
              onChanged: (m) => setState(() => _method = m ?? _method),
            ),
            const SizedBox(height: AppSpacing.sm),
            TextField(
              controller: _reference,
              decoration: const InputDecoration(labelText: 'Reference', hintText: 'Cheque / transaction no.'),
            ),
            const SizedBox(height: AppSpacing.sm),
            TextField(controller: _note, decoration: const InputDecoration(labelText: 'Note (optional)')),
            const SizedBox(height: AppSpacing.md),
            ElevatedButton.icon(
              onPressed: _done,
              icon: const Icon(Icons.check_rounded),
              label: const Text('Record payment'),
              style: ElevatedButton.styleFrom(minimumSize: const Size(0, 52), shape: const StadiumBorder()),
            ),
          ],
        ),
      ),
    );
  }
}
