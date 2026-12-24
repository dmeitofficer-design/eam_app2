// lib/features/bills/presentation/screens/bill_form_page.dart
//
// New / edit bill: pick a customer, tick their approved challans, choose
// how much of each line to bill and at what price, add extra lines, then
// discount, charges, VAT and AIT. The server checks quantities again.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/error_formatter.dart';
import '../../../../core/utils/feedback.dart';
import '../../../challans/data/models/delivery_challan.dart';
import '../../../challans/data/repositories/challans_repository.dart';
import '../../data/models/bill.dart';
import '../../data/models/company_settings.dart';
import '../../data/repositories/bills_repository.dart';
import '../../../../shared/widgets/amount_input.dart';
import '../../../../shared/widgets/date_field.dart';
import '../../../../shared/widgets/design_kit.dart';
import '../../../../shared/widgets/document_list.dart';
import '../../../purchases/presentation/widgets/purchase_widgets.dart' show formatBillDate;
import '../../../../shared/widgets/live_pdf_preview.dart';
import 'bill_detail_screen.dart';

/// Taka typed by the user -> paisa; null when not a number.
int? _paisa(String s) {
  final v = double.tryParse(s.replaceAll(',', '').trim());
  return v == null ? null : (v * 100).round();
}

String _takaText(int paisa) => paisa == 0 ? '' : (paisa / 100).toStringAsFixed(paisa % 100 == 0 ? 0 : 2);

String _pctText(double p) => p == p.roundToDouble() ? '${p.toInt()}' : '$p';

/// Customers are grouped by client record, or by name for typed-in ones.
String _customerKey(DeliveryChallan c) => c.clientId ?? 'name:${c.clientName.trim().toLowerCase()}';

/// One bill line being typed: from a challan line, or added by hand.
class _Line {
  _Line({this.challan, this.src, this.left, BillItem? from, this.suggested})
      : include = from != null || (left ?? 1) > 0,
        ait = from?.ait ?? false,
        desc = TextEditingController(text: from?.description ?? src?.description ?? ''),
        details = TextEditingController(text: from?.details ?? ''),
        brand = from?.brand ?? src?.brand,
        model = from?.model ?? src?.model,
        origin = from?.origin ?? src?.origin,
        unit = TextEditingController(text: from?.unit ?? src?.unit ?? 'Pcs'),
        qty = TextEditingController(text: '${from?.qty ?? (left ?? 1)}'),
        price = TextEditingController(text: _takaText(from?.unitPrice ?? suggested?.unitPrice ?? 0));

  final DeliveryChallan? challan;
  final ChallanItem? src;

  /// Most that can be billed on this challan line (null for hand lines).
  final int? left;

  /// The price this item was last billed at, filled in for new lines.
  final LastPrice? suggested;
  bool include;
  bool ait;
  final TextEditingController desc, details, unit, qty, price;
  final String? brand, model, origin;

  int get qtyValue => int.tryParse(qty.text.trim()) ?? 0;

  BillItem get item => BillItem(
        challanId: challan?.id,
        challanItemId: src?.id,
        challanNo: challan?.challanNo,
        description: desc.text,
        details: details.text,
        brand: brand,
        model: model,
        origin: origin,
        qty: qtyValue,
        unit: unit.text.trim().isEmpty ? 'Pcs' : unit.text.trim(),
        unitPrice: _paisa(price.text) ?? 0,
        ait: ait,
      );

  void dispose() {
    for (final c in [desc, details, unit, qty, price]) {
      c.dispose();
    }
  }
}

class BillFormPage extends StatefulWidget {
  const BillFormPage({super.key, this.existing, this.fromChallan});
  final Bill? existing;

  /// "Make bill" on a challan: start with its customer and it ticked.
  final DeliveryChallan? fromChallan;

  @override
  State<BillFormPage> createState() => _BillFormPageState();
}

