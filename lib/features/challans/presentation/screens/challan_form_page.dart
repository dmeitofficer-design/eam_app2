// lib/features/challans/presentation/screens/challan_form_page.dart
//
// New / edit delivery challan. Pops with the saved challan's id.
// Items pick from the Machine Library; a brand + model that isn't there is
// offered to the library on save, and a warranty can be kept as the model's
// default for next time.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/error_formatter.dart';
import '../../../../core/utils/feedback.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../../../config/data/repositories/config_repository.dart';
import '../../../config/presentation/bloc/config_bloc.dart';
import '../../../config/presentation/widgets/library_field.dart';
import '../../data/models/delivery_challan.dart';
import '../../data/repositories/challans_repository.dart';
import '../widgets/challan_preview.dart';

const _units = ['Pcs', 'Set', 'Nos', 'Unit', 'Box', 'Pair', 'Roll'];
const _warranties = [0, 3, 6, 12, 18, 24, 30, 36, 60];

class ChallanFormPage extends StatelessWidget {
  const ChallanFormPage({super.key, this.existing});

  /// Set when editing.
  final DeliveryChallan? existing;

  @override
  Widget build(BuildContext context) => BlocProvider(
        create: (_) => ConfigBloc(repository: context.read<ConfigRepository>())..add(ConfigLoadRequested()),
        child: _Form(existing: existing),
      );
}

class _ItemRow {
  _ItemRow([ChallanItem? i])
      : description = TextEditingController(text: i?.description ?? ''),
        brand = i?.brand ?? '',
        model = i?.model ?? '',
        origin = TextEditingController(text: i?.origin ?? ''),
        serials = TextEditingController(text: i?.serials.join('\n') ?? ''),
        qty = TextEditingController(text: '${i?.qty ?? 1}'),
        remarks = TextEditingController(text: i?.remarks ?? ''),
        unit = i?.unit ?? 'Pcs',
        warranty = i?.warrantyMonths ?? 0;

  final TextEditingController description, origin, serials, qty, remarks;
  String brand, model, unit;
  int warranty;
  bool keepWarranty = false;

  int get qtyValue => int.tryParse(qty.text.trim()) ?? 0;
  List<String> get serialList => [for (final s in serials.text.split(RegExp(r'[\n,]'))) if (s.trim().isNotEmpty) s.trim()];

  ChallanItem toItem() => ChallanItem(
        description: description.text,
        brand: brand,
        model: model,
        origin: origin.text,
        serials: serialList,
        qty: qtyValue,
        unit: unit,
        warrantyMonths: warranty > 0 ? warranty : null,
        remarks: remarks.text,
      );

  void dispose() {
    for (final c in [description, origin, serials, qty, remarks]) {
      c.dispose();
    }
  }
}

class _RefRow {
  _RefRow([ChallanRef? r])
      : label = TextEditingController(text: r?.label ?? ''),
        number = TextEditingController(text: r?.number ?? ''),
        date = r?.date;
  final TextEditingController label, number;
  DateTime? date;
  void dispose() {
    label.dispose();
    number.dispose();
  }
}

class _Form extends StatefulWidget {
  const _Form({this.existing});
  final DeliveryChallan? existing;

  @override
  State<_Form> createState() => _FormState();
}

class _FormState extends State<_Form> {
  late final DeliveryChallan? _e = widget.existing;
  late final _fileNo = TextEditingController(text: _e?.fileNo);
  late final _client = TextEditingController(text: _e?.clientName);
  late final _clientAddress = TextEditingController(text: _e?.clientAddress);
  late final _toDept = TextEditingController(text: _e?.toDept);
  late final _deliverTo = TextEditingController();
  late final _deliveryAddress = TextEditingController(text: _e?.deliveryAddress);
  late final _contactName = TextEditingController(text: _e?.contactName);
  late final _contactPhone = TextEditingController(text: _e?.contactPhone);
  late final _subject = TextEditingController(text: _e?.subject);
  late final _quotationNo = TextEditingController(text: _e?.quotationNo);
  late final _workOrderNo = TextEditingController(text: _e?.workOrderNo);
  late final _deliveryOrderNo = TextEditingController(text: _e?.deliveryOrderNo);
  late final _note = TextEditingController(text: _e?.note);
  late DateTime _date = _e?.date ?? DateTime.now();
  late DateTime? _quotationDate = _e?.quotationDate;
  late DateTime? _workOrderDate = _e?.workOrderDate;
  late DateTime? _deliveryOrderDate = _e?.deliveryOrderDate;
  late String? _clientId = _e?.clientId;
  late String? _deliverClientId = _e?.deliverClientId;
  late final List<_ItemRow> _items = [for (final i in _e?.items ?? const <ChallanItem>[]) _ItemRow(i)];
  late final List<_RefRow> _refs = [for (final r in _e?.extraRefs ?? const <ChallanRef>[]) _RefRow(r)];

