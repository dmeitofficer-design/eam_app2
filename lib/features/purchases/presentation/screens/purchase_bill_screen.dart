// lib/features/purchases/presentation/screens/purchase_bill_screen.dart
//
// One vendor bill: items, warranty, serials, and linking serials to
// the client machines they went into.

import '../../../../core/shell/shell_bar.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/design_type.dart';
import '../../../../core/utils/error_formatter.dart';
import '../../../../core/utils/feedback.dart';
import '../../../../core/widgets/error_state_widget.dart';
import '../../../../shared/widgets/design_kit.dart';
import '../../../../shared/widgets/updated_by_label.dart';
import '../../../approvals/data/repositories/approvals_repository.dart';
import '../../../approvals/presentation/delete_or_request.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../../data/models/bill_draft.dart';
import '../../data/models/purchase_bill.dart';
import '../../data/repositories/purchases_repository.dart';
import '../widgets/purchase_widgets.dart';
import 'add_bill_page.dart';

class PurchaseBillScreen extends StatefulWidget {
  const PurchaseBillScreen({super.key, required this.billId, this.initial});
  final String billId;

  /// Already-loaded bill from the list, so the page opens instantly.
  final PurchaseBill? initial;

  @override
  State<PurchaseBillScreen> createState() => _PurchaseBillScreenState();
}