class _BillFormPageState extends State<BillFormPage> {
  late final Bill? _old = widget.existing;
  late DateTime _date = _old?.date ?? DateTime.now();
  late final _name = TextEditingController(text: _old?.clientName);
  late final _address = TextEditingController(text: _old?.clientAddress);
  late final _delivery = TextEditingController(text: _old?.deliveryAddress);
  late final _attention = TextEditingController(text: _old?.attention);
  late final _mobile = TextEditingController(text: _old?.mobile);
  late final _po = TextEditingController(text: _old?.poRef);
  late final _narration = TextEditingController(text: _old?.narration);
  late final _terms = TextEditingController(text: _old?.terms);
  late final _discount = TextEditingController(text: _takaText(_old?.discount ?? 0));
  late final _service = TextEditingController(text: _takaText(_old?.serviceCharge ?? 0));
  late final _vat = TextEditingController(text: _pctText(_old?.vatPercent ?? 0));
  late final _ait = TextEditingController(text: _pctText(_old?.aitPercent ?? 7));
  late String _payMethod = _old?.payMethod ?? 'Bank';
  CompanySettings _settings = CompanySettings.fallback;
  Map<String, List<LastPrice>> _prices = const {};

  List<DeliveryChallan>? _challans;
  Map<String, int> _billed = {};
  String? _customer;
  String? _clientId;
  final _picked = <String>[];
  final _lines = <_Line>[];
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    for (final c in [
      _name,
      _address,
      _delivery,
      _attention,
      _mobile,
      _po,
      _narration,
      _terms,
      _discount,
      _service,
      _vat,
      _ait,
    ]) {
      c.dispose();
    }
    for (final l in _lines) {
      l.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final bills = context.read<BillsRepository>();
      final all = await context.read<ChallansRepository>().getChallans();
      final usable = [
        for (final c in all)
          if (!c.isVoid && !c.isPending && !c.isRejected) c,
      ];
      final billed = await bills.billed([for (final c in usable) c.id!]);
      // Nice to have: a bill can still be made without them.
      final settings = await bills.getSettings().catchError((_) => CompanySettings.fallback);
      final prices = await bills.lastPrices().catchError((_) => <String, List<LastPrice>>{});
      if (!mounted) return;
      _settings = settings;
      _prices = prices;
      if (_old == null || settings.vatLocked) _vat.text = _pctText(settings.vatPercent);
      if (_old == null) _ait.text = _pctText(settings.aitPercent);
      // This bill's own lines don't count against what's left while editing it.
      final mine = <String, int>{};
      for (final i in _old?.items ?? const <BillItem>[]) {
        if (i.challanItemId != null) mine[i.challanItemId!] = (mine[i.challanItemId!] ?? 0) + i.qty;
      }
      setState(() {
        _challans = usable;
        _billed = {for (final e in billed.entries) e.key: e.value.qty - (mine[e.key] ?? 0)};
      });
      final old = _old;
      if (old != null) {
        _restore(old);
      } else if (widget.fromChallan != null) {
        unawaited(_pickCustomer(_customerKey(widget.fromChallan!)));
        _toggle(widget.fromChallan!, true);
      }
    } catch (e) {
      if (mounted) setState(() => _error = ErrorFormatter.format(e));
    }
  }

  /// Editing: tick the bill's challans and put its lines back as they were.
  void _restore(Bill old) {
    final byId = {for (final c in _challans!) c.id: c};
    final first = old.items.map((i) => byId[i.challanId]).whereType<DeliveryChallan>().firstOrNull;
    setState(() {
      _customer = first == null ? null : _customerKey(first);
      _clientId = old.clientId;
      for (final i in old.items) {
        final ch = byId[i.challanId];
        final src = ch?.items.where((s) => s.id == i.challanItemId).firstOrNull;
        if (ch != null && !_picked.contains(ch.id)) _picked.add(ch.id!);
        _lines.add(_Line(challan: ch, src: src, left: src == null ? null : _leftOf(src), from: i));
      }
    });
  }

  int _leftOf(ChallanItem i) => i.qty - (_billed[i.id] ?? 0);

  /// This customer's last price for the item, else anyone's.
  LastPrice? _lastPrice(ChallanItem i, String customer) {
    final all = _prices[priceKey(i.model, i.description)] ?? const <LastPrice>[];
    final c = customer.trim().toLowerCase();
    return all.where((p) => p.clientName.trim().toLowerCase() == c).firstOrNull ?? all.firstOrNull;
  }

  Future<void> _pickCustomer(String key) async {
    final first = _challans!.firstWhere((c) => _customerKey(c) == key);
    setState(() {
      _customer = key;
      _clientId = first.clientId;
      _picked.clear();
      for (final l in _lines) {
        l.dispose();
      }
      _lines.clear();
      _name.text = first.clientName;
      _address.text = first.clientAddress;
      _delivery.text = first.deliveryAddress;
      _attention.text = first.contactName ?? '';
      _mobile.text = first.contactPhone ?? '';
      _po.text = [
        if ((first.workOrderNo ?? '').trim().isNotEmpty) 'Work Order: ${first.workOrderNo!.trim()}',
      ].join();
    });
    final terms = await context.read<BillsRepository>().lastTerms(first.clientName).catchError((_) => null);
    if (mounted && terms != null && _terms.text.trim().isEmpty) setState(() => _terms.text = terms);
  }

  void _toggle(DeliveryChallan c, bool on) {
    setState(() {
      if (on) {
        _picked.add(c.id!);
        // Challan lines go in challan order, before the hand-added ones.
        final at = _lines.lastIndexWhere((l) => l.challan != null) + 1;
        _lines.insertAll(at, [
          for (final i in c.items) _Line(challan: c, src: i, left: _leftOf(i), suggested: _lastPrice(i, c.clientName)),
        ]);
      } else {
        _picked.remove(c.id);
        for (final l in _lines.where((l) => l.challan?.id == c.id)) {
          l.dispose();
        }
        _lines.removeWhere((l) => l.challan?.id == c.id);
      }
    });
  }

  Bill _draft() => Bill(
        id: _old?.id,
        billNo: _old?.billNo,
        date: _date,
        clientId: _clientId,
        clientName: _name.text,
        clientAddress: _address.text,
        deliveryAddress: _delivery.text,
        attention: _attention.text,
        mobile: _mobile.text,
        poRef: _po.text,
        narration: _narration.text,
        terms: _terms.text,
        payMethod: _payMethod,
        discount: _paisa(_discount.text) ?? 0,
        serviceCharge: _paisa(_service.text) ?? 0,
        vatPercent: _settings.vatLocked ? _settings.vatPercent : double.tryParse(_vat.text.trim()) ?? 0,
        aitPercent: double.tryParse(_ait.text.trim()) ?? 0,
        items: [
          for (final l in _lines)
            if (l.include) l.item,
        ],
        createdByName: _old?.createdByName,
      );

  /// First problem with the draft, in words; null when it can be saved.
  String? _problem(Bill b) {
    if (b.clientName.trim().isEmpty || b.clientAddress.trim().isEmpty) return 'Customer name and address are required.';
    if (b.items.isEmpty) return 'Tick at least one line.';
    for (final (n, l) in _lines.where((l) => l.include).indexed) {
      if (l.desc.text.trim().isEmpty) return 'Line ${n + 1} has no description.';
      if (l.qtyValue < 1) return 'Line ${n + 1}: quantity must be 1 or more.';
      if (l.left != null && l.qtyValue > l.left!) {
        return 'Line ${n + 1}: only ${l.left} ${l.unit.text} left to bill on ${l.challan!.challanNo}.';
      }
      if (_paisa(l.price.text.isEmpty ? '0' : l.price.text) == null) return 'Line ${n + 1}: the price isn\'t a number.';
    }
    if (b.taxable < 0) return 'The discount is more than the bill.';
    return null;
  }

  Future<void> _save() async {
    final b = _draft();
    final problem = _problem(b);
    if (problem != null) {
      unawaited(HapticFeedback.mediumImpact());
      AppFeedback.warning(context, problem);
      return;
    }
    setState(() => _saving = true);
    try {
      final id = await context.read<BillsRepository>().save(_old?.id, b);
      if (!mounted) return;
      unawaited(HapticFeedback.lightImpact());
      Navigator.of(context).pop(id);
    } catch (e) {
      if (!mounted) return;
      unawaited(HapticFeedback.mediumImpact());
      AppFeedback.error(context, ErrorFormatter.format(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => DesignFormTheme(child: Builder(builder: _page));

  Widget _page(BuildContext context) {
    final theme = Theme.of(context);
    final challans = _challans;
    final b = _draft();
    // Customers that still have something left to bill (or this bill's).
    final customers = <String, String>{};
    for (final c in challans ?? const <DeliveryChallan>[]) {
      if (_customerKey(c) == _customer || c.items.any((i) => _leftOf(i) > 0)) {
        customers.putIfAbsent(_customerKey(c), () => c.clientName);
      }
    }
    final theirs = [
      for (final c in challans ?? const <DeliveryChallan>[])
        if (_customerKey(c) == _customer && (_picked.contains(c.id) || c.items.any((i) => _leftOf(i) > 0))) c,
    ];

    final width = MediaQuery.of(context).size.width;
    // Room for the form and the preview side by side, as on the challan form.
    final sidePreview = width >= 1100;

    return Scaffold(
      backgroundColor: AppColors.surface0,
      appBar: AppBar(
        backgroundColor: AppColors.surface0,
        title: Text(_old == null ? 'New bill' : 'Edit ${_old.billNo}', style: theme.textTheme.titleMedium),
        actions: [
          if (!sidePreview)
            TextButton.icon(
              onPressed: () => Navigator.of(context)
                  .push(MaterialPageRoute<void>(builder: (_) => BillPreviewPage(bill: b, settings: _settings))),
              icon: const Icon(Icons.visibility_outlined, size: 18),
              label: const Text('Preview'),
            ),
        ],
      ),
      body: _error != null
          ? Center(child: Text(_error!))
          : challans == null
              ? const Center(child: CircularProgressIndicator())
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      flex: 11,
                      child: ListView(
                        padding: EdgeInsets.all(width >= 900 ? 32 : 16),
                        children: [
                          Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 900),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  _Section('Customer and challans', [
                                    DropdownButtonFormField<String>(
                                      initialValue: customers.containsKey(_customer) ? _customer : null,
                                      isExpanded: true,
                                      style: theme.textTheme.bodyLarge,
                                      decoration: const InputDecoration(labelText: 'Customer'),
                                      hint: Text(
                                          customers.isEmpty ? 'No approved challans left to bill' : 'Pick a customer',),
                                      items: [
                                        for (final e in customers.entries)
                                          DropdownMenuItem(
                                              value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis),),
                                      ],
                                      onChanged: _old != null ? null : (k) => k == null ? null : _pickCustomer(k),
                                    ),
                                    if (_customer != null) ...[
                                      const SizedBox(height: AppSpacing.sm),
                                      Wrap(
                                        spacing: AppSpacing.sm,
                                        runSpacing: AppSpacing.xs,
                                        children: [
                                          for (final c in theirs)
                                            FilterChip(
                                              label: Text('${c.challanNo} · ${formatBillDate(c.date)}'),
                                              selected: _picked.contains(c.id),
                                              onSelected: (on) => _toggle(c, on),
                                            ),
                                        ],
                                      ),
                                    ],
                                  ]),
                                  _Section('Lines', [
                                    for (final (n, l) in _lines.indexed)
                                      _LineRow(
                                        key: ObjectKey(l),
                                        line: l,
                                        onChanged: () => setState(() {}),
                                        onRemove: l.challan != null
                                            ? null
                                            : () => setState(() {
                                                  _lines.remove(l);
                                                  l.dispose();
                                                }),
                                        number: n + 1,
                                      ),
                                    Align(
                                      alignment: Alignment.centerLeft,
                                      child: TextButton.icon(
                                        onPressed: () => setState(() => _lines.add(_Line())),
                                        icon: const Icon(Icons.add_rounded),
                                        label: const Text('Add a line'),
                                      ),
                                    ),
                                  ]),
                                  _Section('Bill details', [
                                    _Pair(
                                      Padding(
                                        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                                        child: DateField(
                                          label: 'Bill date',
                                          date: _date,
                                          lastDate: DateTime(2100),
                                          onChanged: (d) => setState(() => _date = d),
                                        ),
                                      ),
                                      _field(_po, 'PO / reference', hint: 'PO: 3262473 (25 Nov 2026)'),
                                    ),
                                    _field(_name, 'Customer name'),
                                    _field(_address, 'Address', lines: 2),
                                    _field(_delivery, 'Delivery address', lines: 2),
                                    _Pair(_field(_attention, 'Attention'), _field(_mobile, 'Mobile')),
                                    _field(_narration, 'Narration', hint: 'Bill for supply & delivery of …'),
                                    _field(_terms, 'Terms & reference', lines: 4, hint: 'Remembered for this customer'),
                                  ]),
                                  _Section('Money', [
                                    Text('Payment by', style: theme.textTheme.bodySmall),
                                    const SizedBox(height: AppSpacing.xs),
                                    SegmentedButton<String>(
                                      showSelectedIcon: false,
                                      segments: const [
                                        ButtonSegment(value: 'Bank', label: Text('Bank')),
                                        ButtonSegment(value: 'Cheque', label: Text('Cheque')),
                                        ButtonSegment(value: 'Cash', label: Text('Cash')),
                                      ],
                                      selected: {_payMethod},
                                      onSelectionChanged: (v) => setState(() => _payMethod = v.first),
                                    ),
                                    const SizedBox(height: AppSpacing.md),
                                    _Pair(
                                      _field(_discount, 'Less discount (Tk)', number: true),
                                      _field(_service, 'Installation / service charges (Tk)', number: true),
                                    ),
                                    _Pair(
                                      _settings.vatLocked
                                          ? _field(_vat, 'VAT % (fixed by an admin)', number: true, enabled: false)
                                          : _field(_vat, 'VAT %', number: true),
                                      _field(_ait, 'AIT/AT % (ticked lines)', number: true),
                                    ),
                                    const SizedBox(height: AppSpacing.sm),
                                    for (final (label, v, strong) in [
                                      ('Total amount', b.subtotal, false),
                                      if (b.discount > 0) ('Less discount', b.discount, false),
                                      if (b.serviceCharge > 0) ('Add charges', b.serviceCharge, false),
                                      if (b.vat > 0) ('Add VAT', b.vat, false),
                                      if (b.ait > 0) ('Less AIT/AT', b.ait, false),
                                      ('Net payable', b.net, true),
                                    ])
                                      Padding(
                                        padding: const EdgeInsets.symmetric(vertical: 4),
                                        child: Row(
                                          children: [
                                            Expanded(
                                              child: Text(label, style: strong ? theme.textTheme.titleSmall : null),
                                            ),
                                            Text(
                                              'Tk ${taka(v)}',
                                              style: (strong ? theme.textTheme.titleMedium : theme.textTheme.bodyMedium)
                                                  ?.copyWith(fontFeatures: tabularFigures),
                                            ),
                                          ],
                                        ),
                                      ),
                                    Text(takaInWords(b.net), style: theme.textTheme.bodySmall),
                                  ]),
                                  ElevatedButton(
                                    onPressed: _saving ? null : _save,
                                    child: Text(_saving ? 'Saving…' : _old == null ? 'Create bill' : 'Update bill'),
                                  ),
                                  const SizedBox(height: AppSpacing.xl),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (sidePreview) ...[
                      const VerticalDivider(width: 1),
                      Expanded(
                        flex: 9,
                        child: LivePdfPreview(
                          snapshot: () => _draft().toPayload(),
                          build: () => context.read<BillsRepository>().billPdf(_draft(), settings: _settings),
                        ),
                      ),
                    ],
                  ],
                ),
    );
  }

  Widget _field(
    TextEditingController c,
    String label, {
    int lines = 1,
    String? hint,
    bool number = false,
    bool enabled = true,
  }) =>
      Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
        child: TextField(
          controller: c,
          enabled: enabled,
          minLines: lines,
          maxLines: lines == 1 ? 1 : lines + 4,
          onChanged: (_) => setState(() {}),
          keyboardType: number ? amountKeyboard : null,
          inputFormatters: [if (number) const AmountInput()],
          decoration: InputDecoration(labelText: label, hintText: hint),
        ),
      );
}