  final _clientFocus = FocusNode();
  final _deliverFocus = FocusNode();
  List<ClientOption> _clients = const [];
  bool _saving = false;
  String? _formError;

  @override
  void initState() {
    super.initState();
    if (_items.isEmpty) _items.add(_ItemRow());
    unawaited(_loadClients());
  }

  Future<void> _loadClients() async {
    try {
      final list = await context.read<ChallansRepository>().getClientOptions();
      if (!mounted) return;
      setState(() {
        _clients = list;
        final site = list.where((c) => c.id == _deliverClientId).firstOrNull;
        if (site != null) _deliverTo.text = site.name;
      });
    } catch (_) {
      // Only suggestions; typing still works.
    }
  }

  @override
  void dispose() {
    for (final c in [
      _fileNo, _client, _clientAddress, _toDept, _deliverTo, _deliveryAddress, _contactName, _contactPhone,
      _subject, _quotationNo, _workOrderNo, _deliveryOrderNo, _note,
    ]) {
      c.dispose();
    }
    _clientFocus.dispose();
    _deliverFocus.dispose();
    for (final i in _items) {
      i.dispose();
    }
    for (final r in _refs) {
      r.dispose();
    }
    super.dispose();
  }

  Future<DateTime?> _pick(DateTime? initial) => showDatePicker(
        context: context,
        initialDate: initial ?? DateTime.now(),
        firstDate: DateTime(2000),
        lastDate: DateTime.now().add(const Duration(days: 365)),
      );

  void _pickClient(ClientOption c) {
    HapticFeedback.selectionClick();
    setState(() {
      _clientId = c.id;
      _client.text = c.name;
      _clientAddress.text = c.address;
      if (_contactName.text.trim().isEmpty) _contactName.text = c.contactName ?? '';
      if (_contactPhone.text.trim().isEmpty) _contactPhone.text = c.contactPhone ?? '';
      if (_deliveryAddress.text.trim().isEmpty) {
        _deliveryAddress.text = '${c.name}, ${c.address}';
        _deliverClientId = c.id;
      }
    });
  }

  String? _validate() {
    if (_client.text.trim().isEmpty) return 'Enter the customer.';
    if (_clientAddress.text.trim().isEmpty) return 'Enter the customer address.';
    if (_deliveryAddress.text.trim().isEmpty) return 'Enter the final destination.';
    final filled = _items.where((i) => i.description.text.trim().isNotEmpty).toList();
    if (filled.isEmpty) return 'Add at least one item.';
    for (final (n, i) in filled.indexed) {
      if (i.qtyValue < 1) return 'Item ${n + 1}: quantity must be 1 or more.';
    }
    return null;
  }

  /// The challan as typed right now.
  DeliveryChallan _draft() {
    final auth = context.read<AuthBloc>().state;
    return DeliveryChallan(
      challanNo: _e?.challanNo,
      createdByName: _e == null && auth is AuthAuthenticated ? auth.profile.displayName : _e?.createdByName,
      fileNo: _fileNo.text,
      date: _date,
      clientId: _clientId,
      clientName: _client.text,
      clientAddress: _clientAddress.text,
      toDept: _toDept.text,
      deliverClientId: _deliverClientId,
      deliveryAddress: _deliveryAddress.text,
      contactName: _contactName.text,
      contactPhone: _contactPhone.text,
      subject: _subject.text,
      quotationNo: _quotationNo.text,
      quotationDate: _quotationDate,
      workOrderNo: _workOrderNo.text,
      workOrderDate: _workOrderDate,
      deliveryOrderNo: _deliveryOrderNo.text,
      deliveryOrderDate: _deliveryOrderDate,
      extraRefs: [for (final r in _refs) ChallanRef(label: r.label.text, number: r.number.text, date: r.date)],
      note: _note.text,
      items: [for (final i in _items) if (i.description.text.trim().isNotEmpty) i.toItem()],
    );
  }

