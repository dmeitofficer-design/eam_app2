// lib/features/ledger/presentation/transaction_pages.dart
//
// Full pages to record a transaction: opening due (the whole old contract),
// advance, old due payment, refund, payment on a bill, and use of an advance.
// Beside the form (below it on phones) is what it will do to the ledger.
// Nothing counts until a second person approves it.

import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/error_formatter.dart';
import '../../../core/utils/feedback.dart';
import '../../../shared/widgets/amount_input.dart';
import '../../../shared/widgets/date_field.dart';
import '../../../shared/widgets/design_kit.dart';
import '../../auth/presentation/bloc/auth_bloc.dart';
import '../../bills/data/models/bill.dart';
import '../../bills/data/models/company_settings.dart';
import '../../bills/data/repositories/bills_repository.dart';
import '../../challans/data/models/delivery_challan.dart';
import '../../config/data/repositories/config_repository.dart';
import '../../config/presentation/bloc/config_bloc.dart';
import '../../config/presentation/widgets/library_field.dart';
import '../data/client_ledger.dart';
import '../data/ledger_voucher.dart';

/// What is wrong with [paisa], or null. [max]: the most it can be.
String? _amountProblem(int? paisa, [int? max]) => paisa == null || paisa <= 0
    ? 'Type the amount.'
    : max != null && paisa > max
        ? 'Only Tk ${taka(max)} is left.'
        : null;

String _typed(int paisa) => (paisa / 100).toStringAsFixed(2);

/// Who approves what the signed-in user records.
String _approver(BuildContext context) {
  final auth = context.read<AuthBloc>().state;
  return approverOf(auth is AuthAuthenticated ? auth.profile.role.value : '');
}

/// A coin dropping into a tray: money received ahead. Coloured and sized by
/// the button it is in.
class AdvanceIcon extends StatelessWidget {
  const AdvanceIcon({super.key});

  @override
  Widget build(BuildContext context) {
    final icon = IconTheme.of(context);
    return SvgPicture.asset(
      'assets/icons/advance.svg',
      width: icon.size,
      height: icon.size,
      colorFilter: icon.color == null ? null : ColorFilter.mode(icon.color!, BlendMode.srcIn),
    );
  }
}

/// The page around every form: [form] and [summary] side by side on wide
/// screens, then the one button.
class _Frame extends StatelessWidget {
  const _Frame({
    required this.title,
    required this.subtitle,
    required this.form,
    required this.summary,
    required this.button,
    required this.icon,
    required this.busy,
    required this.onDone,
  });
  final String title;
  final String subtitle;
  final List<Widget> Function(BuildContext) form;
  final Widget Function(BuildContext) summary;
  final String button;
  final Widget icon;
  final bool busy;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) => DesignFormTheme(child: Builder(builder: _page));

  Widget _page(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final wide = MediaQuery.sizeOf(context).width >= 1000;
    final fields = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final s in form(context)) ...[s, const SizedBox(height: AppSpacing.md)],
      ],
    );
    final side = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        summary(context),
        const SizedBox(height: AppSpacing.md),
        ElevatedButton.icon(
          onPressed: busy ? null : onDone,
          icon: busy
              ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : IconTheme.merge(data: const IconThemeData(size: 20), child: icon),
          label: Text(button),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'It waits for ${_approver(context)}, and counts once approved. After that it can\'t be edited, only reversed.',
          style: text.bodySmall,
        ),
      ],
    );
    return Scaffold(
      backgroundColor: AppColors.surface0,
      appBar: AppBar(
        backgroundColor: AppColors.surface0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: text.titleMedium),
            Text(subtitle, style: text.bodySmall, overflow: TextOverflow.ellipsis),
          ],
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: wide ? 1100 : 640),
              child: wide
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 3, child: fields),
                        const SizedBox(width: AppSpacing.lg),
                        Expanded(flex: 2, child: side),
                      ],
                    )
                  : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [fields, side]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Fields side by side, stacked when narrow.
class _Pair extends StatelessWidget {
  const _Pair(this.a, this.b);
  final Widget a, b;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (_, box) => box.maxWidth < 420
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [a, const SizedBox(height: AppSpacing.sm), b],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [Expanded(child: a), const SizedBox(width: AppSpacing.sm), Expanded(child: b)],
              ),
      );
}

