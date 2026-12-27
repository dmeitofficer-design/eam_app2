// lib/features/ledger/presentation/client_ledger_screen.dart
//
// One client's ledger: totals, what waits for approval, the pages to record
// opening dues, advances and old due payments, and every approved line with
// its running balance.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:printing/printing.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/shell/shell_bar.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/error_formatter.dart';
import '../../../core/utils/feedback.dart';
import '../../../shared/widgets/design_kit.dart';
import '../../auth/presentation/bloc/auth_bloc.dart';
import '../../bills/data/models/bill.dart';
import '../../bills/data/repositories/bills_repository.dart';
import '../../challans/data/models/delivery_challan.dart';
import '../../challans/data/repositories/challans_repository.dart';
import '../../clients/data/models/hospital_client.dart';
import '../../clients/data/repositories/clients_repository.dart';
import '../data/client_ledger.dart';
import '../data/ledger_repository.dart';
import 'transaction_pages.dart';
import 'voucher_card.dart';

class ClientLedgerScreen extends StatefulWidget {
  const ClientLedgerScreen({super.key, required this.clientId});
  final String clientId;

  @override
  State<ClientLedgerScreen> createState() => _ClientLedgerScreenState();
}

class _ClientLedgerScreenState extends State<ClientLedgerScreen> {
  HospitalClient? _client;
  ClientLedger? _ledger;
  String? _error;
  bool _busy = false;

