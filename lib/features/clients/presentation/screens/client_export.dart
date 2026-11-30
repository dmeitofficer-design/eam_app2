// lib/features/clients/presentation/screens/client_export.dart
//
// "Download list": hold the Add Client button → pick columns over a blurred
// backdrop → save the visible clients as an .xlsx file.

import 'dart:typed_data';
import 'dart:ui';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:syncfusion_flutter_xlsio/xlsio.dart' as xlsio;
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/feedback.dart';
import '../../data/models/hospital_client.dart';
import '../../data/repositories/clients_repository.dart';

final _date = DateFormat('d MMM yyyy');
String _joinUnique(Iterable<String> xs) =>
    xs.map((e) => e.trim()).where((e) => e.isNotEmpty).toSet().join('; ');

enum ExportColumn {
  name('Name', true),
  facilityType('Facility type', true),
  genre('Genre', true),
  address('Address', true),
  district('District', true),
  division('Division', true),
  contactName('Contact person', true),
  designation('Designation', false),
  phone('Phone', true),
  machineCount('Machines', true),
  machineTypes('Machine types', true),
  models('Brand & model', true),
  serials('Serial numbers', false),
  warrantyExpired('Warranty expired', false),
  location('Map location', false),
  status('Approval status', false),
  addedOn('Added on', false);

  const ExportColumn(this.label, this.onByDefault);
  final String label;
  final bool onByDefault;

  bool get isMachine =>
      this == machineCount || this == machineTypes || this == models ||
      this == serials || this == warrantyExpired;

  Object value(HospitalClient c, List<MachineRow> ms) => switch (this) {
        name => c.name,
        facilityType => c.facilityType.label,
        genre => c.genre,
        address => c.address,
        district => c.district,
        division => c.division.label,
        contactName => c.contactPersonName,
        designation => c.contactPersonDesignation,
        phone => c.contactPersonPhone,
        machineCount => ms.length,
        machineTypes => _joinUnique(ms.map((m) => m.machineType)),
        models => _joinUnique(ms.map((m) => m.brandModel)),
        serials => _joinUnique(ms.map((m) => m.serial ?? '')),
        warrantyExpired =>
          ms.where((m) => !DateTime.now().isBefore(m.warrantyExpiry)).length,
        location => c.hasLocation ? '${c.latitude}, ${c.longitude}' : '',
        status => c.approvalStatus.name,
        addedOn => _date.format(c.createdAt),
      };
}

/// Header row + one row per client, in [columns] order.
List<List<Object>> buildExportRows(
  List<HospitalClient> clients,
  Map<String, List<MachineRow>> machinesByClient,
  List<ExportColumn> columns,
) =>
    [
      [for (final col in columns) col.label],
      for (final c in clients)
        [for (final col in columns) col.value(c, machinesByClient[c.id] ?? const [])],
    ];

Uint8List buildXlsx(List<List<Object>> rows) {
  final book = xlsio.Workbook();
  try {
    final sheet = book.worksheets[0]..name = 'Clients';
    for (var r = 0; r < rows.length; r++) {
      for (var c = 0; c < rows[r].length; c++) {
        final cell = sheet.getRangeByIndex(r + 1, c + 1);
        final v = rows[r][c];
        v is num ? cell.setNumber(v.toDouble()) : cell.setText(v.toString());
        if (r == 0) cell.cellStyle.bold = true;
      }
    }
    if (rows.isNotEmpty) {
      for (var c = 1; c <= rows.first.length; c++) {
        sheet.autoFitColumn(c);
      }
    }
    return Uint8List.fromList(book.saveAsStream());
  } finally {
    book.dispose();
  }
}

/// Columns picked last time, kept for the session.
Set<ExportColumn> _lastColumns = {
  for (final c in ExportColumn.values) if (c.onByDefault) c,
};

