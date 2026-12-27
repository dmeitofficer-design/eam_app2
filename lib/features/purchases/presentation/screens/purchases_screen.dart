// lib/features/purchases/presentation/screens/purchases_screen.dart
//
// Admin / accountant list of vendor bills (PCs and parts sent with machines).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:shimmer/shimmer.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/design_type.dart';
import '../../../../core/utils/error_formatter.dart';
import '../../../../core/utils/feedback.dart';
import '../../../../core/widgets/error_state_widget.dart';
import '../../../../shared/widgets/design_kit.dart';
import '../../data/models/purchase_bill.dart';
import '../../data/repositories/purchases_repository.dart';
import '../widgets/purchase_widgets.dart';
import 'add_bill_flow.dart';

class PurchasesScreen extends StatefulWidget {
  const PurchasesScreen({super.key});

  @override
  State<PurchasesScreen> createState() => _PurchasesScreenState();
}

class _PurchasesScreenState extends State<PurchasesScreen> {
  final _searchCtrl = TextEditingController();
  List<PurchaseBill>? _bills;
  String? _error;
  String _query = '';
  bool _unassignedOnly = false;
  BillSort _sort = BillSort.newest;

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

  /// Keeps the current list on screen while refreshing.
  Future<void> _load({bool refresh = true}) async {
    try {
      final bills = await context.read<PurchasesRepository>().getBills(refresh: refresh);
      if (mounted) {
        setState(() {
          _bills = bills;
          _error = null;
        });
      }
    } catch (e) {
      if (!mounted) return;
      if (_bills == null) {
        setState(() => _error = e.toString());
      } else {
        AppFeedback.error(context, ErrorFormatter.format(e));
      }
    }
  }

  /// Manual / OCR / AI-fill, then open the saved bill to link its parts.
  Future<void> _addBill() async {
    final id = await startAddBill(context);
    if (id == null || !mounted) return;
    await _load();
    if (!mounted) return;
    await context.push('/purchases/$id');
    if (mounted) unawaited(_load());
  }

  Future<void> _open(PurchaseBill bill) async {
    unawaited(HapticFeedback.selectionClick());
    await context.push('/purchases/${bill.id}', extra: bill);
    if (mounted) unawaited(_load()); // links may have changed
  }

