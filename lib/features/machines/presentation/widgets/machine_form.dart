// lib/features/machines/presentation/widgets/machine_form.dart
//
// The machine part of a form, shared by the Add / Edit machine page and by
// Add client, which can add the first machine along with the client.

import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/design_type.dart';
import '../../../../shared/widgets/date_field.dart';
import '../../../../shared/widgets/design_kit.dart';
import '../../../bills/data/models/bill.dart' show billDate;
import '../../../config/presentation/bloc/config_bloc.dart';
import '../../../config/presentation/widgets/library_field.dart';
import '../../../engineers/presentation/bloc/engineers_bloc.dart';
import '../../data/models/engineer.dart';
import '../../data/models/installed_machine.dart';
import '../../data/models/machine_part.dart';
import '../../data/repositories/machines_repository.dart';

typedef TextPair = (TextEditingController, TextEditingController);

/// Everything typed or picked for one machine.
class MachineFormData {
  MachineFormData([this.old]) {
    final m = old;
    if (m == null) return;
    engineerIds.addAll([for (final e in m.engineers) e.id]);
    parts.addAll([for (final p in m.parts) pair(p.partName, p.serialNumber)]);
    ips.addAll([for (final ip in m.assignedIps) text(ip)]);
    extras.addAll([for (final e in m.customMetadata.entries) pair(machineDetailNames[e.key] ?? e.key, e.value)]);
  }

  /// The machine being edited.
  final InstalledMachine? old;

  final _all = <TextEditingController>[];
  TextEditingController text([String? value]) {
    final c = TextEditingController(text: value);
    _all.add(c);
    return c;
  }

  TextPair pair([String? a, String? b]) => (text(a), text(b));

  void dispose() {
    for (final c in _all) {
      c.dispose();
    }
  }

  late String type = old?.machineType.label ?? '';
  late String brand = old?.brand ?? '';
  late final model = text(old?.model);
  late final serial = text(old?.serialNumber);
  final engineerIds = <String>[];
  late DateTime installed = old?.installationDate ?? DateTime.now();
  late int warrantyMonths = old?.warrantyPeriod ?? 12;

  late final printerAe = text(old?.printerAe);
  late final printerIp1 = text(old?.printerIp1);
  late final printerIp2 = text(old?.printerIp2);
  late final printerPort = text(old?.printerPort);
  late final printerPcVersion = text(old?.printerPcVersion);
  late final printerMbVersion = text(old?.printerMbVersion);
  late final printerImagerVersion = text(old?.printerImagerVersion);

  late final xrayConsole = text(old?.xrayConsoleSl);
  late final xrayTube = text(old?.xrayTubeSl);
  late final xrayGenerator = text(old?.xrayGeneratorSl);

  late final fpdAcqId = text(old?.fpdAcqId);
  late final fpdSoftware = text(old?.fpdSoftware);
  late final fpdVersion = text(old?.fpdVersion);
  late final fpdModule = text(old?.fpdModule);
  late final fpdLicense = text(old?.fpdLicense);
  late String fpdLicenseType = old?.fpdLicenseType ?? 'Hardware/Dongle Key';
  late final fpdDongleSerial = text(old?.fpdDongleSerial);

  late bool hasPc =
      [old?.pcCpu, old?.pcRam, old?.pcStorage, old?.pcOs, old?.pcMobo, old?.pcLanPorts].any((v) => v != null);
  late final pcCpu = text(old?.pcCpu);
  late final pcRam = text(old?.pcRam);
  late final pcStorage = text(old?.pcStorage);
  late final pcOs = text(old?.pcOs);
  late final pcMobo = text(old?.pcMobo);
  late int pcLanPorts = old?.pcLanPorts ?? 1;

  final ips = <TextEditingController>[];
  final extras = <TextPair>[];
  final parts = <TextPair>[];
  ({String name, Uint8List bytes})? invoice;