class _Section extends StatelessWidget {
  const _Section(this.title, this.children);
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.md),
        child: DesignFormSection(title: title, children: children),
      );
}

/// Two fields side by side on wide screens, stacked on phones.
class _Pair extends StatelessWidget {
  const _Pair(this.a, this.b);
  final Widget a, b;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (_, box) => box.maxWidth < 520
            ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [a, b])
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [Expanded(child: a), const SizedBox(width: AppSpacing.sm), Expanded(child: b)],
              ),
      );
}

class _LineRow extends StatelessWidget {
  const _LineRow({super.key, required this.line, required this.number, required this.onChanged, this.onRemove});
  final _Line line;
  final int number;
  final VoidCallback onChanged;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final l = line;
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall;
    final nothingLeft = l.left != null && l.left! <= 0;
    final made = [
      if ((l.brand ?? '').isNotEmpty) 'Manufacturer: ${l.brand}',
      if ((l.model ?? '').isNotEmpty) 'Model: ${l.model}',
      if ((l.origin ?? '').isNotEmpty) 'Origin: ${l.origin}',
    ].join('  ·  ');
    Widget f(TextEditingController c, String label, {bool number = false, String? helper}) => TextField(
          controller: c,
          enabled: l.include,
          onChanged: (_) => onChanged(),
          keyboardType: number ? amountKeyboard : null,
          inputFormatters: [
            if (number) label == 'Qty' ? FilteringTextInputFormatter.digitsOnly : const AmountInput(),
          ],
          decoration: InputDecoration(labelText: label, helperText: helper, helperMaxLines: 2, isDense: true),
        );

    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        border: Border.all(color: DesignLook.hairline),
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (l.challan != null)
                Checkbox(
                  value: l.include,
                  onChanged: nothingLeft
                      ? null
                      : (v) {
                          l.include = v ?? false;
                          onChanged();
                        },
                ),
              Expanded(
                child: Text(
                  [
                    l.challan == null ? 'Extra line' : '${l.challan!.challanNo}',
                    if (l.src != null) 'delivered ${count(l.src!.qty)} ${l.src!.unit}',
                    if (l.left != null) nothingLeft ? 'all billed' : '${count(l.left!)} left',
                  ].join(' · '),
                  style: muted,
                ),
              ),
              FilterChip(
                label: const Text('AIT'),
                tooltip: 'Deduct AIT/AT on this line',
                selected: l.ait,
                onSelected: l.include
                    ? (v) {
                        l.ait = v;
                        onChanged();
                      }
                    : null,
              ),
              if (onRemove != null)
                IconButton(tooltip: 'Remove line', icon: const Icon(Icons.close_rounded), onPressed: onRemove),
            ],
          ),
          if (l.include) ...[
            f(l.desc, 'Description'),
            const SizedBox(height: AppSpacing.sm),
            f(l.details, 'More lines (printed under it)', helper: made.isEmpty ? null : made),
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                Expanded(flex: 2, child: f(l.qty, 'Qty', number: true)),
                const SizedBox(width: AppSpacing.sm),
                SizedBox(width: 80, child: f(l.unit, 'Unit')),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  flex: 3,
                  child: f(
                    l.price,
                    'Unit price (Tk)',
                    number: true,
                    helper: l.suggested == null
                        ? null
                        : 'Last: ${taka(l.suggested!.unitPrice)} on ${l.suggested!.billNo}'
                            '${l.challan != null && l.suggested!.clientName != l.challan!.clientName ? ' (other customer)' : ''}',
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            // Own line: beside the fields it squeezed them to nothing on phones.
            Text('Tk ${taka(l.item.amount)}', textAlign: TextAlign.right,
                style: theme.textTheme.titleSmall?.copyWith(fontFeatures: tabularFigures),),
          ],
        ],
      ),
    );
  }
}
