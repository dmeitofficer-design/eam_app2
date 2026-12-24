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
import '../../../../core/theme/design_type.dart';
import '../../../../shared/widgets/design_kit.dart';
import '../../../../shared/widgets/document_list.dart';
import '../../../purchases/presentation/widgets/purchase_widgets.dart' show formatBillDate;
import '../../../ledger/data/client_ledger.dart';
import '../../../ledger/data/ledger_repository.dart';
import '../../../ledger/data/ledger_voucher.dart';
import '../../../ledger/presentation/transaction_pages.dart';
import '../../../ledger/presentation/voucher_card.dart';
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

  /// Payments and reversals of this bill waiting for approval.
  List<LedgerVoucher> _waiting = const [];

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
        unawaited(_loadWaiting());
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

  /// Without it the bill just shows nothing waiting.
  Future<void> _loadWaiting() async {
    final waiting = await context
        .read<LedgerRepository>()
        .waiting(billId: widget.billId)
        .catchError((Object _) => const <LedgerVoucher>[]);
    if (mounted) setState(() => _waiting = waiting);
  }

  Future<void> _openTransaction(Widget page) async {
    final sent = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => page));
    if ((sent ?? false) && mounted) await _load();
  }

  Future<void> _useAdvance(Bill b, ClientLedger ledger) => _openTransaction(
        UseAdvancePage(
          clientName: b.clientName,
          ledger: ledger,
          advances: ledger.usableAdvances(b),
          on: b.billNo!,
          owed: b.outstanding,
          onSubmit: (id, amount) => context.read<LedgerRepository>().useAdvance(id, billId: b.id, amount: amount),
        ),
      );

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

  Future<void> _recordPayment(Bill b) => _openTransaction(
        TransactionPage(
          kind: LedgerKind.duePayment,
          bill: b,
          clientName: b.clientName,
          max: b.outstanding,
          onSubmit: (e) => _repo.addPayment(
            b.id!,
            BillPayment(
              paidOn: e.date,
              amount: e.amount,
              method: e.method!,
              reference: e.reference,
              note: e.note,
              bankAccount: e.bankAccount,
            ),
          ),
        ),
      );

  Future<void> _reversePayment(BillPayment p) async {
    final what = 'Tk ${taka(p.amount)} by ${p.method} on ${formatBillDate(p.paidOn)}.'
        '${p.advanceId == null ? '' : ' The money goes back to the client\'s advance.'}';
    if (await askToReverse(context, what, paymentId: p.id) && mounted) await _load();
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
  Widget build(BuildContext context) => DesignFormTheme(child: Builder(builder: _page));

  Widget _page(BuildContext context) {
    final auth = context.watch<AuthBloc>().state;
    final me = auth is AuthAuthenticated ? auth.profile : null;
    final b = _b;
    final approver = me?.canApproveChallans ?? false;
    final muted = Theme.of(context).textTheme.bodySmall;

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
                    if (b.isVoid) DocNote(status: 'Void', color: DesignInk.subtitle, text: b.voidReason ?? ''),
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
                    for (final v in _waiting) VoucherCard(key: ValueKey(v.id), voucher: v, onChanged: _load),
                    _Payments(
                        bill: b,
                        canRecord: (me?.canRecordPayments ?? false) && b.isOwed && !_busy,
                        canReverse: me?.canRecordPayments ?? false,
                        onRecord: () => _recordPayment(b),
                        advance: _ledger?.unusedAdvance ?? 0,
                        onUseAdvance: () => _useAdvance(b, _ledger!),
                        onReverse: _reversePayment,
                        onReceipt: _busy ? null : (p) => _printReceipt(b, p),
                      ),
                    DesignCard(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          DocHeader(
                            title: b.billNo ?? '',
                            subtitle: '${b.clientName} · ${formatBillDate(b.date)}',
                            actions: actions,
                            status: DocStatus(billStatus(b)),
                          ),
                          Divider(height: AppSpacing.lg, color: DesignLook.hairline),
                          A4Box(child: BillPdfView(bill: b)),
                          Divider(height: AppSpacing.lg, color: DesignLook.hairline),
                          Text(
                            [
                              if (b.createdByName != null) 'Made by ${b.createdByName}',
                              if (b.updatedByName != null && b.updatedAt != null)
                                'last changed by ${b.updatedByName}, '
                                    '${DateFormat('d MMM yyyy, h:mm a').format(b.updatedAt!.toLocal())}',
                              if (b.reviewedByName != null && !b.isPending) 'reviewed by ${b.reviewedByName}',
                            ].join(' · '),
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

/// Bill amount, paid and owed, the payments, and Record payment.
class _Payments extends StatelessWidget {
  const _Payments({
    required this.bill,
    required this.canRecord,
    required this.canReverse,
    required this.onRecord,
    required this.advance,
    required this.onUseAdvance,
    required this.onReverse,
    required this.onReceipt,
  });
  final Bill bill;
  final bool canRecord;
  final bool canReverse;
  final VoidCallback onRecord;

  /// The client's unused advance, in paisa.
  final int advance;
  final VoidCallback onUseAdvance;
  final void Function(BillPayment) onReverse;
  final void Function(BillPayment)? onReceipt;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final b = bill;
    // Not approved yet, or void: there is an amount, but nothing is owed.
    final live = b.canSavePdf || b.payments.isNotEmpty;
    Widget figure(String label, int amount, {bool main = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              Expanded(child: Text(label, style: main ? text.titleSmall : text.bodyMedium)),
              Text(
                'Tk ${taka(amount)}',
                style: (main ? text.titleMedium : text.bodyMedium)?.copyWith(fontFeatures: tabularFigures),
              ),
            ],
          ),
        );
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: DesignCard(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(AppSpacing.md, 0, AppSpacing.md, b.payments.isEmpty ? 0 : AppSpacing.xs),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  figure('Bill amount', b.net, main: !live),
                  if (live) ...[
                    figure('Paid', b.paid),
                    figure('Owed', b.outstanding, main: true),
                  ],
                ],
              ),
            ),
            for (final p in b.payments) ...[
              Divider(height: 1, indent: 16, endIndent: 16, color: DesignLook.hairline),
              _paymentRow(p, text),
            ],
            if (canRecord) ...[
              Divider(height: 1, indent: 16, endIndent: 16, color: DesignLook.hairline),
              Padding(
                padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.md, AppSpacing.md, AppSpacing.xxs),
                child: Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    ElevatedButton(onPressed: onRecord, child: const Text('Record payment')),
                    if (advance > 0)
                      OutlinedButton(
                        onPressed: onUseAdvance,
                        child: Text('Use advance (Tk ${taka(advance)} available)'),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _paymentRow(BillPayment p, TextTheme text) => Padding(
        padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.xxs, AppSpacing.sm),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  Text('Tk ${taka(p.amount)}', style: text.titleSmall?.copyWith(fontFeatures: tabularFigures)),
                  Text(
                    [formatBillDate(p.paidOn), p.method, if (p.reference != null) p.reference!].join(' · '),
                    style: text.bodySmall?.copyWith(color: DesignInk.primary),
                  ),
                  if (p.bankAccount != null) Text(p.bankAccount!.label, style: text.bodySmall),
                  if (p.createdByName != null || p.approvedByName != null)
                    Text(
                      [
                        if (p.createdByName != null) 'Recorded by ${p.createdByName}',
                        if (p.approvedByName != null) 'approved by ${p.approvedByName}',
                      ].join(', '),
                      style: text.bodySmall,
                    ),
                  if (p.note != null) Text(p.note!, style: text.bodySmall),
                ],
              ),
            ),
            // An advance got its receipt when the money came in.
            if (p.advanceId == null)
              IconButton(
                tooltip: 'Print money receipt',
                icon: Icon(Icons.receipt_long_outlined, color: DesignInk.subtitle),
                onPressed: onReceipt == null ? null : () => onReceipt!(p),
              ),
            if (canReverse)
              IconButton(
                tooltip: 'Reverse payment',
                icon: Icon(Icons.undo_rounded, color: DesignInk.subtitle),
                onPressed: () => onReverse(p),
              ),
          ],
        ),
      );
}