  InstalledMachine toMachine(String hospitalId) {
    final kind = MachineType.fromString(type);
    String? of(TextEditingController c, {bool when = true}) {
      final v = c.text.trim();
      return when && v.isNotEmpty ? v : null;
    }

    final printer = kind == MachineType.printer, xray = kind == MachineType.xRay, fpd = kind == MachineType.fpd;
    return InstalledMachine(
      id: old?.id ?? '',
      hospitalId: hospitalId,
      machineType: kind,
      brand: brand.trim(),
      model: model.text.trim(),
      serialNumber: of(serial),
      installationEngineerId: engineerIds.firstOrNull,
      installationDate: installed,
      warrantyPeriod: warrantyMonths,
      invoiceUrl: old?.invoiceUrl,
      notes: old?.notes,
      createdAt: old?.createdAt ?? DateTime.now(),
      assignedIps: ips.map(of).nonNulls.toList(),
      pcCpu: of(pcCpu, when: hasPc),
      pcRam: of(pcRam, when: hasPc),
      pcStorage: of(pcStorage, when: hasPc),
      pcOs: of(pcOs, when: hasPc),
      pcMobo: of(pcMobo, when: hasPc),
      pcLanPorts: hasPc ? pcLanPorts : null,
      printerAe: of(printerAe, when: printer),
      printerIp1: of(printerIp1, when: printer),
      printerIp2: of(printerIp2, when: printer),
      printerPort: of(printerPort, when: printer),
      printerPcVersion: of(printerPcVersion, when: printer),
      printerMbVersion: of(printerMbVersion, when: printer),
      printerImagerVersion: of(printerImagerVersion, when: printer),
      xrayConsoleSl: of(xrayConsole, when: xray),
      xrayTubeSl: of(xrayTube, when: xray),
      xrayGeneratorSl: of(xrayGenerator, when: xray),
      fpdAcqId: of(fpdAcqId, when: fpd),
      fpdSoftware: of(fpdSoftware, when: fpd),
      fpdVersion: of(fpdVersion, when: fpd),
      fpdModule: of(fpdModule, when: fpd),
      fpdLicense: of(fpdLicense, when: fpd),
      fpdLicenseType: fpd ? fpdLicenseType : null,
      fpdDongleSerial: of(fpdDongleSerial, when: fpd),
      customMetadata: {
        for (final (k, v) in extras)
          if (of(k) != null && of(v) != null) of(k)!: of(v)!,
      },
    );
  }

  /// Saves the machine with its parts, engineers and invoice.
  Future<void> save(MachinesRepository repo, String hospitalId) async {
    final machine = toMachine(hospitalId);
    final list = [
      for (final (name, serial) in parts)
        if (name.text.trim().isNotEmpty)
          MachinePart.draft(partName: name.text.trim(), serialNumber: serial.text.trim()),
    ];
    final saved = old == null
        ? await repo.createMachineWithParts(machine, list, engineerIds)
        : await repo.updateMachineWithParts(machine, list, engineerIds);
    final pdf = invoice;
    if (pdf == null) return;
    final path = await repo.uploadInvoice(machineId: saved.id, fileBytes: pdf.bytes, fileName: pdf.name);
    await repo.updateMachineWithParts(saved.copyWith(invoiceUrl: path), saved.parts, engineerIds);
  }
}

/// The sections of the machine form, from the machine itself to its invoice.
class MachineFormSections extends StatelessWidget {
  const MachineFormSections({
    super.key,
    required this.data,
    required this.onChanged,
    this.genre = '',
    this.onGenre,
    this.on,
    this.onToggle,
    this.network = true,
  });

  final MachineFormData data;

  /// Something in [data] changed; rebuild.
  final VoidCallback onChanged;

  /// Narrows brands and models; a picked model fills it when empty.
  final String genre;
  final ValueChanged<String>? onGenre;

  /// Set where the machine is optional: a switch, and nothing below it when off.
  final bool? on;
  final ValueChanged<bool>? onToggle;

  /// IP addresses and other details; Add client leaves them for later.
  final bool network;