  @override
  Widget build(BuildContext context) {
    final isDesktop = MediaQuery.of(context).size.width >= AppConstants.tabletBreakpoint;
    final hPad = isDesktop ? AppSpacing.xl : AppSpacing.md;
    final bills = _bills;
    final q = _query.trim().toLowerCase();
    final shown = (bills ?? [])
        .where((b) => (!_unassignedOnly || b.unassignedCount > 0) && (q.isEmpty || b.searchText.contains(q)))
        .toList()
      ..sort(_sort.compare);

    return Scaffold(
      backgroundColor: AppColors.surface0,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(hPad, AppSpacing.md, hPad, AppSpacing.xs),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  HiddenWhileTyping(
                    child: Row(
                      children: [
                        Expanded(child: _summary(bills)),
                        const SizedBox(width: AppSpacing.sm),
                        ElevatedButton.icon(
                          onPressed: _addBill,
                          icon: const Icon(Icons.add_rounded, size: 20),
                          label: const Text('Add bill'),
                          style: DesignLook.pill(DesignLook.action, height: 44),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  TextField(
                    controller: _searchCtrl,
                    onChanged: (v) => setState(() => _query = v),
                    style: designFieldText,
                    decoration: InputDecoration(
                      hintText: 'Search bill, item or serial',
                      hintStyle: DesignType.elms(15, DesignInk.subtitle, FontWeight.w400),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: AppRadius.inputField,
                        borderSide: BorderSide(color: DesignLook.link, width: 1.5),
                      ),
                      prefixIcon: Icon(Icons.search_rounded, color: DesignInk.subtitle, size: 20),
                      suffixIcon: _query.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Clear search',
                              icon: const Icon(Icons.close_rounded, size: 20),
                              color: DesignInk.subtitle,
                              onPressed: () => setState(() {
                                _searchCtrl.clear();
                                _query = '';
                              }),
                            ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xxs),
                  _controls(),
                ],
              ),
            ),
            Divider(height: 1, color: DesignLook.hairline),
            Expanded(
              child: _error != null
                  ? ErrorStateWidget(
                      rawError: _error!,
                      onRetry: () {
                        setState(() => _error = null);
                        unawaited(_load());
                      },
                    )
                  : bills == null
                      ? _ShimmerList(hPad: hPad)
                      : RefreshIndicator(
                          color: DesignLook.link,
                          backgroundColor: AppColors.surface1,
                          onRefresh: _load,
                          child: shown.isEmpty
                              ? CustomScrollView(
                                  physics: const AlwaysScrollableScrollPhysics(),
                                  slivers: [
                                    SliverFillRemaining(
                                      hasScrollBody: false,
                                      child: Center(
                                        child: Text(
                                          bills.isEmpty ? 'No purchase bills yet' : 'No bills match',
                                          style: DesignType.elms(16, DesignInk.subtitle, FontWeight.w400),
                                        ),
                                      ),
                                    ),
                                  ],
                                )
                              : _list(shown, hPad, isDesktop),
                        ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _summary(List<PurchaseBill>? bills) {
    final small = DesignType.elms(14, DesignInk.subtitle, FontWeight.w400);
    if (bills == null || bills.isEmpty) return Text('Vendor bills for PCs and parts', style: small);
    final total = bills.fold<double>(0, (n, b) => n + b.total);
    final unlinked = bills.fold<int>(0, (n, b) => n + b.unassignedCount);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          formatTaka(total),
          style: DesignType.elms(22, DesignInk.primary, FontWeight.w600).copyWith(fontFeatures: _tabular),
        ),
        const SizedBox(height: 4),
        Text(
          '${bills.length == 1 ? '1 bill' : '${bills.length} bills'} · '
          '${unlinked == 1 ? '1 part' : '$unlinked parts'} not linked',
          style: small,
        ),
      ],
    );
  }

  /// The filter and the sort, as a matching pair of chips.
  Widget _controls() {
    final side = BorderSide(color: DesignInk.primary.withValues(alpha: 0.24));
    TextStyle label(Color color) => DesignType.elms(14, color, FontWeight.w500);
    // Wrap: with large text the sort drops below the filter.
    return Wrap(
      spacing: AppSpacing.xs,
      children: [
        FilterChip(
          label: const Text('Has unlinked parts'),
          labelStyle: label(_unassignedOnly ? DesignLook.link : DesignInk.primary),
          selected: _unassignedOnly,
          checkmarkColor: DesignLook.link,
          backgroundColor: AppColors.surface0,
          selectedColor: AppColors.accentSurface,
          side: side,
          shape: const StadiumBorder(),
          onSelected: (v) {
            HapticFeedback.selectionClick();
            setState(() => _unassignedOnly = v);
          },
        ),
        PopupMenuButton<BillSort>(
          tooltip: 'Sort by',
          color: DesignLook.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
            side: BorderSide(color: DesignLook.hairline),
          ),
          position: PopupMenuPosition.under,
          onSelected: (s) {
            HapticFeedback.selectionClick();
            setState(() => _sort = s);
          },
          itemBuilder: (_) => [
            for (final s in BillSort.values)
              PopupMenuItem(
                value: s,
                height: 44,
                child: Row(
                  children: [
                    Expanded(child: Text(s.label, style: label(s == _sort ? DesignLook.link : DesignInk.primary))),
                    const SizedBox(width: AppSpacing.md),
                    if (s == _sort)
                      Icon(Icons.check_rounded, size: 18, color: DesignLook.link, semanticLabel: 'Selected'),
                  ],
                ),
              ),
          ],
          child: Chip(
            avatar: Icon(Icons.sort_rounded, size: 18, color: DesignInk.subtitle),
            label: Text(_sort.label),
            labelStyle: label(DesignInk.primary),
            backgroundColor: AppColors.surface0,
            side: side,
            shape: const StadiumBorder(),
          ),
        ),
      ],
    );
  }

  /// One card per month when sorted by date, else a single card. Rows are
  /// built lazily, so each one draws its own part of the card.
  Widget _list(List<PurchaseBill> shown, double hPad, bool wide) {
    final byMonth = _sort == BillSort.newest || _sort == BillSort.oldest;
    bool sameCard(int a, int b) =>
        b >= 0 &&
        b < shown.length &&
        (!byMonth ||
            shown[a].billDate.year == shown[b].billDate.year && shown[a].billDate.month == shown[b].billDate.month);
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(hPad, AppSpacing.md, hPad, AppSpacing.lg),
      itemCount: shown.length,
      itemBuilder: (_, i) {
        final bill = shown[i];
        final first = !sameCard(i, i - 1);
        final row = _BillRow(
          bill: bill,
          first: first,
          last: !sameCard(i, i + 1),
          date: DateFormat(byMonth ? 'd MMM' : 'd MMM yyyy').format(bill.billDate),
          wide: wide,
          onTap: () => _open(bill),
        );
        if (!byMonth || !first) return row;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.only(top: i == 0 ? 0 : AppSpacing.lg, bottom: AppSpacing.xs),
              child: Text(
                DateFormat('MMMM yyyy').format(bill.billDate),
                style: DesignType.elms(16, DesignInk.primary, FontWeight.w500),
              ),
            ),
            row,
          ],
        );
      },
    );
  }
}