  void _openPreview() {
    FocusScope.of(context).unfocus();
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ChallanPreviewPage(draft: _draft())));
  }

  Future<void> _save() async {
    final error = _validate();
    setState(() => _formError = error);
    if (error != null) {
      unawaited(HapticFeedback.mediumImpact());
      return;
    }
    final rows = [for (final i in _items) if (i.description.text.trim().isNotEmpty) i];
    final known = {for (final m in context.read<ConfigBloc>().state.models) m.value.toLowerCase()};
    final unknown = {
      for (final r in rows)
        if (r.brand.trim().isNotEmpty && r.model.trim().isNotEmpty && !known.contains(r.model.trim().toLowerCase()))
          r.model.trim(): r.brand.trim(),
    };
    final addToLibrary = unknown.isEmpty ? false : await _askAddToLibrary(unknown);
    if (addToLibrary == null || !mounted) return;

    final challan = _draft();

    setState(() => _saving = true);
    final repo = context.read<ChallansRepository>();
    try {
      final id = await repo.save(_e?.id, challan);
      // The challan is saved; library extras must not undo that.
      try {
        if (addToLibrary) {
          for (final MapEntry(key: model, value: brand) in unknown.entries) {
            await repo.addLibraryModel(brand: brand, model: model);
          }
        }
        for (final r in rows) {
          if (r.keepWarranty && r.model.trim().isNotEmpty) await repo.setModelWarranty(r.model.trim(), r.warranty);
        }
      } catch (e) {
        if (mounted) AppFeedback.warning(context, 'Saved, but the Machine Library was not updated: ${ErrorFormatter.format(e)}');
      }
      if (!mounted) return;
      unawaited(HapticFeedback.lightImpact());
      final auth = context.read<AuthBloc>().state;
      final waits = auth is AuthAuthenticated && auth.profile.challanNeedsApproval;
      AppFeedback.success(context, waits ? 'Saved. It waits for a manager or admin to approve.' : 'Challan saved.');
      Navigator.of(context).pop(id);
    } catch (e) {
      if (!mounted) return;
      unawaited(HapticFeedback.mediumImpact());
      setState(() => _formError = ErrorFormatter.format(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// null = cancelled, true = add them, false = save without adding.
  Future<bool?> _askAddToLibrary(Map<String, String> unknown) => showModalBottomSheet<bool>(
        context: context,
        backgroundColor: AppColors.surface1,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl))),
        builder: (c) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Add to the Machine Library?', style: Theme.of(c).textTheme.titleMedium),
                const SizedBox(height: AppSpacing.sm),
                const Text('These models aren\'t in the library yet. Add them so they can be picked next time:'),
                const SizedBox(height: AppSpacing.xs),
                for (final MapEntry(key: model, value: brand) in unknown.entries)
                  Text('•  $brand $model', style: Theme.of(c).textTheme.titleSmall),
                const SizedBox(height: AppSpacing.md),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(onPressed: () => Navigator.pop(c, false), child: const Text('Just save')),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: ElevatedButton(onPressed: () => Navigator.pop(c, true), child: const Text('Add and save')),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );

  Widget _dateField(String label, DateTime? value, ValueChanged<DateTime?> onChanged, {bool required = false}) =>
      InkWell(
        onTap: () async {
          final d = await _pick(value);
          if (d != null) setState(() => onChanged(d));
        },
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: required ? '$label *' : label,
            suffixIcon: value == null || required
                ? const Icon(Icons.calendar_today_rounded, size: 18)
                : IconButton(
                    tooltip: 'Clear date',
                    icon: const Icon(Icons.close_rounded, size: 18),
                    onPressed: () => setState(() => onChanged(null)),
                  ),
          ),
          child: Text(value == null ? '' : DateFormat('d MMM yyyy').format(value)),
        ),
      );

  Widget _numberAndDate(TextEditingController no, String label, DateTime? date, ValueChanged<DateTime?> onDate) => Row(
        children: [
          Expanded(flex: 3, child: TextField(controller: no, decoration: InputDecoration(labelText: label))),
          const SizedBox(width: AppSpacing.sm),
          Expanded(flex: 2, child: _dateField('Date', date, onDate)),
        ],
      );

  Widget _clientField({
    required TextEditingController controller,
    required FocusNode focus,
    required String label,
    required ValueChanged<ClientOption> onPicked,
    required ValueChanged<String> onTyped,
    String? helper,
  }) =>
      LayoutBuilder(
        builder: (context, box) => RawAutocomplete<ClientOption>(
          textEditingController: controller,
          focusNode: focus,
          displayStringForOption: (c) => c.name,
          optionsBuilder: (v) {
            final q = v.text.trim().toLowerCase();
            if (q.isEmpty) return const [];
            return _clients.where((c) => c.name.toLowerCase().contains(q)).take(30);
          },
          onSelected: onPicked,
          fieldViewBuilder: (context, ctrl, focus, _) => TextField(
            controller: ctrl,
            focusNode: focus,
            onChanged: onTyped,
            decoration: InputDecoration(labelText: label, helperText: helper, helperMaxLines: 2),
          ),
          optionsViewBuilder: (context, onSelected, options) => Align(
            alignment: Alignment.topLeft,
            child: Material(
              elevation: 4,
              borderRadius: AppRadius.card,
              color: AppColors.surface2,
              clipBehavior: Clip.antiAlias,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: 280, maxWidth: box.maxWidth),
                child: ListView(
                  shrinkWrap: true,
                  padding: EdgeInsets.zero,
                  children: [
                    for (final c in options)
                      ListTile(
                        dense: true,
                        leading: const Icon(Icons.local_hospital_rounded, size: 18),
                        title: Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text(c.address, maxLines: 1, overflow: TextOverflow.ellipsis),
                        onTap: () => onSelected(c),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDesktop = MediaQuery.of(context).size.width >= 900;
    // Room for the form and the preview side by side.
    final sidePreview = MediaQuery.of(context).size.width >= 1100;
    final config = context.watch<ConfigBloc>().state;
    final newClient = _clientId == null && _client.text.trim().isNotEmpty;
    const gap = SizedBox(height: AppSpacing.sm);

    return Scaffold(
      backgroundColor: AppColors.surface0,
      appBar: AppBar(
        title: Text(_e == null ? 'New challan' : 'Edit ${_e.challanNo}'),
        actions: [
          if (!sidePreview)
            TextButton.icon(
              onPressed: _openPreview,
              icon: const Icon(Icons.visibility_rounded, size: 18),
              label: const Text('Preview'),
            ),
        ],
      ),
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            flex: 11,
            child: SingleChildScrollView(
              padding: EdgeInsets.all(isDesktop ? 32 : 16),
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: isDesktop ? 860 : double.infinity),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _Section(title: 'CHALLAN', children: [
                        Row(
                          children: [
                            Expanded(
                              child: InputDecorator(
                                decoration: const InputDecoration(labelText: 'Challan no'),
                                child: Text(_e?.challanNo ?? 'Given on save (CN…)',
                                    style: TextStyle(color: _e == null ? AppColors.textTertiary : null),),
                              ),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(child: _dateField('Date', _date, (d) => _date = d ?? _date, required: true)),
                          ],
                        ),
                        gap,
                        TextField(controller: _fileNo, decoration: const InputDecoration(labelText: 'File no (physical file)')),
                      ],),
                      gap,
                      _Section(title: 'CUSTOMER', children: [
                        _clientField(
                          controller: _client,
                          focus: _clientFocus,
                          label: 'Customer name *',
                          helper: newClient ? 'Not in the client list: it will be added as a pending client.' : null,
                          onPicked: _pickClient,
                          onTyped: (_) => setState(() => _clientId = null),
                        ),
                        gap,
                        TextField(
                          controller: _clientAddress,
                          minLines: 1,
                          maxLines: 3,
                          decoration: const InputDecoration(labelText: 'Address *'),
                        ),
                        gap,
                        TextField(controller: _toDept, decoration: const InputDecoration(labelText: 'Department (e.g. Procurement Dept)')),
                        gap,
                        Row(
                          children: [
                            Expanded(child: TextField(controller: _contactName, decoration: const InputDecoration(labelText: 'Contact person'))),
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(
                              child: TextField(
                                controller: _contactPhone,
                                keyboardType: TextInputType.phone,
                                decoration: const InputDecoration(labelText: 'Mobile'),
                              ),
                            ),
                          ],
                        ),
                      ],),
                      gap,
                      _Section(
                        title: 'FINAL DESTINATION',
                        trailing: TextButton(
                          onPressed: () => setState(() {
                            _deliverClientId = _clientId;
                            _deliverTo.text = '';
                            _deliveryAddress.text = [_client.text.trim(), _clientAddress.text.trim()]
                                .where((s) => s.isNotEmpty)
                                .join(', ');
                          }),
                          child: const Text('Same as customer'),
                        ),
                        children: [
                          _clientField(
                            controller: _deliverTo,
                            focus: _deliverFocus,
                            label: 'Another client / site (optional)',
                            helper: 'For a group\'s other hospital. Or just type the address below.',
                            onPicked: (c) => setState(() {
                              _deliverClientId = c.id;
                              _deliveryAddress.text = '${c.name}, ${c.address}';
                            }),
                            onTyped: (_) => setState(() => _deliverClientId = null),
                          ),
                          gap,
                          TextField(
                            controller: _deliveryAddress,
                            minLines: 1,
                            maxLines: 3,
                            decoration: const InputDecoration(labelText: 'Delivery address *'),
                          ),
                        ],
                      ),
                      gap,
                      _Section(title: 'REFERENCES', children: [
                        _numberAndDate(_quotationNo, 'Quotation no', _quotationDate, (d) => _quotationDate = d),
                        gap,
                        _numberAndDate(_workOrderNo, 'Work order / PO no', _workOrderDate, (d) => _workOrderDate = d),
                        gap,
                        _numberAndDate(_deliveryOrderNo, 'Delivery order no', _deliveryOrderDate, (d) => _deliveryOrderDate = d),
                        for (final (n, r) in _refs.indexed) ...[
                          gap,
                          Row(
                            children: [
                              Expanded(
                                flex: 2,
                                child: TextField(controller: r.label, decoration: const InputDecoration(labelText: 'Label (e.g. Indent No)')),
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              Expanded(flex: 2, child: TextField(controller: r.number, decoration: const InputDecoration(labelText: 'Number'))),
                              const SizedBox(width: AppSpacing.sm),
                              Expanded(flex: 2, child: _dateField('Date', r.date, (d) => r.date = d)),
                              IconButton(
                                tooltip: 'Remove',
                                icon: const Icon(Icons.close_rounded, size: 18),
                                onPressed: () => setState(() => _refs.removeAt(n).dispose()),
                              ),
                            ],
                          ),
                        ],
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            onPressed: () => setState(() => _refs.add(_RefRow())),
                            icon: const Icon(Icons.add_rounded, size: 18),
                            label: const Text('Add reference (indent, BIN…)'),
                          ),
                        ),
                        TextField(controller: _subject, decoration: const InputDecoration(labelText: 'Subject')),
                      ],),
                      gap,
                      for (final (n, row) in _items.indexed) ...[
                        _ItemEditor(
                          index: n,
                          row: row,
                          config: config,
                          onChanged: () => setState(() {}),
                          onRemove: _items.length == 1 ? null : () => setState(() => _items.removeAt(n).dispose()),
                        ),
                        gap,
                      ],
                      OutlinedButton.icon(
                        onPressed: () => setState(() => _items.add(_ItemRow())),
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('Add item'),
                        style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44), shape: const StadiumBorder()),
                      ),
                      gap,
                      _Section(title: 'NOTE', children: [
                        TextField(controller: _note, minLines: 1, maxLines: 4, decoration: const InputDecoration(labelText: 'Note')),
                      ],),
                      if (_formError != null) ...[
                        gap,
                        Text(_formError!, style: theme.textTheme.bodySmall?.copyWith(color: AppColors.error)),
                      ],
                      const SizedBox(height: AppSpacing.md),
                      ElevatedButton.icon(
                        onPressed: _saving ? null : _save,
                        icon: _saving
                            ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.check_rounded, size: 18),
                        label: const Text('Save challan'),
                        style: ElevatedButton.styleFrom(minimumSize: const Size(0, 52), shape: const StadiumBorder()),
                      ),
                      const SizedBox(height: AppSpacing.xl),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (sidePreview) ...[
            const VerticalDivider(width: 1),
            Expanded(flex: 9, child: ChallanPreview(draft: _draft)),
          ],
        ],
      ),
    );
  }
}