  void _set(VoidCallback change) {
    change();
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final d = data;
    final open = on ?? true;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FormSection(
          on == null ? 'Machine' : 'Installed machine',
          on: on,
          onToggle: onToggle,
          children: [BlocBuilder<ConfigBloc, ConfigState>(builder: _machine)],
        ),
        if (open) ...[
          if (d.type.isNotEmpty) ..._typeSection(MachineType.fromString(d.type)),
          FormSection(
            'Workstation PC',
            on: d.hasPc,
            onToggle: (v) => _set(() => d.hasPc = v),
            children: [
              FieldPair(_text(d.pcCpu, 'CPU', 'Core i7'), _text(d.pcRam, 'RAM', '16GB')),
              FieldPair(_text(d.pcStorage, 'Storage', '512GB SSD'), _text(d.pcOs, 'Operating system', 'Windows 11 Pro')),
              FieldPair(
                _text(d.pcMobo, 'Motherboard', 'Asus Prime H610'),
                _Pick('LAN ports', '${d.pcLanPorts}', const ['1', '2', '3', '4'],
                    (v) => _set(() => d.pcLanPorts = int.parse(v))),
              ),
            ],
          ),
          if (network) ...[
            FormSection('IP addresses', children: [
              for (final ip in d.ips)
                RemovableRow(
                  key: ObjectKey(ip),
                  tooltip: 'Remove IP address',
                  onRemove: () => _set(() => d.ips.remove(ip)),
                  child: TextFormField(
                    controller: ip,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'IP address'),
                    validator: _ipError,
                  ),
                ),
              _AddRow('Add an IP address', () => _set(() => d.ips.add(d.text(defaultMachineIp)))),
            ]),
            FormSection('Other details', children: [
              for (final row in d.extras)
                RemovableRow(
                  key: ObjectKey(row),
                  tooltip: 'Remove detail',
                  onRemove: () => _set(() => d.extras.remove(row)),
                  child: FieldPair(_text(row.$1, 'Name', 'KV max'), _text(row.$2, 'Value', '150')),
                ),
              _AddRow('Add a detail', () => _set(() => d.extras.add(d.pair()))),
            ]),
          ],
          FormSection('Parts', children: [
            for (final row in d.parts)
              RemovableRow(
                key: ObjectKey(row),
                tooltip: 'Remove part',
                onRemove: () => _set(() => d.parts.remove(row)),
                child: FieldPair(_text(row.$1, 'Part', 'X-ray tube'), _text(row.$2, 'Serial number')),
              ),
            _AddRow('Add a part', () => _set(() => d.parts.add(d.pair()))),
          ]),
          FormSection('Invoice', children: [_invoice(context)]),
        ],
      ],
    );
  }

  Widget _machine(BuildContext context, ConfigState cfg) {
    final d = data;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.sm,
      children: [
        FieldPair(
          _Pick('Type', d.type, cfg.machineTypes, (v) => _set(() => d.type = v), needed: 'Pick a machine type'),
          LibraryField(
            label: 'Brand',
            value: d.brand,
            hint: 'Type or pick a brand',
            options: (q) => cfg.brandOptions(q, genre: genre),
            validator: (v) => (v ?? '').trim().isEmpty ? 'Enter a brand' : null,
            onChanged: (v) => _set(() {
              d.brand = v;
              // A library model from another brand no longer fits.
              final m = cfg.modelNamed(d.model.text);
              if (m != null && (m.brand ?? '').toLowerCase() != v.trim().toLowerCase()) d.model.clear();
            }),
          ),
        ),
        FieldPair(
          // Brand narrows the models; typing a genre ("500mA") finds models too.
          LibraryField(
            label: 'Model',
            value: d.model.text,
            hint: d.brand.isEmpty ? 'Model, or a genre like 500mA' : '${d.brand} models',
            options: (q) => cfg.modelOptions(q, brand: d.brand, genre: genre),
            onChanged: (v) => _set(() => d.model.text = v),
            onPicked: (o) {
              if (genre.isEmpty && o.genre != null) onGenre?.call(o.genre!);
              _set(() {
                d.brand = o.brand ?? d.brand;
                d.type = cfg.machineTypeForGenre(o.genre) ?? d.type;
              });
            },
          ),
          _text(d.serial, 'Serial number (optional)'),
        ),
        FieldPair(
          DateField(label: 'Installed on', date: d.installed, onChanged: (v) => _set(() => d.installed = v)),
          _WarrantyMonths(data: d, onChanged: (v) => _set(() => d.warrantyMonths = v)),
        ),
        Text('Engineers', style: Theme.of(context).textTheme.bodySmall),
        BlocBuilder<EngineersBloc, EngineersState>(builder: _engineers),
      ],
    );
  }

  Widget _engineers(BuildContext context, EngineersState state) {
    final small = Theme.of(context).textTheme.bodySmall;
    final List<Engineer> engineers;
    switch (state) {
      case EngineersLoaded(engineers: final e):
      case EngineersActionSuccess(engineers: final e):
      case EngineersActionFailure(engineers: final e):
        engineers = e;
      case EngineersError():
        return Text('Could not load engineers. ${state.message}',
            style: small?.copyWith(color: DesignLook.dangerText));
      default:
        return LinearProgressIndicator(minHeight: 2, color: DesignLook.link);
    }
    if (engineers.isEmpty) return Text('No engineers yet', style: small);
    // Engineers on assignment, or who left, can't be picked or taken off this
    // machine. Those who left are not offered for another one either.
    final picked = data.engineerIds;
    final busy = engineers.where((e) => !e.isActive || !e.isAvailable);
    final staying = [
      for (final e in busy)
        if (picked.contains(e.id)) '${e.name} (${e.statusLabel.toLowerCase()})',
    ].join(', ');
    final away = [
      for (final e in busy)
        if (e.isActive && !picked.contains(e.id)) e.name,
    ].join(', ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.xs,
      children: [
        Wrap(
          spacing: AppSpacing.xs,
          children: [
            for (final e in engineers)
              if (e.isActive && e.isAvailable)
                FilterChip(
                  label: Text(e.name),
                  labelStyle: DesignType.elms(
                    14,
                    picked.contains(e.id) ? DesignLook.link : DesignInk.primary,
                    FontWeight.w500,
                  ),
                  selected: picked.contains(e.id),
                  backgroundColor: AppColors.surface0,
                  selectedColor: AppColors.accentSurface,
                  checkmarkColor: DesignLook.link,
                  side: BorderSide(color: DesignInk.primary.withValues(alpha: 0.16)),
                  shape: const StadiumBorder(),
                  onSelected: (on) => _set(() => on ? picked.add(e.id) : picked.remove(e.id)),
                ),
          ],
        ),
        if (staying.isNotEmpty) Text('Stays on this machine: $staying', style: small),
        if (away.isNotEmpty) Text('On assignment now: $away', style: small),
      ],
    );
  }

  List<Widget> _typeSection(MachineType type) {
    final d = data;
    return switch (type) {
      MachineType.printer => [
          FormSection('Printer', children: [
            _text(d.printerAe, 'AE title', 'DRYPIX_PRINTER'),
            FieldPair(
              _text(d.printerIp1, 'IP address 1', defaultMachineIp),
              _text(d.printerIp2, 'IP address 2', defaultMachineIp),
            ),
            FieldPair(_text(d.printerPort, 'Port', '5040'), _text(d.printerPcVersion, 'PC version', 'v2.1.0')),
            FieldPair(
              _text(d.printerMbVersion, 'MB version', 'v1.04'),
              _text(d.printerImagerVersion, 'Imager version', 'v3.5.2'),
            ),
          ]),
        ],
      MachineType.xRay => [
          FormSection('X-ray serial numbers', children: [
            _text(d.xrayConsole, 'Console'),
            FieldPair(_text(d.xrayTube, 'Tube'), _text(d.xrayGenerator, 'Generator')),
          ]),
        ],
      MachineType.fpd => [
          FormSection('Detector and software', children: [
            _text(d.fpdAcqId, 'Acquisition ID', 'ACQ-99012'),
            FieldPair(_text(d.fpdSoftware, 'Software', 'Radrex'), _text(d.fpdVersion, 'Software version', 'v4.2')),
            FieldPair(_text(d.fpdModule, 'Module', 'Pixium 3543'), _text(d.fpdLicense, 'License key')),
            FieldPair(
              _Pick('License type', d.fpdLicenseType, const ['Hardware/Dongle Key', 'Software Key', 'Demo'],
                  (v) => _set(() => d.fpdLicenseType = v)),
              _text(d.fpdDongleSerial, 'Dongle serial', 'DG-7710X'),
            ),
          ]),
        ],
      _ => const [],
    };
  }

  Widget _invoice(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final picked = data.invoice, saved = data.old?.invoiceUrl;
    final name = picked?.name ?? saved?.split('/').last;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (name != null) Text(name, style: theme.titleSmall),
        Text(
          picked != null ? 'Uploads when you save' : 'PDF, up to 50 MB',
          style: theme.bodySmall,
        ),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.xs,
          children: [
            OutlinedButton(
              onPressed: _pickInvoice,
              child: Text(name == null ? 'Choose a PDF' : 'Choose another PDF'),
            ),
            if (picked != null)
              TextButton(onPressed: () => _set(() => data.invoice = null), child: const Text('Remove')),
          ],
        ),
      ],
    );
  }

  Future<void> _pickInvoice() async {
    final result = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['pdf'], withData: true);
    final file = result?.files.single;
    if (file?.bytes != null) _set(() => data.invoice = (name: file!.name, bytes: file.bytes!));
  }
}