class _Amount extends StatelessWidget {
  const _Amount({required this.controller, required this.label, this.error, required this.onChanged, this.autofocus = false});
  final TextEditingController controller;
  final String label;
  final String? error;
  final VoidCallback onChanged;
  final bool autofocus;

  @override
  Widget build(BuildContext context) => TextField(
        controller: controller,
        autofocus: autofocus,
        keyboardType: amountKeyboard,
        inputFormatters: const [AmountInput()],
        onChanged: (_) => onChanged(),
        decoration: InputDecoration(labelText: label, errorText: error),
      );
}

class _Method extends StatelessWidget {
  const _Method({required this.value, required this.onChanged});
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<String>(
        initialValue: value,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Paid by'),
        items: [for (final m in BillPayment.methods) DropdownMenuItem(value: m, child: Text(m))],
        onChanged: (m) => onChanged(m ?? value),
      );
}

/// The debit and credit lines, then a balance before and after.
class _Summary extends StatelessWidget {
  const _Summary({required this.lines, required this.balances});
  final List<LedgerRow> lines;

  /// (label, before, after), in paisa.
  final List<(String, int, int)> balances;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    Widget cell(String s, {TextStyle? style}) =>
        SizedBox(width: 96, child: Text(s, textAlign: TextAlign.right, style: style ?? text.bodyMedium));
    String amount(int v) => v == 0 ? '' : taka(v);
    return DesignFormSection(
      title: 'How it goes in the ledger',
      children: [
        Row(
          children: [
            Expanded(child: Text('Details', style: text.bodySmall)),
            cell('Debit', style: text.bodySmall),
            cell('Credit', style: text.bodySmall),
          ],
        ),
        for (final l in lines)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(l.title, style: text.bodyMedium),
                      Text([billDate(l.date), if (l.detail.isNotEmpty) l.detail].join('  ·  '), style: text.bodySmall),
                    ],
                  ),
                ),
                cell(amount(l.debit)),
                cell(amount(l.credit)),
              ],
            ),
          ),
        Divider(height: AppSpacing.lg, color: DesignLook.hairline),
        for (final (label, before, after) in balances) ...[
          Text(label, style: text.bodySmall),
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.xs),
            child: Text('Tk ${taka(before)}  →  Tk ${taka(after)}', style: text.titleSmall),
          ),
        ],
      ],
    );
  }
}

class _Product {
  String name = '';
  final qty = TextEditingController(text: '1');
}

class _Prior {
  _Prior(this.date);
  final amount = TextEditingController();
  final reference = TextEditingController();
  DateTime date;
  String method = 'Cash';

  /// Null: the first of our accounts.
  BankAccount? account;
}

/// Records an opening due, an advance, an old due payment or a refund; with
/// [bill], a payment on it. Pops true once [onSubmit] went through.
class TransactionPage extends StatelessWidget {
  const TransactionPage({
    super.key,
    required this.kind,
    required this.clientName,
    this.balance = 0,
    this.max,
    this.challans = const [],
    this.advance,
    this.bill,
    required this.onSubmit,
  });
  final LedgerKind kind;
  final String clientName;

  /// The client's now: above 0 they owe us.
  final int balance;

  /// The most the amount can be, filled in to start with.
  final int? max;

  /// The client's, to link an advance to.
  final List<DeliveryChallan> challans;

  /// The one being refunded.
  final LedgerEntry? advance;
  final Bill? bill;
  final Future<void> Function(LedgerEntry) onSubmit;

  @override
  Widget build(BuildContext context) => BlocProvider(
        create: (context) => ConfigBloc(repository: context.read<ConfigRepository>())..add(ConfigLoadRequested()),
        child: _Transaction(page: this),
      );
}

class _Transaction extends StatefulWidget {
  const _Transaction({required this.page});
  final TransactionPage page;

  @override
  State<_Transaction> createState() => _TransactionState();
}

class _TransactionState extends State<_Transaction> {
  late final _amount = TextEditingController(text: widget.page.max == null ? '' : _typed(widget.page.max!));
  final _reference = TextEditingController();
  final _note = TextEditingController();
  final _linkNo = TextEditingController();
  DateTime _date = DateTime.now();
  String _method = 'Bank transfer';
  List<BankAccount> _accounts = const [];
  BankAccount? _account;
  AdvanceLink? _link;
  String? _challanId;
  final _products = [_Product()];
  late final _prior = [_Prior(_date)];
  String? _amountError;
  String? _linkError;
  String? _productError;
  String? _priorError;
  bool _busy = false;