class _ItemEditor extends StatelessWidget {
  const _ItemEditor({required this.index, required this.row, required this.config, required this.onChanged, this.onRemove});

  final int index;
  final _ItemRow row;
  final ConfigState config;
  final VoidCallback onChanged;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final serials = row.serialList.length;
    final mismatch = serials > 0 && serials != row.qtyValue;
    final warranties = {..._warranties, row.warranty}.toList()..sort();
    const gap = SizedBox(height: AppSpacing.sm);

    return _Section(
      title: 'ITEM ${index + 1}',
      trailing: onRemove == null
          ? null
          : IconButton(
              tooltip: 'Remove item',
              icon: const Icon(Icons.delete_outline_rounded, color: AppColors.error, size: 20),
              onPressed: onRemove,
            ),
      children: [
        LibraryField(
          value: row.model,
          hint: 'Model (from the Machine Library, or type a new one)',
          prefixIcon: Icons.precision_manufacturing_outlined,
          options: (q) => config.modelOptions(q, brand: row.brand),
          onChanged: (v) {
            row.model = v;
            onChanged();
          },
          onPicked: (o) {
            row.brand = o.brand ?? row.brand;
            if (row.description.text.trim().isEmpty) row.description.text = o.genre ?? '';
            final m = config.models.where((m) => m.value == o.model).firstOrNull;
            if (m?.defaultWarrantyMonths != null) row.warranty = m!.defaultWarrantyMonths!;
            onChanged();
          },
        ),
        gap,
        Row(
          children: [
            Expanded(
              child: LibraryField(
                value: row.brand,
                hint: 'Brand',
                options: (q) => config.brandOptions(q),
                onChanged: (v) {
                  row.brand = v;
                  onChanged();
                },
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(child: TextField(controller: row.origin, decoration: const InputDecoration(labelText: 'Origin'))),
          ],
        ),
        gap,
        TextField(
          controller: row.description,
          minLines: 1,
          maxLines: 3,
          decoration: const InputDecoration(labelText: 'Description * (e.g. 500mA X-Ray Machine)'),
        ),
        gap,
        Row(
          children: [
            SizedBox(
              width: 80,
              child: TextField(
                controller: row.qty,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onChanged: (_) => onChanged(),
                decoration: const InputDecoration(labelText: 'Qty *'),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: _units.contains(row.unit) ? row.unit : null,
                decoration: const InputDecoration(labelText: 'Unit'),
                items: [for (final u in _units) DropdownMenuItem(value: u, child: Text(u))],
                onChanged: (v) {
                  row.unit = v ?? 'Pcs';
                  onChanged();
                },
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              flex: 2,
              child: DropdownButtonFormField<int>(
                key: ValueKey('w${row.warranty}'),
                isExpanded: true,
                initialValue: row.warranty,
                decoration: const InputDecoration(labelText: 'Warranty'),
                items: [
                  for (final w in warranties) DropdownMenuItem(value: w, child: Text(w == 0 ? 'None' : warrantyText(w))),
                ],
                onChanged: (v) {
                  row.warranty = v ?? 0;
                  onChanged();
                },
              ),
            ),
          ],
        ),
        if (row.model.trim().isNotEmpty)
          Material(
            type: MaterialType.transparency,
            child: CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              controlAffinity: ListTileControlAffinity.leading,
              value: row.keepWarranty,
              onChanged: (v) {
                row.keepWarranty = v ?? false;
                onChanged();
              },
              title: Text('Use this warranty for ${row.model.trim()} next time', style: theme.textTheme.bodySmall),
            ),
          ),
        gap,
        TextField(
          controller: row.serials,
          minLines: 1,
          maxLines: 6,
          onChanged: (_) => onChanged(),
          style: theme.textTheme.bodyMedium?.copyWith(fontFamily: 'monospace'),
          decoration: InputDecoration(
            labelText: 'Serial numbers (one per line)',
            errorText: mismatch ? '$serials serials but qty is ${row.qtyValue}' : null,
          ),
        ),
        gap,
        TextField(controller: row.remarks, decoration: const InputDecoration(labelText: 'Remarks')),
      ],
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children, this.trailing});
  final String title;
  final List<Widget> children;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Container(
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
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context)
                        .textTheme
                        .labelSmall
                        ?.copyWith(letterSpacing: 1.5, color: AppColors.textTertiary),
                  ),
                ),
                if (trailing != null) trailing!,
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            ...children,
          ],
        ),
      );
}