/// Add client used to save these as free details, under names nobody reads.
const machineDetailNames = {
  'pc_motherboard': 'Motherboard',
  'pc_lan_ports': 'LAN ports',
  'fpd_license_type': 'License type',
  'fpd_dongle_serial': 'Dongle serial',
};

/// What a new IP address starts as.
const defaultMachineIp = '192.168.8.188';

final _ip = RegExp(r'^((25[0-5]|2[0-4]\d|[01]?\d\d?)\.){3}(25[0-5]|2[0-4]\d|[01]?\d\d?)$');
String? _ipError(String? v) {
  final ip = (v ?? '').trim();
  return ip.isEmpty || _ip.hasMatch(ip) ? null : 'Enter a valid IP address';
}

Widget _text(TextEditingController c, String label, [String? example]) => TextFormField(
      controller: c,
      decoration: InputDecoration(labelText: label, hintText: example == null ? null : 'e.g. $example'),
    );

/// A list to pick one value from; a saved value missing from it stays pickable.
class _Pick extends StatelessWidget {
  const _Pick(this.label, this.value, this.options, this.onPicked, {this.needed});
  final String label;
  final String value;
  final List<String> options;
  final ValueChanged<String> onPicked;

  /// Said when nothing is picked; null when that is fine.
  final String? needed;

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<String>(
        // Keyed so a value filled in by another field shows.
        key: ValueKey(value),
        initialValue: value.isEmpty ? null : value,
        isExpanded: true,
        style: Theme.of(context).textTheme.bodyLarge,
        dropdownColor: DesignLook.surface,
        decoration: InputDecoration(labelText: label),
        items: [
          for (final o in {...options, if (value.isNotEmpty) value})
            DropdownMenuItem(value: o, child: Text(o, overflow: TextOverflow.ellipsis)),
        ],
        validator: (v) => v == null ? needed : null,
        onChanged: (v) => v == null ? null : onPicked(v),
      );
}

