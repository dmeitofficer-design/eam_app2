// lib/features/bills/presentation/screens/bills_screen.dart
//
// Bills against challans: list, search and filters. Portal users only.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/error_formatter.dart';
import '../../../../core/utils/feedback.dart';
import '../../../../core/widgets/error_state_widget.dart';
import '../../data/models/bill.dart';
import '../../data/repositories/bills_repository.dart';
import 'bill_detail_screen.dart';
import 'bill_form_page.dart';

enum _Filter {
  all('All'),
  owed('Owed'),
  review('Awaiting approval'),
  rejected('Rejected'),
  voided('Void');

  const _Filter(this.label);
  final String label;

  bool test(Bill b) => switch (this) {
        all => true,
        owed => b.isOwed,
        review => b.isPending,
        rejected => b.isRejected,
        voided => b.isVoid,
      };
}

class BillsScreen extends StatefulWidget {
  const BillsScreen({super.key});

  @override
  State<BillsScreen> createState() => _BillsScreenState();
}

class _BillsScreenState extends State<BillsScreen> {
  List<Bill>? _bills;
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
      final list = await context.read<BillsRepository>().getBills(refresh: refresh);
      if (mounted) {
        setState(() {
          _bills = list;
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

  Future<void> _new() async {
    final id = await Navigator.of(context, rootNavigator: true)
        .push<String>(MaterialPageRoute(builder: (_) => const BillFormPage()));
    if (id == null || !mounted) return;
    await _load();
    if (!mounted) return;
    await context.push('/bills/$id');
    if (mounted) unawaited(_load());
  }

  Future<void> _open(Bill b) async {
    unawaited(HapticFeedback.selectionClick());
    await context.push('/bills/${b.id}', extra: b);
    if (mounted) unawaited(_load());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDesktop = MediaQuery.of(context).size.width >= AppConstants.tabletBreakpoint;
    final hPad = isDesktop ? AppSpacing.xl : AppSpacing.md;
    final all = _bills ?? const <Bill>[];
    final q = _query.trim().toLowerCase();
    final shown = [
      for (final b in all)
        if (_filter.test(b) && (q.isEmpty || b.searchText.contains(q))) b
    ];
    final awaiting = all.where((b) => b.isPending).length;
    final owed = all.fold(0, (s, b) => b.isOwed ? s + b.outstanding : s);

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
                        _bills == null
                            ? 'Bills against delivery challans'
                            : '${all.length} bills  ·  $awaiting awaiting approval  ·  Tk ${taka(owed)} owed',
                        style: theme.textTheme.bodyMedium,
                      )),
                      ElevatedButton.icon(
                        onPressed: _new,
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('New bill'),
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
                    onChanged: (v) => setState(() => _query = v),
                    decoration: InputDecoration(
                      hintText: 'Search bill no, customer, PO, challan, item…',
                      prefixIcon: Icon(Icons.search_rounded, color: AppColors.textTertiary, size: 20),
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
                  : _bills == null
                      ? const Center(child: CircularProgressIndicator())
                      : RefreshIndicator(
                          color: AppColors.accent,
                          backgroundColor: AppColors.surface1,
                          onRefresh: _load,
                          child: shown.isEmpty
                              ? ListView(
                                  physics: const AlwaysScrollableScrollPhysics(),
                                  children: [
                                    const SizedBox(height: 80),
                                    Icon(Icons.request_quote_rounded, size: 48, color: AppColors.surface3),
                                    const SizedBox(height: AppSpacing.sm),
                                    Text(
                                      all.isEmpty ? 'No bills yet.' : 'No bills match.',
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
                                  itemBuilder: (_, i) => _BillCard(bill: shown[i], onTap: () => _open(shown[i])),
                                ),
                        ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BillCard extends StatelessWidget {
  const _BillCard({required this.bill, required this.onTap});
  final Bill bill;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final b = bill;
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
                    Text('${b.date.day}', style: theme.textTheme.titleMedium?.copyWith(height: 1.1)),
                    Text(
                      DateFormat('MMM yy').format(b.date),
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
                      '${b.billNo}  ·  ${b.clientName}',
                      style: theme.textTheme.titleSmall?.copyWith(
                        decoration: b.isVoid ? TextDecoration.lineThrough : null,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        'Tk ${taka(b.net)}',
                        if (b.payStatus == PayStatus.partly) 'owed ${taka(b.outstanding)}',
                        if (b.challanNos.isNotEmpty) b.challanNos.join(', '),
                      ].join('  ·  '),
                      style: theme.textTheme.bodySmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              // Approved bills show what is paid; others their approval state.
              if (b.canSavePdf) PayStatusChip(bill: b) else BillStatusChip(bill: b),
            ],
          ),
        ),
      ),
    );
  }
}

class BillStatusChip extends StatelessWidget {
  const BillStatusChip({super.key, required this.bill});
  final Bill bill;

  @override
  Widget build(BuildContext context) {
    final b = bill;
    final (label, color) = b.isVoid
        ? ('Void', AppColors.textTertiary)
        : b.isPending
            ? ('Pending', AppColors.warning)
            : b.isRejected
                ? ('Rejected', AppColors.error)
                : ('Approved', AppColors.success);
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