  TransactionPage get _p => widget.page;
  bool get _opening => _p.kind == LedgerKind.openingDue;
  bool get _hasProducts => _opening || (_p.kind == LedgerKind.advance && _link == null);

  @override
  void initState() {
    super.initState();
    unawaited(_loadAccounts());
  }

  Future<void> _loadAccounts() async {
    final s = await context.read<BillsRepository>().getSettings().catchError((Object _) => CompanySettings.fallback);
    if (mounted) {
      setState(() {
        _accounts = s.accounts;
        _account = s.accounts.first;
      });
    }
  }

  @override
  void dispose() {
    for (final c in [
      _amount, _reference, _note, _linkNo, //
      for (final p in _products) p.qty,
      for (final p in _prior) ...[p.amount, p.reference],
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  /// What is typed now, as the entry it becomes.
  LedgerEntry get _draft {
    final value = parsePaisa(_amount.text) ?? 0;
    final prior = [
      if (_opening)
        for (final p in _prior)
          if ((parsePaisa(p.amount.text) ?? 0) > 0)
            PriorPayment(
              date: p.date,
              amount: parsePaisa(p.amount.text)!,
              method: p.method,
              reference: p.reference.text,
              bankAccount: p.method == 'Bank transfer' ? p.account ?? _account : null,
            ),
    ];
    final challan = _link == AdvanceLink.challan;
    return LedgerEntry(
      kind: _p.kind,
      date: _date,
      amount: value - prior.fold(0, (s, p) => s + p.amount),
      contractValue: _opening ? value : null,
      priorPayments: prior,
      method: _opening ? null : _method,
      bankAccount: !_opening && _method == 'Bank transfer' ? _account : null,
      reference: _reference.text,
      note: _note.text,
      link: _link,
      linkNo: challan
          ? _p.challans.where((c) => c.id == _challanId).firstOrNull?.challanNo ?? ''
          : _linkNo.text.trim(),
      challanId: challan ? _challanId : null,
      sourceId: _p.advance?.id,
      items: [
        if (_hasProducts)
          for (final p in _products)
            if (p.name.trim().isNotEmpty) LedgerItem(p.name.trim(), int.tryParse(p.qty.text) ?? 0),
      ],
    );
  }

  Future<void> _done() async {
    final e = _draft;
    final challan = _link == AdvanceLink.challan;
    setState(() {
      _amountError = _amountProblem(parsePaisa(_amount.text), _p.max);
      _linkError = _link == null || (challan ? _challanId != null : _linkNo.text.trim().isNotEmpty)
          ? null
          : challan
              ? 'Pick the challan.'
              : 'Type the number.';
      _productError = _opening && e.items.isEmpty
          ? 'Add the product they bought.'
          : e.items.any((i) => i.qty <= 0)
              ? 'Every product needs a quantity.'
              : null;
      _priorError = !_opening || _amountError != null || e.amount > 0
          ? null
          : 'They already paid all of it, so nothing is due. Check the amounts.';
    });
    if ([_amountError, _linkError, _productError, _priorError].any((x) => x != null)) {
      AppFeedback.warning(context, 'Check the marked fields.');
      return;
    }
    setState(() => _busy = true);
    try {
      await _p.onSubmit(e);
      if (!mounted) return;
      unawaited(HapticFeedback.lightImpact());
      AppFeedback.success(context, 'Sent for approval to ${_approver(context)}.');
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      unawaited(HapticFeedback.mediumImpact());
      AppFeedback.error(context, ErrorFormatter.format(e));
      setState(() => _busy = false);
    }
  }

  void _changed() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final bill = _p.bill;
    final (title, button, icon) = switch (_p.kind) {
      LedgerKind.openingDue => ('Opening due', 'Record opening due', const Icon(Icons.history_rounded)),
      LedgerKind.advance => ('Advance received', 'Record advance', const AdvanceIcon()),
      LedgerKind.duePayment when bill != null => ('Payment on ${bill.billNo}', 'Record payment', const Icon(Icons.payments_rounded)),
      LedgerKind.duePayment => ('Payment of the old due', 'Record payment', const Icon(Icons.payments_rounded)),
      LedgerKind.refund => ('Refund advance ${_p.advance?.receiptNo ?? ''}', 'Record refund', const Icon(Icons.undo_rounded)),
    };
    return _Frame(
      title: title,
      subtitle: _p.clientName,
      button: button,
      icon: icon,
      busy: _busy,
      onDone: _done,
      form: _opening ? _openingForm : _moneyForm,
      summary: (_) {
        final e = _draft;
        if (bill != null) {
          return _Summary(
            lines: [
              LedgerRow(date: _date, title: 'Payment on ${bill.billNo}', detail: _method, credit: e.amount),
            ],
            balances: [('Owed on ${bill.billNo}', bill.outstanding, bill.outstanding - e.amount)],
          );
        }
        final lines = [for (final (_, l) in ClientLedger.linesOf(e, advanceNo: _p.advance?.receiptNo)) l];
        final after = lines.fold(_p.balance, (s, l) => s + l.debit - l.credit);
        return _Summary(
          lines: lines,
          balances: [
            if (_p.balance < 0 || after < 0)
              ('Advance we hold', max(0, -_p.balance), max(0, -after)),
            if (_p.balance > 0 || after > 0 || after == _p.balance) ('Client owes us', max(0, _p.balance), max(0, after)),
          ],
        );
      },
    );
  }

  static const _gap = SizedBox(height: AppSpacing.sm);

  Widget _noteField({String? hint}) => TextField(
        controller: _note,
        minLines: 1,
        maxLines: 3,
        decoration: InputDecoration(labelText: 'Note (optional)', hintText: hint),
      );

  // ── Opening due: the whole old contract ─────────────────────

  List<Widget> _openingForm(BuildContext context) => [
        DesignFormSection(
          title: 'Old contract',
          children: [
            _Pair(
              DateField(label: 'Contract date', date: _date, onChanged: (d) => setState(() => _date = d)),
              TextField(
                controller: _reference,
                onChanged: (_) => _changed(),
                decoration: const InputDecoration(labelText: 'Old bill / contract no. (optional)'),
              ),
            ),
            _gap,
            _Amount(
              controller: _amount,
              label: 'Contract value (Tk)',
              error: _amountError,
              onChanged: _changed,
              autofocus: true,
            ),
          ],
        ),
        _productsSection(context, 'Products'),
        DesignFormSection(
          title: 'Already paid',
          warning: _priorError,
          children: [
            Text('Every payment made before. Leave it empty if nothing was paid.',
                style: Theme.of(context).textTheme.bodySmall,),
            _gap,
            for (final (i, p) in _prior.indexed) ...[
              if (i > 0) Divider(height: AppSpacing.lg, color: DesignLook.hairline),
              _priorRow(p),
            ],
            _gap,
            _addButton('Add another payment', () => _prior.add(_Prior(_date))),
          ],
        ),
        DesignFormSection(title: 'Note', children: [_noteField()]),
      ];

  Widget _priorRow(_Prior p) => Column(
        key: ObjectKey(p),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Pair(
            _Amount(controller: p.amount, label: 'Amount paid (Tk)', onChanged: _changed),
            DateField(label: 'Paid on', date: p.date, onChanged: (d) => setState(() => p.date = d)),
          ),
          _gap,
          _Pair(
            _Method(value: p.method, onChanged: (m) => setState(() => p.method = m)),
            TextField(
              controller: p.reference,
              onChanged: (_) => _changed(),
              decoration: const InputDecoration(labelText: 'Receipt / cheque no. (optional)'),
            ),
          ),
          if (p.method == 'Bank transfer' && _account != null) ...[
            _gap,
            _AccountTile(
              label: 'Received in',
              account: p.account ?? _account!,
              accounts: _accounts,
              onChanged: (a) => setState(() => p.account = a),
            ),
          ],
          if (_prior.length > 1)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(onPressed: () => setState(() => _prior.remove(p)), child: const Text('Remove payment')),
            ),
        ],
      );