/// [loadMachines] runs only if a machine column is picked.
Future<void> showClientExportDialog(
  BuildContext context, {
  required List<HospitalClient> clients,
  required Future<List<MachineRow>> Function() loadMachines,
  required String scopeLabel,
}) {
  HapticFeedback.mediumImpact();
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: Colors.black.withValues(alpha: 0.25),
    transitionDuration: const Duration(milliseconds: 250),
    pageBuilder: (_, __, ___) => _ExportDialog(
      clients: clients,
      loadMachines: loadMachines,
      scopeLabel: scopeLabel,
    ),
    transitionBuilder: (_, anim, __, child) {
      final t = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
      return BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 10 * t.value, sigmaY: 10 * t.value),
        child: FadeTransition(
          opacity: t,
          child: ScaleTransition(scale: Tween(begin: 0.94, end: 1.0).animate(t), child: child),
        ),
      );
    },
  );
}

class _ExportDialog extends StatefulWidget {
  const _ExportDialog({
    required this.clients,
    required this.loadMachines,
    required this.scopeLabel,
  });

  final List<HospitalClient> clients;
  final Future<List<MachineRow>> Function() loadMachines;
  final String scopeLabel;

  @override
  State<_ExportDialog> createState() => _ExportDialogState();
}

class _ExportDialogState extends State<_ExportDialog> {
  final _picked = {..._lastColumns};
  bool _busy = false;

  Future<void> _download() async {
    setState(() => _busy = true);
    _lastColumns = {..._picked};
    final columns = ExportColumn.values.where(_picked.contains).toList();
    try {
      final machines = columns.any((c) => c.isMachine)
          ? await widget.loadMachines()
          : const <MachineRow>[];
      final byClient = <String, List<MachineRow>>{};
      for (final m in machines) {
        (byClient[m.hospitalId] ??= []).add(m);
      }
      final bytes = buildXlsx(buildExportRows(widget.clients, byClient, columns));
      final path = await FilePicker.saveFile(
        dialogTitle: 'Save client list',
        fileName: 'clients_${DateFormat('yyyy-MM-dd').format(DateTime.now())}.xlsx',
        type: FileType.custom,
        allowedExtensions: const ['xlsx'],
        bytes: bytes,
      );
      if (!mounted) return;
      if (path == null) {
        setState(() => _busy = false); // cancelled: keep the dialog open
        return;
      }
      HapticFeedback.lightImpact();
      Navigator.pop(context);
      AppFeedback.success(context, 'Saved ${widget.clients.length} clients to Excel.');
    } catch (e) {
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      setState(() => _busy = false);
      AppFeedback.error(context, 'Could not save the list: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final allOn = _picked.length == ExportColumn.values.length;

    Widget group(String title, Iterable<ExportColumn> cols) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(AppSpacing.xxs, AppSpacing.sm, 0, AppSpacing.xxs),
              child: Text(
                title.toUpperCase(),
                style: theme.textTheme.labelSmall?.copyWith(letterSpacing: 1.4, color: AppColors.textTertiary),
              ),
            ),
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [
                for (final c in cols)
                  FilterChip(
                    label: Text(c.label),
                    selected: _picked.contains(c),
                    onSelected: _busy
                        ? null
                        : (on) {
                            HapticFeedback.selectionClick();
                            setState(() => on ? _picked.add(c) : _picked.remove(c));
                          },
                  ),
              ],
            ),
          ],
        );

    return SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Material(
              color: AppColors.surface1,
              borderRadius: BorderRadius.circular(28),
              clipBehavior: Clip.antiAlias,
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.table_view_rounded, color: AppColors.accent),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(child: Text('Download list', style: theme.textTheme.titleLarge)),
                        TextButton(
                          onPressed: _busy
                              ? null
                              : () => setState(() => allOn
                                  ? _picked.clear()
                                  : _picked.addAll(ExportColumn.values),),
                          child: Text(allOn ? 'None' : 'All'),
                        ),
                      ],
                    ),
                    Text(
                      '${widget.clients.length} clients · ${widget.scopeLabel}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Flexible(
                      child: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            group('Client', ExportColumn.values.where((c) => !c.isMachine)),
                            group('Machines', ExportColumn.values.where((c) => c.isMachine)),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    ElevatedButton.icon(
                      onPressed: _busy || _picked.isEmpty || widget.clients.isEmpty ? null : _download,
                      icon: _busy
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.download_rounded),
                      label: Text(_picked.isEmpty ? 'Pick at least one column' : 'Download list (.xlsx)'),
                      style: ElevatedButton.styleFrom(
                        minimumSize: const Size(double.infinity, 54),
                        shape: const StadiumBorder(),
                      ),
                    ),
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
