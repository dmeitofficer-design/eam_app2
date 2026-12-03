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
import '../../data/models/delivery_challan.dart';
import '../../data/repositories/challans_repository.dart';
import 'challan_form_page.dart';

enum _Filter {
  all('All'),
  review('Awaiting approval'),
  rejected('Rejected'),
  voided('Void');

  const _Filter(this.label);
  final String label;

  bool test(DeliveryChallan c) => switch (this) {
        all => true,
        review => c.awaitingReview,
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
      final list = await context.read<ChallansRepository>().getChallans(refresh: refresh);
      if (mounted) {
        setState(() {
          _challans = list;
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
    final shown = [for (final c in all) if (_filter.test(c) && (q.isEmpty || c.searchText.contains(q))) c];
    final awaiting = all.where((c) => c.awaitingReview).length;

    return Scaffold(
      backgroundColor: AppColors.surface0,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(hPad, isDesktop ? AppSpacing.xl : AppSpacing.md, hPad, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text('Delivery Challans', style: theme.textTheme.headlineLarge)),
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
                  Text(
                    _challans == null ? 'Delivery challans for clients' : '${all.length} challans  ·  $awaiting awaiting approval',
                    style: theme.textTheme.bodyMedium,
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
                          label: Text(f == _Filter.review && awaiting > 0 ? '${f.label} ($awaiting)' : f.label),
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
                                  itemBuilder: (_, i) => ChallanCard(challan: shown[i], onTap: () => _open(shown[i])),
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
  const ChallanCard({super.key, required this.challan, required this.onTap});
  final DeliveryChallan challan;
  final VoidCallback onTap;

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
                    Text(DateFormat('MMM yy').format(c.date),
                        style: theme.textTheme.labelSmall?.copyWith(color: AppColors.textTertiary),),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${c.challanNo}  ·  ${c.clientName}',
                        style: theme.textTheme.titleSmall?.copyWith(
                          decoration: c.isVoid ? TextDecoration.lineThrough : null,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,),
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
              ChallanStatusChip(challan: c),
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
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppRadius.xs),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(label, style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w700)),
    );
  }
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