const _tabular = [FontFeature.tabularFigures()];

class _BillRow extends StatelessWidget {
  const _BillRow({
    required this.bill,
    required this.first,
    required this.last,
    required this.date,
    required this.wide,
    required this.onTap,
  });

  final PurchaseBill bill;

  /// Position in its card: rounds the corners and places the divider.
  final bool first;
  final bool last;
  final String date;

  /// Desktop: the item gets its own column, with the seller's bill number.
  final bool wide;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final small = DesignType.elms(14, DesignInk.subtitle, FontWeight.w400);
    final note = bill.notes?.split('\n').first;
    final summary = (note != null && note.isNotEmpty) ? note : bill.items.take(2).map((i) => i.description).join(', ');
    final serials = bill.serials.length;
    final linked = serials - bill.unassignedCount;
    final radius = BorderRadius.vertical(
      top: first ? const Radius.circular(AppRadius.md) : Radius.zero,
      bottom: last ? const Radius.circular(AppRadius.md) : Radius.zero,
    );
    Widget line(String text, TextStyle style) =>
        Text(text, style: style, maxLines: 1, overflow: TextOverflow.ellipsis);

    return Material(
      color: DesignLook.fill,
      borderRadius: radius,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: Column(
          children: [
            if (!first) Divider(height: 1, indent: 16, endIndent: 16, color: DesignLook.hairline),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 4,
                          children: [
                            line(
                              bill.vendor.isEmpty ? 'No vendor' : bill.vendor,
                              DesignType.elms(16, DesignInk.primary, FontWeight.w500),
                            ),
                            line('${bill.displayNo} · $date', small),
                          ],
                        ),
                      ),
                      const SizedBox(width: AppSpacing.md),
                      if (wide) ...[
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 4,
                            children: [
                              line(summary, DesignType.elms(16, DesignInk.primary, FontWeight.w400)),
                              line('Bill ${bill.billNo}', small),
                            ],
                          ),
                        ),
                        const SizedBox(width: AppSpacing.md),
                      ],
                      ConstrainedBox(
                        // One width on desktop, so the item column lines up.
                        constraints: BoxConstraints(minWidth: wide ? 160 : 0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          spacing: 4,
                          children: [
                            Text(
                              formatTaka(bill.total),
                              style: DesignType.elms(16, DesignInk.primary, FontWeight.w600).copyWith(fontFeatures: _tabular),
                            ),
                            Text(
                              serials == 0 ? 'No serials' : '$linked of $serials linked',
                              style: small.copyWith(
                                color: serials == 0
                                    ? DesignInk.subtitle
                                    : linked == serials
                                        ? DesignLook.approveText
                                        : DesignLook.warnText,
                                fontFeatures: _tabular,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (!wide && summary.isNotEmpty) line(summary, small),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ShimmerList extends StatelessWidget {
  const _ShimmerList({required this.hPad});
  final double hPad;

  @override
  Widget build(BuildContext context) {
    return Shimmer.fromColors(
      baseColor: AppColors.surface1,
      highlightColor: AppColors.surface2,
      child: ListView.separated(
        padding: EdgeInsets.symmetric(horizontal: hPad, vertical: AppSpacing.md),
        itemCount: 7,
        separatorBuilder: (_, __) => const SizedBox(height: AppSpacing.xs),
        itemBuilder: (_, __) => Container(
          height: 76,
          decoration: BoxDecoration(color: AppColors.surface1, borderRadius: BorderRadius.circular(AppRadius.md)),
        ),
      ),
    );
  }
}