/// Warranty length, with the day it ends.
class _WarrantyMonths extends StatelessWidget {
  const _WarrantyMonths({required this.data, required this.onChanged});
  final MachineFormData data;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final months = data.warrantyMonths;
    final end = billDate(data.toMachine('').warrantyExpiryDate);
    return InputDecorator(
      decoration: InputDecoration(
        labelText: 'Warranty',
        helperText: 'Until $end',
        suffixIcon: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: 'One month less',
              icon: const Icon(Icons.remove_rounded, size: 20),
              onPressed: months > 1 ? () => onChanged(months - 1) : null,
            ),
            IconButton(
              tooltip: 'One month more',
              icon: const Icon(Icons.add_rounded, size: 20),
              onPressed: () => onChanged(months + 1),
            ),
          ],
        ),
      ),
      child: Text('$months ${months == 1 ? 'month' : 'months'}', style: Theme.of(context).textTheme.bodyLarge),
    );
  }
}

class _AddRow extends StatelessWidget {
  const _AddRow(this.label, this.onPressed);
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: onPressed,
          style: TextButton.styleFrom(padding: const EdgeInsets.only(right: AppSpacing.sm)),
          icon: const Icon(Icons.add_rounded, size: 20),
          label: Text(label),
        ),
      );
}

// ── Pieces of both forms ─────────────────────────────────────