class _PurchaseBillScreenState extends State<PurchaseBillScreen> {
  late PurchaseBill? _bill = widget.initial;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final bill = await context.read<PurchasesRepository>().getBill(widget.billId);
      if (mounted) {
        setState(() {
          _bill = bill;
          _error = null;
        });
      }
    } catch (e) {
      if (!mounted) return;
      if (_bill == null) {
        setState(() => _error = e.toString());
      } else {
        AppFeedback.error(context, ErrorFormatter.format(e));
      }
    }
  }

  Future<void> _link(List<PurchaseSerial> serials, {required String title, bool allowUnlink = false}) async {
    final pick = await showMachinePicker(context, title: title, allowUnlink: allowUnlink);
    if (pick == null || !mounted) return;
    setState(() => _saving = true);
    try {
      await context.read<PurchasesRepository>().assignSerials(
            serials.map((s) => s.id).toList(),
            pick.machineId,
          );
      await _load();
      if (!mounted) return;
      final n = serials.length == 1 ? serials.single.serialNo : '${serials.length} parts';
      AppFeedback.success(context, pick.machineId == null ? 'Unlinked $n' : 'Linked $n to ${pick.label}');
    } catch (e) {
      if (mounted) {
        unawaited(HapticFeedback.mediumImpact());
        AppFeedback.error(context, ErrorFormatter.format(e));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _edit() async {
    final bill = _bill;
    if (bill == null) return;
    final saved = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => AddBillPage(
          editBillId: bill.id,
          sourceLabel: bill.displayNo,
          prefill: Future.value(BillPrefill(draft: BillDraft.fromBill(bill))),
        ),
      ),
    );
    if (saved != null && mounted) await _load();
  }

  Future<void> _delete() async {
    final bill = _bill;
    if (bill == null) return;
    final deleted = await deleteOrRequest(
      context,
      target: DeletionTarget.purchaseBill,
      id: bill.id,
      label: bill.displayNo,
      link: '/purchases/${bill.id}',
      consequence: 'This deletes ${bill.displayNo} with its items and serials. '
          'Parts linked to machines are unlinked.',
      deleteNow: () => context.read<PurchasesRepository>().deleteBill(bill.id),
    );
    if (deleted && mounted) {
      AppFeedback.success(context, '${bill.displayNo} moved to the Trash');
      context.pop();
    }
  }

  /// Multi-set bills: tick one set's parts (prefilled), then pick its machine.
  Future<void> _linkSet() async {
    final bill = _bill!;
    final chosen = await showPurchaseSheet<List<PurchaseSerial>>(
      context,
      (scroll) => _SetPicker(bill: bill, scroll: scroll!),
      tall: true,
    );
    if (chosen == null || chosen.isEmpty || !mounted) return;
    await _link(chosen, title: 'Link this set (${chosen.length} parts) to…');
  }

  @override
  Widget build(BuildContext context) {
    final bill = _bill;
    final isDesktop = MediaQuery.of(context).size.width >= 900;
    final unlinked = bill?.serials.where((s) => s.machineId == null).toList() ?? const [];
    final auth = context.watch<AuthBloc>().state;
    final profile = auth is AuthAuthenticated ? auth.profile : null;

    return Scaffold(
      backgroundColor: AppColors.surface0,
      appBar: ShellBar(
        title: Text(bill == null ? 'Bill' : bill.displayNo, overflow: TextOverflow.ellipsis),
        actions: [
          if (bill != null && (profile?.canManagePurchases ?? false))
            IconButton(
              icon: const Icon(Icons.edit_outlined),
              tooltip: 'Edit bill',
              onPressed: _saving ? null : _edit,
            ),
          // Super admins delete; admins send a deletion request.
          if (bill != null && (profile?.isAdmin ?? false))
            IconButton(
              icon: const Icon(Icons.delete_outlined),
              tooltip: 'Delete bill',
              color: DesignLook.dangerText,
              onPressed: _saving ? null : _delete,
            ),
        ],
        bottom: _saving
            ? const PreferredSize(preferredSize: Size.fromHeight(2), child: LinearProgressIndicator(minHeight: 2))
            : null,
      ),
      body: _error != null
          ? ErrorStateWidget(
              rawError: _error!,
              onRetry: () {
                setState(() => _error = null);
                _load();
              },
            )
          : bill == null
              ? const Center(child: CircularProgressIndicator())
              : RefreshIndicator(
                  color: DesignLook.link,
                  backgroundColor: AppColors.surface1,
                  onRefresh: _load,
                  child: SingleChildScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: EdgeInsets.all(isDesktop ? 32 : 16),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: isDesktop ? 860 : double.infinity),
                        child: DesignFormTheme(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _Summary(bill: bill),
                              if (unlinked.isNotEmpty) ...[
                                const SizedBox(height: AppSpacing.md),
                                ElevatedButton.icon(
                                  onPressed: _saving
                                      ? null
                                      : bill.setCount > 1
                                          ? _linkSet
                                          : () => _link(unlinked, title: 'Link ${unlinked.length} unlinked parts to…'),
                                  icon: const Icon(Icons.link_rounded, size: 20),
                                  label: Text(
                                    bill.setCount > 1
                                        ? 'Link one set to a machine'
                                        : 'Link ${unlinked.length == 1 ? '1 part' : '${unlinked.length} parts'} to a machine',
                                  ),
                                ),
                              ],
                              const SizedBox(height: AppSpacing.md),
                              _Details(bill: bill),
                              const SizedBox(height: AppSpacing.md),
                              _ItemsCard(
                                bill: bill,
                                enabled: !_saving,
                                onLink: (s) => _link(
                                  [s],
                                  title: 'Link ${s.serialNo} to…',
                                  allowUnlink: s.machineId != null,
                                ),
                              ),
                              const SizedBox(height: AppSpacing.xl),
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

/// The amount, and how many of the parts are linked to a machine.
class _Summary extends StatelessWidget {
  const _Summary({required this.bill});
  final PurchaseBill bill;

  @override
  Widget build(BuildContext context) {
    final serials = bill.serials.length;
    final linked = serials - bill.unassignedCount;
    final status = serials == 0 ? 'No serials' : '$linked of $serials linked';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        Text(bill.vendor, style: Theme.of(context).textTheme.titleSmall),
        Text(formatTaka(bill.total), style: DesignType.elms(32, DesignInk.primary, FontWeight.w600)),
        if (bill.netPaid != null)
          Text(
            'Paid ${formatTaka(bill.netPaid!)} after returns or discount',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        Text(
          bill.setCount > 1 ? '$status · ${bill.setCount} sets' : status,
          style: DesignType.elms(
            15,
            serials == 0
                ? DesignInk.subtitle
                : linked == serials
                    ? DesignLook.approveText
                    : DesignLook.warnText,
            FontWeight.w500,
          ),
        ),
      ],
    );
  }
}

class _Details extends StatelessWidget {
  const _Details({required this.bill});
  final PurchaseBill bill;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final rows = [
      if (bill.dmeNo != null) ('Bill ID', bill.dmeNo!),
      ('Seller bill no', bill.billNo),
      ('Date', formatBillDate(bill.billDate)),
      if (bill.paymentType != null) ('Payment', bill.paymentType!),
      if (bill.soldBy != null) ('Sold by', bill.soldBy!),
      if (bill.sourcePage != null) ('Scan', 'Page ${bill.sourcePage} of the bills PDF'),
      if (bill.notes?.isNotEmpty ?? false) ('Notes', bill.notes!),
    ];
    return DesignFormSection(
      title: 'Details',
      children: [
        for (final (i, (label, value)) in rows.indexed)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : AppSpacing.sm),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                SizedBox(width: 120, child: Text(label, style: text.bodySmall)),
                Expanded(child: Text(value, style: text.bodyMedium)),
              ],
            ),
          ),
        const SizedBox(height: AppSpacing.sm),
        UpdatedByLabel(name: bill.createdByName, at: bill.createdAt, prefix: 'Added by', style: text.bodySmall),
        if (bill.updatedByName != null &&
            bill.updatedAt != null &&
            bill.createdAt != null &&
            bill.updatedAt!.difference(bill.createdAt!).inSeconds > 5)
          UpdatedByLabel(name: bill.updatedByName, at: bill.updatedAt, prefix: 'Edited by', style: text.bodySmall),
      ],
    );
  }
}

