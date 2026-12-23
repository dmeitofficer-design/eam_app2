// lib/features/ledger/presentation/ledger_sheets.dart
//
// Bottom sheets: one form for every ledger entry (opening due, advance, old
// due payment, refund), and one to use an advance on a bill or the old due.

import 'dart:math';

import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/date_field.dart';
import '../../../shared/widgets/design_kit.dart';
import '../../bills/data/models/bill.dart';
import '../../challans/data/models/delivery_challan.dart';
import '../data/client_ledger.dart';

/// Taka typed by the user -> paisa; null when not a number.
int? _paisa(String s) {
  final v = double.tryParse(s.replaceAll(',', '').trim());
  return v == null ? null : (v * 100).round();
}

/// What is wrong with [paisa], or null. [max]: the most it can be.
String? _amountProblem(int? paisa, int? max) => paisa == null || paisa <= 0
    ? 'Type the amount.'
    : max != null && paisa > max
        ? 'Only Tk ${taka(max)} is left.'
        : null;

Future<T?> _show<T>(BuildContext context, Widget sheet) => showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => sheet,
    );

/// [max] is the most the amount can be, filled in to start with. [challans]:
/// the client's, to link an advance to. [advance]: the one being refunded.
Future<LedgerEntry?> showLedgerEntrySheet(
  BuildContext context,
  LedgerKind kind, {
  int? max,
  List<DeliveryChallan> challans = const [],
  LedgerEntry? advance,
}) =>
    _show(context, _EntrySheet(kind: kind, max: max, challans: challans, advance: advance));

/// Asks which advance and how much to use [on] a bill or the old due,
/// of which [owed] is left.
Future<({String id, int amount})?> showUseAdvanceSheet(
  BuildContext context, {
  required ClientLedger ledger,
  required List<LedgerEntry> advances,
  required String on,
  required int owed,
}) =>
    _show(context, _UseAdvanceSheet(ledger: ledger, advances: advances, on: on, owed: owed));

class _SheetFrame extends StatelessWidget {
  const _SheetFrame({required this.title, this.subtitle, required this.children, required this.button, required this.onDone});
  final String title;
  final String? subtitle;
  final List<Widget> children;
  final String button;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) => DesignFormTheme(child: Builder(builder: _content));

  Widget _content(BuildContext context) => Padding(
        padding:
            EdgeInsets.fromLTRB(AppSpacing.md, 0, AppSpacing.md, MediaQuery.of(context).viewInsets.bottom + AppSpacing.md),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleMedium),
              if (subtitle != null) Text(subtitle!, style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: AppSpacing.md),
              for (final c in children) ...[c, const SizedBox(height: AppSpacing.sm)],
              ElevatedButton.icon(
                onPressed: onDone,
                icon: const Icon(Icons.check_rounded),
                label: Text(button),
              ),
            ],
          ),
        ),
      );
}

class _EntrySheet extends StatefulWidget {
  const _EntrySheet({required this.kind, this.max, required this.challans, this.advance});
  final LedgerKind kind;
  final int? max;
  final List<DeliveryChallan> challans;
  final LedgerEntry? advance;

  @override
  State<_EntrySheet> createState() => _EntrySheetState();
}

class _EntrySheetState extends State<_EntrySheet> {
  late final _amount =
      TextEditingController(text: widget.max == null ? '' : (widget.max! / 100).toStringAsFixed(2));
  final _reference = TextEditingController();
  final _note = TextEditingController();
  final _linkNo = TextEditingController();
  DateTime _date = DateTime.now();
  String _method = 'Bank transfer';
  AdvanceLink? _link;
  String? _challanId;
  String? _amountError;
  String? _linkError;

  @override
  void dispose() {
    for (final c in [_amount, _reference, _note, _linkNo]) {
      c.dispose();
    }
    super.dispose();
  }

