// lib/features/clients/presentation/screens/client_export.dart
//
// "Download list": hold the Add Client button → pick columns over a blurred
// backdrop → save the visible clients as an .xlsx file.

import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:syncfusion_flutter_xlsio/xlsio.dart' as xlsio;
import '../../../../core/theme/design_type.dart';
import '../../../../core/utils/error_formatter.dart';
import '../../../../core/utils/feedback.dart';
import '../../../../shared/widgets/design_kit.dart';
import '../../data/models/hospital_client.dart';
import '../../data/repositories/clients_repository.dart';

final _date = DateFormat('d MMM yyyy');
String _joinUnique(Iterable<String> xs) =>
    xs.map((e) => e.trim()).where((e) => e.isNotEmpty).toSet().join('; ');

enum ExportColumn {
  code('Client ID', true),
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
        code => c.clientCode,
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

/// The office "User List" sheet: one row per machine, grouped under a band
/// per machine type, in the same columns as the hand-kept list.
const userListHeader = [
  'Sl', 'Client ID', 'Customer Name', 'Address', 'Thana/Upazilla', 'District',
  'Qty.', 'Genre', 'Brand', 'Model', 'Install',
];
const _userListWidths = [5.5, 9.5, 50.0, 64.0, 17.0, 12.5, 6.0, 13.0, 13.7, 15.8, 8.9];

/// Band titles as written in the hand-kept list; other types use their name.
const _sectionTitles = {
  'X-ray': 'X-ray Systems',
  'FPD': 'FPD',
  'OPG': 'Orthopantomogram Systems (OPG)',
  'Ultrasonogram': 'Ultrasound Systems (USG)',
  'Printer': 'Dry Digital Imager (Printer)',
};

/// Header, then per machine type a one-cell band row and its machines
/// (oldest install first). Clients without machines come last.
List<List<Object>> buildUserListRows(
  List<HospitalClient> clients,
  Map<String, List<MachineRow>> machinesByClient,
) {
  final byType = <String, List<(HospitalClient, MachineRow)>>{};
  final bare = <HospitalClient>[];
  for (final c in clients) {
    final ms = machinesByClient[c.id] ?? const [];
    if (ms.isEmpty) bare.add(c);
    for (final m in ms) {
      (byType[m.machineType] ??= []).add((c, m));
    }
  }
  final order = [..._sectionTitles.keys, ...(byType.keys.toList()..sort())];
  final rows = <List<Object>>[userListHeader];
  var sl = 0;
  for (final type in order.toSet()) {
    final items = byType[type];
    if (items == null) continue;
    items.sort((a, b) => a.$2.installationDate.compareTo(b.$2.installationDate));
    rows.add([_sectionTitles[type] ?? type]);
    for (final (c, m) in items) {
      rows.add([++sl, c.clientCode, c.name, c.address, '', c.district, '',
          m.machineType, m.brand, m.model, m.installationDate.year,]);
    }
  }
  if (bare.isNotEmpty) {
    rows.add(['No machines installed']);
    for (final c in bare) {
      rows.add([++sl, c.clientCode, c.name, c.address, '', c.district, '', '', '', '', '']);
    }
  }
  return rows;
}

/// [rows] from [buildUserListRows], styled like the hand-kept list.
Uint8List buildUserListXlsx(List<List<Object>> rows) {
  final book = xlsio.Workbook();
  try {
    final sheet = book.worksheets[0]..name = 'User List';
    final cols = userListHeader.length;
    for (var c = 0; c < cols; c++) {
      sheet.getRangeByIndex(1, c + 1).columnWidth = _userListWidths[c];
    }
    for (var r = 0; r < rows.length; r++) {
      final row = rows[r];
      final line = sheet.getRangeByIndex(r + 1, 1, r + 1, cols);
      final style = line.cellStyle
        ..fontName = 'Tahoma'
        ..fontSize = 10
        ..vAlign = xlsio.VAlignType.center;
      for (var c = 0; c < row.length; c++) {
        final cell = sheet.getRangeByIndex(r + 1, c + 1);
        final v = row[c];
        v is num ? cell.setNumber(v.toDouble()) : cell.setText(v.toString());
      }
      if (row.length == 1) {
        // Machine-type band.
        line.merge();
        style
          ..bold = true
          ..backColor = '#FFF2CC'
          ..borders.top.lineStyle = xlsio.LineStyle.medium
          ..borders.bottom.lineStyle = xlsio.LineStyle.medium;
        continue;
      }
      style.borders.all.lineStyle = xlsio.LineStyle.thin;
      if (r == 0) {
        style
          ..bold = true
          ..fontSize = 9
          ..backColor = '#BFBFBF';
      } else {
        style
          ..hAlign = xlsio.HAlignType.center
          ..wrapText = true;
        // Name and address read better left-aligned.
        sheet.getRangeByIndex(r + 1, 3, r + 1, 4).cellStyle.hAlign = xlsio.HAlignType.left;
      }
    }
    sheet.getRangeByName('A2').freezePanes();
    sheet.autoFilters.filterRange = sheet.getRangeByIndex(1, 1, rows.length, cols);
    return Uint8List.fromList(book.saveAsStream());
  } finally {
    book.dispose();
  }
}

/// Columns picked last time, kept for the session.
Set<ExportColumn> _lastColumns = {
  for (final c in ExportColumn.values) if (c.onByDefault) c,
};

/// The User List layout is the default; custom columns stay one tap away.
bool _lastUserList = true;

/// The design's teal download button and XLS badge colors.
const _teal = Color(0xFF4ADBB8);
const _tealShadow = Color(0xFF7ED6BD);
const _xlsGreen = Color(0xFF44BB60);
const _xlsGrid = Color(0xFFD9F1DE);

/// [count] clients match; [loadClients] fetches them all when downloading.
/// [loadMachines] runs only if a machine column is picked.
Future<void> showClientExportDialog(
  BuildContext context, {
  required int count,
  required Future<List<HospitalClient>> Function() loadClients,
  required Future<List<MachineRow>> Function() loadMachines,
  required String scopeLabel,
}) {
  HapticFeedback.mediumImpact();
  return showBlurModal<void>(
    context,
    builder: (_) => _ExportDialog(
      count: count,
      loadClients: loadClients,
      loadMachines: loadMachines,
      scopeLabel: scopeLabel,
    ),
  );
}

class _ExportDialog extends StatefulWidget {
  const _ExportDialog({
    required this.count,
    required this.loadClients,
    required this.loadMachines,
    required this.scopeLabel,
  });