class _ItemsCard extends StatelessWidget {
  const _ItemsCard({required this.bill, required this.enabled, required this.onLink});
  final PurchaseBill bill;
  final bool enabled;
  final ValueChanged<PurchaseSerial> onLink;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return DesignFormSection(
      title: bill.items.length == 1 ? '1 item' : '${bill.items.length} items',
      children: [
        for (final (i, item) in bill.items.indexed) ...[
          if (i > 0) const Padding(padding: EdgeInsets.symmetric(vertical: AppSpacing.md), child: Divider(height: 1)),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: Text(item.description, style: text.titleSmall)),
              const SizedBox(width: AppSpacing.md),
              Text(formatTaka(item.amount), style: text.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(child: WarrantyLabel(item: item)),
              const SizedBox(width: AppSpacing.md),
              Text('${item.qty} × ${formatTaka(item.unitPrice)}', style: text.bodySmall),
            ],
          ),
          if (item.serials.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('No serial on the bill', style: text.bodySmall),
            )
          else
            const SizedBox(height: AppSpacing.xs),
          for (final s in item.serials) _SerialRow(serial: s, onLink: enabled ? () => onLink(s) : null),
        ],
      ],
    );
  }
}

/// A serial and its machine. The row links it; the machine's name opens it.
class _SerialRow extends StatelessWidget {
  const _SerialRow({required this.serial, required this.onLink});
  final PurchaseSerial serial;
  final VoidCallback? onLink;

  @override
  Widget build(BuildContext context) {
    final s = serial;
    final linked = s.machineId != null;
    final machine = Text(
      [s.clientName ?? 'Machine', if (s.machineLabel != null) s.machineLabel!].join(' · '),
      style: DesignType.elms(14, DesignLook.link, FontWeight.w400),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    return InkWell(
      onTap: onLink,
      borderRadius: BorderRadius.circular(AppRadius.xs),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(
          children: [
            Icon(
              linked ? Icons.link_rounded : Icons.link_off_rounded,
              size: 18,
              color: linked ? DesignLook.approveText : DesignLook.warnText,
            ),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (linked) const SizedBox(height: AppSpacing.xs),
                  Text(s.serialNo, style: serialStyle, maxLines: 1, overflow: TextOverflow.ellipsis),
                  if (linked)
                    InkWell(
                      onTap: s.clientId == null
                          ? null
                          : () => context.push('/clients/${s.clientId}/machine/${s.machineId}'),
                      child: Padding(padding: const EdgeInsets.only(top: 4, bottom: 8), child: machine),
                    ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Text(linked ? 'Change' : 'Link', style: DesignType.elms(14, DesignLook.link, FontWeight.w500)),
          ],
        ),
      ),
    );
  }
}

/// Checklist of the bill's unlinked serials, one set ticked to start with.
class _SetPicker extends StatefulWidget {
  const _SetPicker({required this.bill, required this.scroll});
  final PurchaseBill bill;
  final ScrollController scroll;

  @override
  State<_SetPicker> createState() => _SetPickerState();
}

class _SetPickerState extends State<_SetPicker> {
  late final Set<String> _ticked = widget.bill.nextSet().map((s) => s.id).toSet();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final items = [
      for (final i in widget.bill.items) (item: i, open: i.serials.where((s) => s.machineId == null).toList()),
    ].where((e) => e.open.isNotEmpty).toList();
    final chosen = [for (final e in items) ...e.open.where((s) => _ticked.contains(s.id))];
    final sets = widget.bill.setCount;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SheetHandle(),
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpacing.md, 0, AppSpacing.md, AppSpacing.xs),
          child: Text('Parts for one machine', style: theme.textTheme.titleMedium),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpacing.md, 0, AppSpacing.md, AppSpacing.sm),
          child: Text(
            'One of $sets sets is ticked. Change the ticks if you know which serials went into this PC.',
            style: theme.textTheme.bodySmall,
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: ListView(
            controller: widget.scroll,
            children: [
              for (final e in items) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.md, AppSpacing.md, 0),
                  child: Text(
                    '${e.item.description} · ${e.item.qty % sets == 0 ? '${e.item.qty ~/ sets} per set' : 'extra item'}',
                    style: theme.textTheme.bodySmall,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                for (final s in e.open)
                  CheckboxListTile(
                    dense: true,
                    value: _ticked.contains(s.id),
                    title: Text(s.serialNo, style: serialStyle),
                    controlAffinity: ListTileControlAffinity.leading,
                    onChanged: (v) {
                      HapticFeedback.selectionClick();
                      setState(() {
                        if (v!) {
                          _ticked.add(s.id);
                        } else {
                          _ticked.remove(s.id);
                        }
                      });
                    },
                  ),
              ],
              const SizedBox(height: AppSpacing.md),
            ],
          ),
        ),
        const Divider(height: 1),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: chosen.isEmpty ? null : () => Navigator.pop(context, chosen),
                icon: const Icon(Icons.arrow_forward_rounded, size: 20),
                label: Text('Next: choose the machine (${chosen.length} parts)'),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
