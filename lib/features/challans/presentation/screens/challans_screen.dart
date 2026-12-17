// lib/features/challans/presentation/screens/challans_screen.dart
//
// Delivery Challan portal: list, search and filters. Portal users only
// (store keeper, accountant, manager, admins).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:shimmer/shimmer.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/error_formatter.dart';
import '../../../../core/utils/feedback.dart';
import '../../../../core/widgets/error_state_widget.dart';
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
  final _searchCtrl = TextEditingController();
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

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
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
    final theme = Theme.of(context);
    final isDesktop = MediaQuery.of(context).size.width >= AppConstants.tabletBreakpoint;
    final hPad = isDesktop ? AppSpacing.xl : AppSpacing.md;
    final all = _challans ?? const <DeliveryChallan>[];
    final q = _query.trim().toLowerCase();
    final billed = _billed;
    String? billing(DeliveryChallan c) => billed == null ? null : c.billingLabel(billed);
    final shown = [
      for (final c in all)
        if (_filter.test(c, billing(c)) && (q.isEmpty || c.searchText.contains(q))) c,
    ];
    final awaiting = all.where((c) => c.awaitingReview).length;
    final unbilled = all.where((c) => billing(c) != null).length;
    final auth = context.watch<AuthBloc>().state;
    final superAdmin = auth is AuthAuthenticated && auth.profile.isSuperAdmin;

    return Scaffold(
      backgroundColor: AppColors.surface0,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(hPad, AppSpacing.md, hPad, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                          child: Text(
                        _challans == null
                            ? 'Delivery challans for clients'
                            : '${all.length} challans  ·  $awaiting awaiting approval',
                        style: theme.textTheme.bodyMedium,
                      )),
                      if (superAdmin)
                        IconButton(
                          tooltip: 'Reset all challans (end of testing)',
                          icon: const Icon(Icons.restart_alt_rounded, color: AppColors.error),
                          onPressed: _reset,
                        ),
                      ElevatedButton.icon(
                        onPressed: _new,
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('New challan'),
                        style: ElevatedButton.styleFrom(
                          minimumSize: const Size(0, 44),
                          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                          shape: const StadiumBorder(),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  TextField(
                    controller: _searchCtrl,
                    onChanged: (v) => setState(() => _query = v),
                    decoration: InputDecoration(
                      hintText: 'Search challan / file no, client, order no, item, serial…',
                      prefixIcon: Icon(Icons.search_rounded, color: AppColors.textTertiary, size: 20),
                      suffixIcon: _query.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.close_rounded, size: 18),
                              color: AppColors.textTertiary,
                              onPressed: () => setState(() {
                                _searchCtrl.clear();
                                _query = '';
                              }),
                            ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.xs,
                    children: [
                      for (final f in _Filter.values)
                        ChoiceChip(
                          label: Text(
                            switch (f) {
                              _Filter.review when awaiting > 0 => '${f.label} ($awaiting)',
                              _Filter.unbilled when unbilled > 0 => '${f.label} ($unbilled)',
                              _ => f.label,
                            },
                          ),
                          selected: _filter == f,
                          onSelected: (_) {
                            HapticFeedback.selectionClick();
                            setState(() => _filter = f);
                          },
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            const Divider(height: 1),
            Expanded(
              child: _error != null
                  ? ErrorStateWidget(
                      rawError: _error!,
                      onRetry: () {
                        setState(() => _error = null);
                        unawaited(_load());
                      },
                    )
                  : _challans == null
                      ? const _ShimmerList()
                      : RefreshIndicator(
                          color: AppColors.accent,
                          backgroundColor: AppColors.surface1,
                          onRefresh: _load,
                          child: shown.isEmpty
                              ? ListView(
                                  physics: const AlwaysScrollableScrollPhysics(),
                                  children: [
                                    const SizedBox(height: 80),
                                    Icon(Icons.local_shipping_rounded, size: 48, color: AppColors.surface3),
                                    const SizedBox(height: AppSpacing.sm),
                                    Text(
                                      all.isEmpty ? 'No challans yet.' : 'No challans match.',
                                      textAlign: TextAlign.center,
                                      style: theme.textTheme.bodyLarge?.copyWith(color: AppColors.textSecondary),
                                    ),
                                  ],
                                )
                              : ListView.separated(
                                  physics: const AlwaysScrollableScrollPhysics(),
                                  padding: EdgeInsets.fromLTRB(hPad, AppSpacing.md, hPad, AppSpacing.md),
                                  itemCount: shown.length,
                                  separatorBuilder: (_, __) => const SizedBox(height: AppSpacing.sm),
                                  itemBuilder: (_, i) => ChallanCard(
                                    challan: shown[i],
                                    billing: billing(shown[i]),
                                    onTap: () => _open(shown[i]),
                                  ),
                                ),
                        ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One challan in a list (also used on the client detail screen).
class ChallanCard extends StatelessWidget {
  const ChallanCard({super.key, required this.challan, required this.onTap, this.billing});
  final DeliveryChallan challan;
  final VoidCallback onTap;

  /// 'Not billed' / 'Partly billed', shown under the status.
  final String? billing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = challan;
    final summary = c.items.take(2).map((i) => i.model ?? i.description).join(', ') +
        (c.items.length > 2 ? ' +${c.items.length - 2}' : '');
    return Material(
      color: AppColors.surface1,
      borderRadius: AppRadius.card,
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadius.card,
        child: Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(borderRadius: AppRadius.card, border: Border.all(color: AppColors.surface2)),
          child: Row(
            children: [
              Container(
                width: 48,
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                decoration: BoxDecoration(color: AppColors.surface2, borderRadius: BorderRadius.circular(AppRadius.sm)),
                child: Column(
                  children: [
                    Text('${c.date.day}', style: theme.textTheme.titleMedium?.copyWith(height: 1.1)),
                    Text(
                      DateFormat('MMM yy').format(c.date),
                      style: theme.textTheme.labelSmall?.copyWith(color: AppColors.textTertiary),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${c.challanNo}  ·  ${c.clientName}',
                      style: theme.textTheme.titleSmall?.copyWith(
                        decoration: c.isVoid ? TextDecoration.lineThrough : null,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [if (c.fileNo != null) 'File ${c.fileNo}', summary].join('  ·  '),
                      style: theme.textTheme.bodySmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  ChallanStatusChip(challan: c),
                  if (billing != null) ...[
                    const SizedBox(height: 4),
                    _Tag(billing!, AppColors.warning),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ChallanStatusChip extends StatelessWidget {
  const ChallanStatusChip({super.key, required this.challan});
  final DeliveryChallan challan;

  @override
  Widget build(BuildContext context) {
    final c = challan;
    final (label, color) = c.isVoid
        ? ('Void', AppColors.textTertiary)
        : c.deleteRequested
            ? ('Delete asked', AppColors.error)
            : c.isPending
                ? ('Pending', AppColors.warning)
                : c.isRejected
                    ? ('Rejected', AppColors.error)
                    : (c.status.label, AppColors.success);
    return _Tag(label, color);
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.label, this.color);
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(AppRadius.xs),
          border: Border.all(color: color.withValues(alpha: 0.4)),
        ),
        child: Text(label, style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w700)),
      );
}

class _ShimmerList extends StatelessWidget {
  const _ShimmerList();

  @override
  Widget build(BuildContext context) => Shimmer.fromColors(
        baseColor: AppColors.surface1,
        highlightColor: AppColors.surface2,
        child: ListView.separated(
          padding: const EdgeInsets.all(AppSpacing.md),
          itemCount: 7,
          separatorBuilder: (_, __) => const SizedBox(height: AppSpacing.sm),
          itemBuilder: (_, __) => Container(
            height: 76,
            decoration: BoxDecoration(color: AppColors.surface1, borderRadius: AppRadius.card),
          ),
        ),
      );
}