  final int count;
  final Future<List<HospitalClient>> Function() loadClients;
  final Future<List<MachineRow>> Function() loadMachines;
  final String scopeLabel;

  @override
  State<_ExportDialog> createState() => _ExportDialogState();
}

class _ExportDialogState extends State<_ExportDialog> {
  final _picked = {..._lastColumns};
  bool _userList = _lastUserList;
  bool _busy = false;

  Future<void> _download() async {
    setState(() => _busy = true);
    _lastColumns = {..._picked};
    _lastUserList = _userList;
    final columns = ExportColumn.values.where(_picked.contains).toList();
    try {
      final clients = await widget.loadClients();
      final machines = _userList || columns.any((c) => c.isMachine)
          ? await widget.loadMachines()
          : const <MachineRow>[];
      final byClient = <String, List<MachineRow>>{};
      for (final m in machines) {
        (byClient[m.hospitalId] ??= []).add(m);
      }
      final bytes = _userList
          ? buildUserListXlsx(buildUserListRows(clients, byClient))
          : buildXlsx(buildExportRows(clients, byClient, columns));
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
      unawaited(HapticFeedback.lightImpact());
      Navigator.pop(context);
      AppFeedback.success(context, 'Saved ${clients.length} clients to Excel.');
    } catch (e) {
      if (!mounted) return;
      unawaited(HapticFeedback.mediumImpact());
      setState(() => _busy = false);
      AppFeedback.error(context, 'Could not save the list: ${ErrorFormatter.format(e)}');
    }
  }

  void _toggle(ExportColumn c) {
    if (_busy) return;
    HapticFeedback.selectionClick();
    setState(() => _picked.contains(c) ? _picked.remove(c) : _picked.add(c));
  }

  void _toggleGroup(List<ExportColumn> cols, bool on) {
    if (_busy) return;
    HapticFeedback.selectionClick();
    setState(() => on ? _picked.addAll(cols) : _picked.removeAll(cols));
  }

  Widget _section(String title, List<ExportColumn> cols) {
    final allOn = cols.every(_picked.contains);
    final half = (cols.length + 1) ~/ 2;
    Widget column(Iterable<ExportColumn> part) => Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final c in part)
                _Check(label: c.label, checked: _picked.contains(c), onTap: () => _toggle(c)),
            ],
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DesignSectionTitle(
          title,
          trailing: _Check(
            label: 'Select All',
            bold: true,
            checked: allOn,
            onTap: () => _toggleGroup(cols, !allOn),
          ),
        ),
        const SizedBox(height: 10),
        // Two columns, filled top to bottom like the design.
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [column(cols.take(half)), const SizedBox(width: 8), column(cols.skip(half))],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final clientCols = ExportColumn.values.where((c) => !c.isMachine).toList();
    final machineCols = ExportColumn.values.where((c) => c.isMachine).toList();
    final canDownload = !_busy && (_userList || _picked.isNotEmpty) && widget.count > 0;