  void _done() {
    final paisa = _paisa(_amount.text);
    final challan = _link == AdvanceLink.challan;
    setState(() {
      _amountError = _amountProblem(paisa, widget.max);
      _linkError = _link == null || (challan ? _challanId != null : _linkNo.text.trim().isNotEmpty)
          ? null
          : challan
              ? 'Pick the challan.'
              : 'Type the number.';
    });
    if (_amountError != null || _linkError != null) return;
    Navigator.pop(
      context,
      LedgerEntry(
        kind: widget.kind,
        date: _date,
        amount: paisa!,
        method: widget.kind == LedgerKind.openingDue ? null : _method,
        reference: _reference.text,
        note: _note.text,
        link: _link,
        linkNo: challan ? null : _linkNo.text,
        challanId: challan ? _challanId : null,
        sourceId: widget.advance?.id,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final opening = widget.kind == LedgerKind.openingDue;
    final max = widget.max;
    return _SheetFrame(
      title: switch (widget.kind) {
        LedgerKind.openingDue => 'Opening due',
        LedgerKind.advance => 'Advance received',
        LedgerKind.duePayment => 'Payment of the old due',
        LedgerKind.refund => 'Refund advance ${widget.advance?.receiptNo ?? ''}',
      },
      subtitle: switch (widget.kind) {
        LedgerKind.openingDue => 'What the client already owed, for sales that have no bill in this app.',
        LedgerKind.advance => 'Money received before a bill. Use it on a bill later.',
        LedgerKind.duePayment => 'Old due left: Tk ${taka(max ?? 0)}',
        LedgerKind.refund => 'Unused: Tk ${taka(max ?? 0)}',
      },
      button: 'Save',
      onDone: _done,
      children: [
        TextField(
          controller: _amount,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: 'Amount (Tk)', errorText: _amountError),
        ),
        DateField(
          label: opening ? 'Due as of' : 'Date',
          date: _date,
          onChanged: (d) => setState(() => _date = d),
        ),
        if (widget.kind == LedgerKind.advance) ...[
          DropdownButtonFormField<AdvanceLink?>(
            initialValue: _link,
            decoration: const InputDecoration(labelText: 'Against'),
            items: [
              const DropdownMenuItem(child: Text('Nothing yet')),
              for (final l in AdvanceLink.values)
                if (l != AdvanceLink.challan || widget.challans.isNotEmpty)
                  DropdownMenuItem(value: l, child: Text(l.label)),
            ],
            onChanged: (l) => setState(() {
              _link = l;
              _linkError = null;
            }),
          ),
          if (_link == AdvanceLink.challan)
            DropdownButtonFormField<String>(
              initialValue: _challanId,
              isExpanded: true,
              decoration: InputDecoration(labelText: 'Challan', errorText: _linkError),
              items: [
                for (final c in widget.challans)
                  DropdownMenuItem(value: c.id, child: Text('${c.challanNo}  ·  ${billDate(c.date)}')),
              ],
              onChanged: (id) => setState(() => _challanId = id),
            )
          else if (_link != null)
            TextField(
              controller: _linkNo,
              decoration: InputDecoration(labelText: '${_link!.label} no', errorText: _linkError),
            ),
        ],
        if (!opening)
          DropdownButtonFormField<String>(
            initialValue: _method,
            decoration: const InputDecoration(labelText: 'Method'),
            items: [for (final m in BillPayment.methods) DropdownMenuItem(value: m, child: Text(m))],
            onChanged: (m) => setState(() => _method = m ?? _method),
          ),
        TextField(
          controller: _reference,
          decoration: InputDecoration(
            labelText: 'Reference (optional)',
            hintText: opening ? 'Old bill or file no.' : 'Cheque / transaction no.',
          ),
        ),
        TextField(
          controller: _note,
          decoration: InputDecoration(
            labelText: 'Note (optional)',
            hintText: widget.kind == LedgerKind.advance ? 'What they will buy' : null,
          ),
        ),
      ],
    );
  }
}

class _UseAdvanceSheet extends StatefulWidget {
  const _UseAdvanceSheet({required this.ledger, required this.advances, required this.on, required this.owed});
  final ClientLedger ledger;
  final List<LedgerEntry> advances;
  final String on;
  final int owed;

  @override
  State<_UseAdvanceSheet> createState() => _UseAdvanceSheetState();
}

class _UseAdvanceSheetState extends State<_UseAdvanceSheet> {
  late LedgerEntry _advance = widget.advances.first;
  late final _amount = TextEditingController(text: _most);
  String? _problem;

  int get _max => min(widget.owed, widget.ledger.unusedOf(_advance));
  String get _most => (_max / 100).toStringAsFixed(2);

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  void _done() {
    final paisa = _paisa(_amount.text);
    setState(() => _problem = _amountProblem(paisa, _max));
    if (_problem == null) Navigator.pop(context, (id: _advance.id!, amount: paisa!));
  }

  @override
  Widget build(BuildContext context) => _SheetFrame(
        title: 'Use advance on ${widget.on}',
        subtitle: 'Owed: Tk ${taka(widget.owed)}',
        button: 'Use advance',
        onDone: _done,
        children: [
          DropdownButtonFormField<LedgerEntry>(
            initialValue: _advance,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Advance'),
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
              _amount.text = _most;
              _problem = null;
            }),
          ),
          TextField(
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: 'Amount to use (Tk)', errorText: _problem),
          ),
        ],
      );
}