  Widget _addButton(String label, VoidCallback add) => Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () => setState(add),
          icon: const Icon(Icons.add_rounded, size: 20),
          label: Text(label),
        ),
      );

  Widget _productsSection(BuildContext context, String title) => DesignFormSection(
        title: title,
        warning: _productError,
        children: [
          for (final p in _products) ...[
            Row(
              key: ObjectKey(p),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: LibraryField(
                    value: p.name,
                    hint: 'Pick from the Machine Library, or type',
                    prefixIcon: Icons.precision_manufacturing_outlined,
                    options: (q) => context.read<ConfigBloc>().state.modelOptions(q),
                    onChanged: (v) => setState(() => p.name = v),
                    // The brand with the model, not the model alone.
                    onPicked: (o) => setState(() => p.name = o.label),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                SizedBox(
                  width: 72,
                  child: TextField(
                    controller: p.qty,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
                    onChanged: (_) => _changed(),
                    decoration: const InputDecoration(labelText: 'Qty'),
                  ),
                ),
                if (_products.length > 1)
                  IconButton(
                    tooltip: 'Remove product',
                    icon: const Icon(Icons.close_rounded, size: 20),
                    onPressed: () => setState(() => _products.remove(p)),
                  ),
              ],
            ),
            _gap,
          ],
          _addButton('Add another product', () => _products.add(_Product())),
        ],
      );

  // ── Money in or out now ─────────────────────────────────────

  List<Widget> _moneyForm(BuildContext context) {
    final out = _p.kind == LedgerKind.refund;
    final linkNo = _linkNo.text.trim();
    final oddQuotation = _link == AdvanceLink.quotation && linkNo.isNotEmpty && !isUsualQuotationNo(linkNo);
    return [
      DesignFormSection(
        title: 'Amount',
        children: [
          _Pair(
            _Amount(
              controller: _amount,
              label: out ? 'Amount given back (Tk)' : 'Amount received (Tk)',
              error: _amountError,
              onChanged: _changed,
              autofocus: true,
            ),
            DateField(label: out ? 'Paid back on' : 'Received on', date: _date, onChanged: (d) => setState(() => _date = d)),
          ),
          if (_p.max != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Text('${out ? 'Unused' : 'Owed'}: Tk ${taka(_p.max!)}', style: Theme.of(context).textTheme.bodySmall),
          ],
        ],
      ),
      if (_p.kind == LedgerKind.advance) ...[
        DesignFormSection(
          title: 'What it is for',
          children: [
            DropdownButtonFormField<AdvanceLink?>(
              initialValue: _link,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Against'),
              items: [
                const DropdownMenuItem(child: Text('Nothing yet')),
                for (final l in AdvanceLink.values)
                  if (l != AdvanceLink.challan || _p.challans.isNotEmpty) DropdownMenuItem(value: l, child: Text(l.label)),
              ],
              onChanged: (l) => setState(() {
                _link = l;
                _linkError = null;
              }),
            ),
            if (_link == AdvanceLink.challan) ...[
              _gap,
              DropdownButtonFormField<String>(
                initialValue: _challanId,
                isExpanded: true,
                decoration: InputDecoration(labelText: 'Challan', errorText: _linkError),
                items: [
                  for (final c in _p.challans)
                    DropdownMenuItem(value: c.id, child: Text('${c.challanNo}  ·  ${billDate(c.date)}')),
                ],
                onChanged: (id) => setState(() => _challanId = id),
              ),
            ] else if (_link != null) ...[
              _gap,
              TextField(
                controller: _linkNo,
                onChanged: (_) => _changed(),
                decoration: InputDecoration(
                  labelText: '${_link!.label} no.',
                  hintText: _link == AdvanceLink.quotation ? quotationExample : null,
                  errorText: _linkError,
                ),
              ),
              if (oddQuotation) ...[
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Quotation numbers usually look like $quotationExample. Check it; you can still go on.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: DesignLook.warnText),
                ),
              ],
            ],
          ],
        ),
        if (_link == null) _productsSection(context, 'Products they want (optional)'),
      ],
      DesignFormSection(
        title: out ? 'How it was paid back' : 'How it was paid',
        children: [
          _Pair(
            _Method(value: _method, onChanged: (m) => setState(() => _method = m)),
            TextField(
              controller: _reference,
              onChanged: (_) => _changed(),
              decoration: InputDecoration(
                labelText: _method == 'Cheque' ? 'Cheque no.' : 'Reference (optional)',
                hintText: _method == 'Cash' ? null : 'Transaction no.',
              ),
            ),
          ),
          if (_method == 'Bank transfer' && _account != null) ...[
            _gap,
            _AccountTile(
              label: out ? 'Paid from' : 'Received in',
              account: _account!,
              accounts: _accounts,
              onChanged: (a) => setState(() => _account = a),
            ),
          ],
        ],
      ),
      DesignFormSection(title: 'Note', children: [_noteField()]),
    ];
  }
}