    return DesignModalCard(
      maxWidth: 460,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 26, 22, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const _XlsBadge(),
                const SizedBox(width: 18),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Download list', style: DesignType.oddlini(23, DesignInk.primary)),
                      const SizedBox(height: 6),
                      Text(
                        '${widget.count} clients · ${widget.scopeLabel}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: DesignType.elms(14, DesignInk.subtitle, FontWeight.w300),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const DesignSectionTitle('Format'),
                    const SizedBox(height: 6),
                    for (final (userList, label) in [
                      (true, 'User List (by machine type)'),
                      (false, 'Custom columns'),
                    ])
                      Align(
                        alignment: Alignment.centerLeft,
                        child: _Check(
                          label: label,
                          checked: _userList == userList,
                          onTap: () {
                            if (_busy) return;
                            HapticFeedback.selectionClick();
                            setState(() => _userList = userList);
                          },
                        ),
                      ),
                    if (!_userList) ...[
                      const SizedBox(height: 22),
                      _section('Client', clientCols),
                      const SizedBox(height: 22),
                      _section('Machine', machineCols),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 22),
            DesignButton(
              label: !_userList && _picked.isEmpty ? 'Pick at least one column' : 'Download List',
              icon: Icons.download_rounded,
              color: _teal,
              height: 56,
              busy: _busy,
              onPressed: canDownload ? _download : null,
            ),
          ],
        ),
      ),
    );
  }
}

/// Square checkbox and label, as drawn in the design.
class _Check extends StatelessWidget {
  const _Check({required this.label, required this.checked, required this.onTap, this.bold = false});
  final String label;
  final bool checked;
  final VoidCallback onTap;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    final ink = DesignInk.primary;
    return Semantics(
      checked: checked,
      label: label,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                curve: Curves.easeOutCubic,
                width: 17,
                height: 17,
                decoration: BoxDecoration(
                  color: checked ? _teal : Colors.transparent,
                  borderRadius: BorderRadius.circular(2.5),
                  border: Border.all(color: checked ? _teal : ink, width: 1.1),
                ),
                child: AnimatedScale(
                  scale: checked ? 1 : 0,
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutBack,
                  child: const Icon(Icons.check_rounded, size: 14, color: Colors.white),
                ),
              ),
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DesignType.elms(15, ink, bold ? FontWeight.w500 : FontWeight.w300),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The design's spreadsheet badge: a white page with a folded corner on a
/// teal shadow, "XLS" in green over a small grid.
class _XlsBadge extends StatelessWidget {
  const _XlsBadge();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 50,
      height: 58,
      child: Stack(
        children: [
          const Positioned(
            left: 4,
            top: 4,
            right: 0,
            bottom: 0,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: _tealShadow,
                borderRadius: BorderRadius.only(
                  topRight: Radius.circular(18),
                  bottomLeft: Radius.circular(3),
                  bottomRight: Radius.circular(4),
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            top: 0,
            right: 4,
            bottom: 4,
            child: Container(
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border.all(color: const Color(0xFF231F20), width: 0.6),
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(3),
                  topRight: Radius.circular(15),
                  bottomLeft: Radius.circular(2),
                  bottomRight: Radius.circular(2),
                ),
              ),
              padding: const EdgeInsets.fromLTRB(5, 0, 5, 5),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('XLS', style: DesignType.elms(12, _xlsGreen, FontWeight.w800).copyWith(height: 1)),
                  const SizedBox(height: 4),
                  for (var r = 0; r < 2; r++)
                    Container(
                      height: 5,
                      margin: const EdgeInsets.only(top: 1),
                      decoration: BoxDecoration(border: Border.all(color: _xlsGrid, width: 0.8)),
                      child: Row(
                        children: [
                          const Spacer(),
                          Container(width: 0.8, color: _xlsGrid),
                          const Spacer(),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
          // Folded corner.
          Positioned(
            right: 4,
            top: 0,
            child: Container(
              width: 11,
              height: 11,
              decoration: const BoxDecoration(
                color: _xlsGrid,
                borderRadius: BorderRadius.only(topRight: Radius.circular(10), bottomLeft: Radius.circular(10)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
