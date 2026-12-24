// lib/features/challans/presentation/screens/challans_screen.dart
//
// Delivery Challan portal: list, search and filters. Portal users only
// (store keeper, accountant, manager, admins).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/theme/design_type.dart';
import '../../../../core/utils/error_formatter.dart';
import '../../../../core/utils/feedback.dart';
import '../../../../shared/widgets/design_kit.dart';
import '../../../../shared/widgets/document_list.dart';
import '../../../approvals/presentation/delete_or_request.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../../../bills/data/repositories/bills_repository.dart';
import '../../data/models/delivery_challan.dart';
import '../../data/repositories/challans_repository.dart';
import 'challan_form_page.dart';

enum _Filter {
  all('All'),
  review('Awaiting approval'),
  unbilled('Not billed'),
  rejected('Rejected'),
  voided('Void');

  const _Filter(this.label);
  final String label;

  bool test(DeliveryChallan c, String? billing) => switch (this) {
        all => true,
        review => c.awaitingReview,
        unbilled => billing != null,
        rejected => c.isRejected,
        voided => c.isVoid,
      };
}

class ChallansScreen extends StatefulWidget {
  const ChallansScreen({super.key});

  @override
  State<ChallansScreen> createState() => _ChallansScreenState();
}

class _ChallansScreenState extends State<ChallansScreen> {
  List<DeliveryChallan>? _challans;

  /// Billed quantity by challan line id; null when it couldn't be loaded (offline).
  Map<String, int>? _billed;
  String? _error;
  String _query = '';
  _Filter _filter = _Filter.all;

  @override
  void initState() {
    super.initState();
    _load(refresh: false);
  }

  Future<void> _load({bool refresh = true}) async {
    try {
      final bills = context.read<BillsRepository>();
      final list = await context.read<ChallansRepository>().getChallans(refresh: refresh);
      // Without it the list still works, just with no billing tags.
      final billed = await bills
          .billed([
            for (final c in list)
              if (c.canSavePdf && !c.isVoid) c.id!
          ])
          .then<Map<String, int>?>((m) => {for (final e in m.entries) e.key: e.value.qty})
          .catchError((_) => null);
      if (mounted) {
        setState(() {
          _challans = list;
          _billed = billed;
          _error = null;
        });
      }
    } catch (e) {
      if (!mounted) return;
      if (_challans == null) {
        setState(() => _error = e.toString());
      } else {
        AppFeedback.error(context, ErrorFormatter.format(e));
      }
    }
  }

  Future<void> _new() async {
    final id = await Navigator.of(context, rootNavigator: true)
        .push<String>(MaterialPageRoute(builder: (_) => const ChallanFormPage()));
    if (id == null || !mounted) return;
    await _load();
    if (!mounted) return;
    await context.push('/challans/$id');
    if (mounted) unawaited(_load());
  }

  /// Super admin only: wipes the test challans and restarts at CN0001.
  Future<void> _reset() async {
    final typed = await askForText(
      context,
      title: 'Reset all challans?',
      message: 'Every CN challan is deleted for good: not to the Trash, no undo. '
          'The next challan will be CN0001. Type RESET to confirm.',
      hint: 'RESET',
      confirmLabel: 'Reset',
      destructive: true,
    );
    if (typed == null || !mounted) return;
    if (typed.trim() != 'RESET') {
      AppFeedback.warning(context, 'Nothing was deleted: type RESET to confirm.');
      return;
    }
    try {
      final n = await context.read<ChallansRepository>().resetAll();
      if (!mounted) return;
      unawaited(HapticFeedback.heavyImpact());
      AppFeedback.success(context, '$n challans deleted. The next one is CN0001.');
      await _load();
    } catch (e) {
      if (mounted) AppFeedback.error(context, ErrorFormatter.format(e));
    }
  }

  Future<void> _open(DeliveryChallan c) async {
    unawaited(HapticFeedback.selectionClick());
    await context.push('/challans/${c.id}', extra: c);
    if (mounted) unawaited(_load());
  }