/// A titled card of evenly spaced fields. With [onToggle] the title has a
/// switch, and the card shows only while [on].
class FormSection extends StatelessWidget {
  const FormSection(this.title, {super.key, required this.children, this.on, this.onToggle});
  final String title;
  final List<Widget> children;
  final bool? on;
  final ValueChanged<bool>? onToggle;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.md),
        child: AnimatedSize(
          duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: DesignFormSection(
            title: title,
            trailing: onToggle == null
                ? null
                : Semantics(label: title, child: Switch(value: on ?? false, onChanged: onToggle)),
            children: [
              if (on ?? true)
                Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: AppSpacing.sm, children: children),
            ],
          ),
        ),
      );
}

/// Two fields side by side when there is room, stacked on phones.
class FieldPair extends StatelessWidget {
  const FieldPair(this.a, this.b, {super.key});
  final Widget a, b;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (_, box) => box.maxWidth < 520
            ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: AppSpacing.sm, children: [a, b])
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: AppSpacing.sm,
                children: [Expanded(child: a), Expanded(child: b)],
              ),
      );
}

/// One entry of a list in the form, with its remove button.
class RemovableRow extends StatelessWidget {
  const RemovableRow({super.key, required this.child, required this.onRemove, required this.tooltip});
  final Widget child;
  final VoidCallback onRemove;
  final String tooltip;

  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // More room below than inside, so stacked fields read as one entry.
          Expanded(child: Padding(padding: const EdgeInsets.only(bottom: AppSpacing.xs), child: child)),
          IconButton(
            tooltip: tooltip,
            onPressed: onRemove,
            icon: const Icon(Icons.close_rounded, size: 20),
            color: DesignInk.subtitle,
          ),
        ],
      );
}

/// The page around a form: bar, centred column and the button that saves.
class FormPage extends StatelessWidget {
  const FormPage({
    super.key,
    required this.title,
    required this.form,
    required this.sections,
    required this.saveLabel,
    required this.saving,
    required this.onSave,
    this.actions = const [],
  });

  final Widget title;
  final GlobalKey<FormState> form;
  final List<Widget> sections;
  final String saveLabel;
  final bool saving;
  final VoidCallback onSave;
  final List<Widget> actions;

  /// Checks every field, then brings the topmost wrong one into view.
  static bool check(GlobalKey<FormState> form) {
    final wrong = form.currentState!.validateGranularly();
    if (wrong.isEmpty) return true;
    double top(FormFieldState<Object?> f) => (f.context.findRenderObject()! as RenderBox).localToGlobal(Offset.zero).dy;
    Scrollable.ensureVisible(
      wrong.reduce((a, b) => top(a) <= top(b) ? a : b).context,
      alignment: 0.15,
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
    );
    return false;
  }

  @override
  Widget build(BuildContext context) => DesignFormTheme(child: Builder(builder: _page));

  Widget _page(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 600;
    final save = ElevatedButton(
      onPressed: saving ? null : onSave,
      child: saving
          ? SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2, color: DesignInk.primary))
          : Text(saveLabel),
    );
    return Scaffold(
      backgroundColor: AppColors.surface0,
      appBar: AppBar(
        backgroundColor: AppColors.surface0,
        title: DefaultTextStyle.merge(style: Theme.of(context).textTheme.titleMedium, child: title),
        actions: actions,
      ),
      body: SafeArea(
        child: Form(
          key: form,
          child: SingleChildScrollView(
            padding: EdgeInsets.all(wide ? AppSpacing.xl : AppSpacing.md),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 800),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ...sections,
                    const SizedBox(height: AppSpacing.xs),
                    if (wide) Align(alignment: Alignment.centerRight, child: save) else save,
                    const SizedBox(height: AppSpacing.md),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