  LedgerRepository get _repo => context.read<LedgerRepository>();

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final data = await Future.wait<Object>([
        context.read<ClientsRepository>().getClientById(widget.clientId),
        _repo.forClient(widget.clientId),
      ]);
      if (!mounted) return;
      setState(() {
        _client = data[0] as HospitalClient;
        _ledger = data[1] as ClientLedger;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = ErrorFormatter.format(e));
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      if (!mounted) return;
      unawaited(HapticFeedback.mediumImpact());
      AppFeedback.error(context, ErrorFormatter.format(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Opens a transaction page; it stays open, with what was typed, if the
  /// server refuses.
  Future<void> _open(Widget page) async {
    final sent = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => page));
    if ((sent ?? false) && mounted) await _load();
  }

  Future<void> _add(LedgerKind kind, {int? max, LedgerEntry? advance}) async {
    var challans = const <DeliveryChallan>[];
    if (kind == LedgerKind.advance) {
      await _run(() async {
        final all = await context.read<ChallansRepository>().getForClient(widget.clientId);
        // Billed to this client, not only delivered to it.
        challans = [for (final c in all) if (c.clientId == widget.clientId && !c.isVoid) c];
      });
      if (!mounted) return;
    }
    await _open(
      TransactionPage(
        kind: kind,
        clientName: _client!.name,
        balance: _ledger!.balance,
        max: max,
        challans: challans,
        advance: advance,
        onSubmit: (e) => _repo.add(widget.clientId, e),
      ),
    );
  }

  Future<void> _useOnOldDue(ClientLedger l) => _open(
        UseAdvancePage(
          clientName: _client!.name,
          ledger: l,
          advances: l.usableAdvances(),
          on: 'the old due',
          owed: l.oldDueLeft,
          onSubmit: (id, amount) => _repo.useAdvance(id, amount: amount),
        ),
      );

  Future<void> _reverse(LedgerEntry e) async {
    final what = '${e.kind.label} of Tk ${taka(e.amount)} on ${billDate(e.date)}.';
    if (await askToReverse(context, what, entryId: e.id) && mounted) await _load();
  }

  Future<void> _print(String name, Future<Uint8List> Function(BillsRepository) pdf) => _run(() async {
        final bytes = await pdf(context.read<BillsRepository>());
        await Printing.layoutPdf(name: name, onLayout: (_) async => bytes);
      });

  Future<void> _openBill(Bill b) async {
    await context.push('/bills/${b.id}', extra: b);
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) => DesignFormTheme(child: Builder(builder: _page));

  Widget _page(BuildContext context) {
    final c = _client;
    final l = _ledger;
    return Scaffold(
      backgroundColor: AppColors.surface0,
      appBar: ShellBar(title: Text(c == null ? 'Ledger' : 'Ledger  ·  ${c.name}', overflow: TextOverflow.ellipsis)),
      body: c == null || l == null
          ? Center(
              child: _error == null
                  ? const CircularProgressIndicator()
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!),
                        TextButton(
                          onPressed: () {
                            setState(() => _error = null);
                            unawaited(_load());
                          },
                          child: const Text('Try again'),
                        ),
                      ],
                    ),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.all(AppSpacing.md),
                children: [
                  Center(
                    child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1000), child: _body(context, c, l)),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _body(BuildContext context, HospitalClient c, ClientLedger l) {
    final auth = context.watch<AuthBloc>().state;
    final me = auth is AuthAuthenticated ? auth.profile : null;
    final canWrite = me?.canRecordPayments ?? false;
    final theme = Theme.of(context);
    final wide = MediaQuery.sizeOf(context).width >= AppConstants.tabletBreakpoint;
    final rows = l.rows;

    Widget button(String label, Widget icon, VoidCallback onPressed) => OutlinedButton.icon(
          onPressed: _busy ? null : onPressed,
          icon: IconTheme.merge(data: const IconThemeData(size: 18), child: icon),
          label: Text(label),
        );

    final waiting = l.waiting;
    final card = Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: DesignLook.fill,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DocHeader(
            title: balanceText(l.balance),
            subtitle: [if (c.clientCode.isNotEmpty) c.clientCode, c.name].join('  ·  '),
            actions: [
              DocButton(
                label: 'Print statement',
                icon: Icons.print_rounded,
                onPressed: _busy || rows.isEmpty
                    ? null
                    : () => _print('Statement_${c.clientCode}', (r) => r.statementPdf(c, l)),
              ),
            ],
            status: const SizedBox.shrink(),
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.lg,
            runSpacing: AppSpacing.xs,
            children: [
              Text('Old due left  Tk ${taka(l.oldDueLeft)}'),
              Text('Unpaid bills  Tk ${taka(l.billsOwed)}'),
              Text('Unused advance  Tk ${taka(l.unusedAdvance)}'),
            ],
          ),
          if (canWrite) ...[
            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                button('Record advance', const AdvanceIcon(), () => _add(LedgerKind.advance)),
                button('Add opening due', const Icon(Icons.history_rounded), () => _add(LedgerKind.openingDue)),
                if (l.oldDueLeft > 0)
                  button('Record old due payment', const Icon(Icons.payments_rounded),
                      () => _add(LedgerKind.duePayment, max: l.oldDueLeft),),
                if (l.oldDueLeft > 0 && l.unusedAdvance > 0)
                  button('Use advance on old due', const Icon(Icons.swap_horiz_rounded), () => _useOnOldDue(l)),
              ],
            ),
          ],
          Divider(height: AppSpacing.lg, color: DesignLook.hairline),
          if (rows.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
              child: Text(
                'Nothing here yet. Approved bills show up by themselves.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium,
              ),
            )
          else ...[
            if (wide) const _Line(cells: ['Date', 'Details', 'Debit', 'Credit', 'Balance'], header: true),
            for (final r in rows) _row(theme, r, l, c, wide, canWrite),
          ],
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (waiting.isNotEmpty) ...[
          Text('Waiting for approval: not counted yet', style: theme.textTheme.titleSmall),
          const SizedBox(height: AppSpacing.xs),
          for (final v in waiting) VoucherCard(key: ValueKey(v.id), voucher: v, onChanged: _load),
          const SizedBox(height: AppSpacing.xs),
        ],
        card,
      ],
    );
  }

  Widget _row(ThemeData theme, LedgerRow r, ClientLedger l, HospitalClient c, bool wide, bool canWrite) {
    // A reversed entry is only history.
    final e = r.reversed ? null : r.entry;
    final unused = e?.kind == LedgerKind.advance ? l.unusedOf(e!) : 0;
    final menu = <(String, VoidCallback)>[
      if (e?.receiptNo != null) ('Print money receipt', () => _print(e!.receiptNo!, (p) => p.ledgerReceiptPdf(c, e))),
      if (canWrite && unused > 0) ('Refund', () => _add(LedgerKind.refund, max: unused, advance: e)),
      if (e != null && canWrite) ('Reverse', () => _reverse(e)),
    ];
    final muted = theme.textTheme.bodySmall;
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          r.title,
          style: r.reversed && r.credit + r.debit > 0 && !r.title.startsWith('Reversal')
              ? theme.textTheme.titleSmall?.copyWith(decoration: TextDecoration.lineThrough)
              : theme.textTheme.titleSmall,
        ),
        for (final s in [
          if (!wide) billDate(r.date),
          r.detail,
          if (unused > 0) 'Unused: Tk ${taka(unused)}',
          if (e?.createdByName != null)
            'by ${e!.createdByName}${e.approvedByName == null ? '' : ', approved by ${e.approvedByName}'}',
        ])
          if (s.isNotEmpty) Text(s, style: muted),
      ],
    );
    final balance = r.balance == 0 ? '0.00' : '${taka(r.balance.abs())} ${r.balance > 0 ? 'due' : 'advance'}';
    final more = SizedBox(
      width: 40,
      child: menu.isEmpty
          ? null
          : PopupMenuButton<VoidCallback>(
              enabled: !_busy,
              onSelected: (run) => run(),
              itemBuilder: (_) => [for (final (label, run) in menu) PopupMenuItem(value: run, child: Text(label))],
            ),
    );
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: r.bill == null ? null : () => _openBill(r.bill!),
        child: wide
            ? _Line(
                cells: [
                  billDate(r.date),
                  '',
                  if (r.debit == 0) '' else taka(r.debit),
                  if (r.credit == 0) '' else taka(r.credit),
                  balance,
                ],
                details: details,
                trailing: more,
              )
            : Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: details),
                    const SizedBox(width: AppSpacing.sm),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        if (r.debit > 0) Text('+ ${taka(r.debit)}', style: theme.textTheme.titleSmall),
                        if (r.credit > 0)
                          Text('− ${taka(r.credit)}',
                              style: theme.textTheme.titleSmall?.copyWith(color: DesignLook.approveText),),
                        Text(balance, style: muted),
                      ],
                    ),
                    more,
                  ],
                ),
              ),
      ),
    );
  }
}

/// One line of the desktop table.
class _Line extends StatelessWidget {
  const _Line({required this.cells, this.details, this.trailing, this.header = false});
  final List<String> cells;

  /// Instead of the second cell's text.
  final Widget? details;
  final Widget? trailing;
  final bool header;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final style = header ? text.bodySmall : text.bodyMedium;
    Widget amount(int i, double width) =>
        SizedBox(width: width, child: Text(cells[i], style: style, textAlign: TextAlign.right));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 100, child: Text(cells[0], style: style)),
          Expanded(child: details ?? Text(cells[1], style: style)),
          amount(2, 120),
          amount(3, 120),
          amount(4, 170),
          trailing ?? const SizedBox(width: 40),
        ],
      ),
    );
  }
}