  @override
  Widget build(BuildContext context) {
    final all = _challans;
    final q = _query.trim().toLowerCase();
    final billed = _billed;
    String? billing(DeliveryChallan c) => billed == null ? null : c.billingLabel(billed);
    final awaiting = all?.where((c) => c.awaitingReview).length ?? 0;
    final unbilled = all?.where((c) => billing(c) != null).length ?? 0;
    final auth = context.watch<AuthBloc>().state;
    final superAdmin = auth is AuthAuthenticated && auth.profile.isSuperAdmin;

    return DocumentListView<DeliveryChallan>(
      title: all == null || billed == null ? 'Challans' : '$unbilled to bill',
      note: all == null
          ? 'Delivery challans for clients'
          : '${all.length == 1 ? '1 challan' : '${all.length} challans'} · $awaiting awaiting approval',
      actions: [
        ElevatedButton.icon(
          onPressed: _new,
          icon: const Icon(Icons.add_rounded, size: 20),
          label: const Text('New challan'),
          style: DesignLook.pill(DesignLook.action, height: 44),
        ),
        if (superAdmin)
          PopupMenuButton<int>(
            tooltip: 'More',
            onSelected: (_) => _reset(),
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 0,
                child: Text(
                  'Reset all challans',
                  style: DesignType.elms(15, DesignLook.dangerText, FontWeight.w500),
                ),
              ),
            ],
          ),
      ],
      searchHint: 'Search challan, client, item or serial',
      onSearch: (v) => setState(() => _query = v),
      filters: [
        for (final f in _Filter.values)
          (
            label: switch (f) {
              _Filter.review when awaiting > 0 => '${f.label} ($awaiting)',
              _Filter.unbilled when unbilled > 0 => '${f.label} ($unbilled)',
              _ => f.label,
            },
            selected: _filter == f,
            onTap: () => setState(() => _filter = f),
          ),
      ],
      items: all == null
          ? null
          : [
              for (final c in all)
                if (_filter.test(c, billing(c)) && (q.isEmpty || c.searchText.contains(q))) c,
            ],
      dateOf: (c) => c.date,
      rowBuilder: (c, date) => ChallanRow(challan: c, date: date, billed: billed, onTap: () => _open(c)),
      emptyText: (all ?? const []).isEmpty ? 'No challans yet' : 'No challans match',
      error: _error,
      onRetry: () {
        setState(() => _error = null);
        unawaited(_load());
      },
      onRefresh: _load,
    );
  }
}

/// One challan in a list (also used on the client detail screen).
class ChallanRow extends StatelessWidget {
  const ChallanRow({super.key, required this.challan, required this.date, required this.onTap, this.billed});
  final DeliveryChallan challan;
  final String date;
  final VoidCallback onTap;

  /// Billed quantity by challan line id; null when not known.
  final Map<String, int>? billed;

  @override
  Widget build(BuildContext context) {
    final c = challan;
    final items = c.items.take(2).map((i) => i.model ?? i.description).join(', ') +
        (c.items.length > 2 ? ' +${c.items.length - 2}' : '');
    return DocRow(
      client: c.clientName,
      line: [c.challanNo, date, if (c.fileNo != null) 'File ${c.fileNo}'].join(' · '),
      about: items,
      statuses: challanStatuses(c, billed),
      isVoid: c.isVoid,
      onTap: onTap,
    );
  }
}

/// Where the challan stands. An approved one says how far it is billed when
/// [billed] is known, else that it is issued.
List<(String, Color)> challanStatuses(DeliveryChallan c, Map<String, int>? billed) {
  if (c.isVoid) return [('Void', DesignInk.subtitle)];
  if (c.isPending) return [('Awaiting approval', DesignLook.warnText)];
  if (c.isRejected) return [('Rejected', DesignLook.dangerText)];
  final left = billed == null ? null : c.billingLabel(billed);
  return [
    if (c.deleteRequested) ('Delete requested', DesignLook.dangerText),
    if (left != null)
      (left, DesignLook.warnText)
    else
      (billed == null ? c.status.label : 'Billed', DesignLook.approveText),
  ];
}