/// Our bank account, with a menu to switch to another.
class _AccountTile extends StatelessWidget {
  const _AccountTile({required this.label, required this.account, required this.accounts, required this.onChanged});
  final String label;
  final BankAccount account;
  final List<BankAccount> accounts;
  final ValueChanged<BankAccount> onChanged;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return InputDecorator(
      decoration: InputDecoration(labelText: label),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(account.accountName, style: text.titleSmall),
                Text('A/C ${account.accountNo}', style: text.bodyMedium),
                Text(account.bankName, style: text.bodySmall),
              ],
            ),
          ),
          if (accounts.length > 1)
            PopupMenuButton<BankAccount>(
              tooltip: 'Switch account',
              color: DesignLook.surface,
              position: PopupMenuPosition.under,
              onSelected: onChanged,
              itemBuilder: (_) => [
                for (final a in accounts)
                  PopupMenuItem(
                    value: a,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(a.accountName, style: text.titleSmall),
                          Text(a.label, style: text.bodySmall),
                        ],
                      ),
                    ),
                  ),
              ],
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text('Switch account', style: text.bodyMedium?.copyWith(color: DesignLook.link)),
              ),
            ),
        ],
      ),
    );
  }
}

/// Uses one of [advances] on a bill, or on the old due, of which [owed] is
/// left. Pops true once [onSubmit] went through.
class UseAdvancePage extends StatefulWidget {
  const UseAdvancePage({
    super.key,
    required this.clientName,
    required this.ledger,
    required this.advances,
    required this.on,
    required this.owed,
    required this.onSubmit,
  });
  final String clientName;
  final ClientLedger ledger;
  final List<LedgerEntry> advances;
  final String on;
  final int owed;
  final Future<void> Function(String advanceId, int amount) onSubmit;

  @override
  State<UseAdvancePage> createState() => _UseAdvancePageState();
}

class _UseAdvancePageState extends State<UseAdvancePage> {
  late LedgerEntry _advance = widget.advances.first;
  late final _amount = TextEditingController(text: _typed(_max));
  String? _problem;
  bool _busy = false;

  int get _unused => widget.ledger.unusedOf(_advance);
  int get _max => min(widget.owed, _unused);

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _done() async {
    final paisa = parsePaisa(_amount.text);
    setState(() => _problem = _amountProblem(paisa, _max));
    if (_problem != null) return;
    setState(() => _busy = true);
    try {
      await widget.onSubmit(_advance.id!, paisa!);
      if (!mounted) return;
      unawaited(HapticFeedback.lightImpact());
      AppFeedback.success(context, 'Sent for approval to ${_approver(context)}.');
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      unawaited(HapticFeedback.mediumImpact());
      AppFeedback.error(context, ErrorFormatter.format(e));
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final amount = parsePaisa(_amount.text) ?? 0;
    return _Frame(
      title: 'Use advance on ${widget.on}',
      subtitle: widget.clientName,
      button: 'Use advance',
      icon: const Icon(Icons.swap_horiz_rounded),
      busy: _busy,
      onDone: _done,
      form: (_) => [
        DesignFormSection(
          title: 'Advance',
          children: [
            DropdownButtonFormField<LedgerEntry>(
              initialValue: _advance,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Take it from'),
              items: [
                for (final a in widget.advances)
                  DropdownMenuItem(
                    value: a,
                    child: Text(
                      [
                        a.receiptNo!,
                        billDate(a.date),
                        'Tk ${taka(widget.ledger.unusedOf(a))} unused',
                        if (a.linkText != null) a.linkText!,
                      ].join('  ·  '),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (a) => setState(() {
                _advance = a ?? _advance;
                _amount.text = _typed(_max);
                _problem = null;
              }),
            ),
            const SizedBox(height: AppSpacing.sm),
            _Amount(
              controller: _amount,
              label: 'Amount to use (Tk)',
              error: _problem,
              onChanged: () => setState(() {}),
            ),
          ],
        ),
      ],
      summary: (_) => _Summary(
        lines: [
          LedgerRow(
            date: DateTime.now(),
            title: 'Advance ${_advance.receiptNo} used on ${widget.on}',
            detail: 'No debit or credit: the money was credited when it came in',
          ),
        ],
        balances: [
          ('Owed on ${widget.on}', widget.owed, widget.owed - amount),
          ('Unused of ${_advance.receiptNo}', _unused, _unused - amount),
        ],
      ),
    );
  }
}
