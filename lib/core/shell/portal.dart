// lib/core/shell/portal.dart
//
// The Portal: Sales (Overview, Quotation, Challans, Bills, Ledger), Purchases and
// Inventory. The sidebar picks the section; the tab row under the header
// picks the Sales page. Phones get every portal page in one tab row.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../features/auth/presentation/bloc/auth_bloc.dart';
import '../../features/bills/data/models/bill.dart';
import '../../features/bills/data/repositories/bills_repository.dart';
import '../../features/ledger/data/client_ledger.dart';
import '../../features/ledger/data/ledger_repository.dart';
import '../../shared/widgets/design_kit.dart';
import '../../shared/widgets/document_list.dart';
import '../constants/app_constants.dart';
import '../theme/app_theme.dart';
import '../theme/design_type.dart';
import '../theme/theme_controller.dart';
import '../widgets/error_state_widget.dart';

class PortalTab {
  const PortalTab(this.label, this.path);
  final String label;
  final String path;
}

const salesTabs = [
  PortalTab('Overview', '/sales'),
  PortalTab('Quotation', '/quotations'),
  PortalTab('Challans', '/challans'),
  PortalTab('Bills', '/bills'),
  PortalTab('Ledger', '/ledger'),
];
const purchasesTab = PortalTab('Purchases', '/purchases');
const inventoryTab = PortalTab('Inventory', '/inventory');

bool inSales(String location) => salesTabs.any((t) => location.startsWith(t.path));
bool inPortal(String location) =>
    inSales(location) || location.startsWith(purchasesTab.path) || location.startsWith(inventoryTab.path);

/// Where the Portal entry goes for this user.
String portalHome(BuildContext context) {
  final auth = context.read<AuthBloc>().state;
  return auth is AuthAuthenticated && !auth.profile.canUsePortal ? purchasesTab.path : salesTabs.first.path;
}

/// The Sales tab row under the header, on a Sales list page (not a detail
/// page). Same on phones; there the header title picks the Portal section.
class PortalTabs extends StatelessWidget {
  const PortalTabs({super.key, required this.location});
  final String location;

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthBloc>().state;
    if (auth is! AuthAuthenticated) return const SizedBox.shrink();
    final me = auth.profile;
    final desktop = MediaQuery.of(context).size.width >= AppConstants.tabletBreakpoint;
    final tabs = me.canUsePortal ? salesTabs : const <PortalTab>[];
    if (!tabs.any((t) => t.path == location)) return const SizedBox.shrink();
    final dark = ThemeController.isDarkMode;
    final line = dark ? AppColors.surface3 : const Color(0xFF231F20);
    return Container(
      height: desktop ? 52 : 44,
      decoration: BoxDecoration(
        color: dark ? AppColors.surface0 : Colors.white,
        border: Border(bottom: BorderSide(color: dark ? AppColors.surface2 : const Color(0xFFE6E7E8))),
      ),
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final t in tabs)
            DecoratedBox(
              decoration: BoxDecoration(
                color: t.path == location ? (dark ? AppColors.accentSurface : const Color(0xFFFBFFF4)) : null,
                border: Border(right: BorderSide(color: line)),
              ),
              child: InkWell(
                onTap: t.path == location
                    ? null
                    : () {
                        HapticFeedback.selectionClick();
                        context.go(t.path);
                      },
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: desktop ? 36 : 18),
                  child: Center(
                    child: Text(
                      t.label,
                      style: GoogleFonts.interTight(
                        fontSize: desktop ? 17 : 14.5,
                        fontWeight: t.path == location ? FontWeight.w800 : FontWeight.w600,
                        color: dark ? AppColors.textPrimary : Colors.black,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Portal sections this user can open: (label, path, open now).
List<(String, String, bool)> portalSections(BuildContext context, String location) {
  final auth = context.watch<AuthBloc>().state;
  final me = auth is AuthAuthenticated ? auth.profile : null;
  return [
    if (me?.canUsePortal ?? false) ('Sales', salesTabs.first.path, inSales(location)),
    if (me?.canManagePurchases ?? false) (purchasesTab.label, purchasesTab.path, location.startsWith(purchasesTab.path)),
    if (me?.canUsePortal ?? false) (inventoryTab.label, inventoryTab.path, location.startsWith(inventoryTab.path)),
  ];
}

/// Sales > Overview: what is owed, waiting and received, from the bills and
/// the client ledgers.
class SalesOverviewScreen extends StatefulWidget {
  const SalesOverviewScreen({super.key});

  @override
  State<SalesOverviewScreen> createState() => _SalesOverviewScreenState();
}

class _SalesOverviewScreenState extends State<SalesOverviewScreen> {
  late Future<(List<Bill>, List<LedgerEntry>)> _data = _get(refresh: false);

  Future<(List<Bill>, List<LedgerEntry>)> _get({bool refresh = true}) async {
    final data = await Future.wait([
      context.read<BillsRepository>().getBills(refresh: refresh),
      context.read<LedgerRepository>().all(refresh: refresh),
    ]);
    return (data[0] as List<Bill>, data[1] as List<LedgerEntry>);
  }

  void _open(String path) => unawaited(
        context.push(path).then((_) {
          if (mounted) setState(() => _data = _get(refresh: false));
        }),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: AppColors.surface0,
        body: FutureBuilder<(List<Bill>, List<LedgerEntry>)>(
          future: _data,
          builder: (context, s) {
            if (s.hasError) {
              return ErrorStateWidget(rawError: s.error.toString(), onRetry: () => setState(() => _data = _get()));
            }
            if (!s.hasData) return Center(child: CircularProgressIndicator(color: DesignLook.link));
            return RefreshIndicator(
              color: DesignLook.link,
              backgroundColor: AppColors.surface1,
              onRefresh: () async {
                final f = _get();
                setState(() => _data = f);
                await f;
              },
              child: _figures(context, s.data!.$1, s.data!.$2),
            );
          },
        ),
      );

  Widget _figures(BuildContext context, List<Bill> bills, List<LedgerEntry> entries) {
    final wide = MediaQuery.sizeOf(context).width >= AppConstants.tabletBreakpoint;
    final ledger = ClientLedger(entries, bills);
    final now = DateTime.now();
    final live = bills.where((b) => b.canSavePdf);
    final billed = live.where((b) => b.date.year == now.year && b.date.month == now.month);
    final unpaid = live.where((b) => b.isOwed).length;
    final waiting = bills.where((b) => b.isPending).length;
    String n(int count) => count == 1 ? '1 bill' : '$count bills';

    final owed = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _OwedCard(
          bills: ledger.billsOwed,
          oldDues: ledger.oldDueLeft,
          unpaid: '${n(unpaid)} not fully paid',
          onTap: () => _open('/ledger'),
        ),
        const SizedBox(height: AppSpacing.md),
        DesignRowCard(
          children: [
            _FigureRow(
              label: 'Awaiting approval',
              note: 'By a manager or admin',
              value: waiting == 0 ? 'None' : n(waiting),
              color: waiting == 0 ? DesignInk.subtitle : DesignLook.warnText,
              onTap: () => _open('/bills'),
            ),
          ],
        ),
      ],
    );
    final money = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(DateFormat('MMMM yyyy').format(now), style: DesignType.elms(16, DesignInk.primary, FontWeight.w500)),
        const SizedBox(height: AppSpacing.xs),
        DesignRowCard(
          children: [
            _FigureRow(
              label: 'Received',
              note: 'Payments and advances',
              value: 'Tk ${taka(receivedIn(now, entries, bills))}',
              onTap: () => _open('/bills'),
            ),
            _FigureRow(
              label: 'Billed',
              note: billed.length == 1 ? '1 approved bill' : '${billed.length} approved bills',
              value: 'Tk ${taka(billed.fold(0, (t, b) => t + b.net))}',
              onTap: () => _open('/bills'),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        Text('Held for clients', style: DesignType.elms(16, DesignInk.primary, FontWeight.w500)),
        const SizedBox(height: AppSpacing.xs),
        DesignRowCard(
          children: [
            _FigureRow(
              label: 'Advances',
              note: 'Not used on a bill yet',
              value: 'Tk ${taka(ledger.unusedAdvance)}',
              onTap: () => _open('/ledger?show=advance'),
            ),
          ],
        ),
      ],
    );

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.symmetric(horizontal: wide ? AppSpacing.xl : AppSpacing.md, vertical: AppSpacing.lg),
      children: [
        if (wide)
          Align(
            alignment: Alignment.topLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1080),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [Expanded(child: owed), const SizedBox(width: AppSpacing.lg), Expanded(child: money)],
              ),
            ),
          )
        else ...[
          owed,
          const SizedBox(height: AppSpacing.lg),
          money,
        ],
      ],
    );
  }
}

/// All that clients owe, split into unpaid bills and old dues.
class _OwedCard extends StatelessWidget {
  const _OwedCard({required this.bills, required this.oldDues, required this.unpaid, required this.onTap});

  /// Paisa.
  final int bills;
  final int oldDues;
  final String unpaid;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final small = DesignType.elms(14, DesignInk.subtitle, FontWeight.w400);
    final rest = DesignInk.subtitle;
    Widget part(Color color, String label, String note, int amount) => Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 8,
              height: 8,
              margin: const EdgeInsets.only(top: 6, right: AppSpacing.xs),
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  Text(label, style: DesignType.elms(15, DesignInk.primary, FontWeight.w500)),
                  Text(note, style: small),
                ],
              ),
            ),
            Text(
              'Tk ${taka(amount)}',
              style: DesignType.elms(15, DesignInk.primary, FontWeight.w500).copyWith(fontFeatures: tabularFigures),
            ),
          ],
        );
    return DesignCard(
      padding: EdgeInsets.zero,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Owed by clients', style: DesignType.elms(15, DesignInk.subtitle, FontWeight.w500)),
              const SizedBox(height: AppSpacing.xs),
              // Shrinks instead of wrapping when the figure is long.
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  'Tk ${taka(bills + oldDues)}',
                  style: DesignType.elms(36, DesignInk.primary, FontWeight.w600).copyWith(fontFeatures: tabularFigures),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              if (bills > 0 && oldDues > 0) ...[
                ExcludeSemantics(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LayoutBuilder(
                      builder: (_, box) => Row(
                        children: [
                          Container(
                            width: (box.maxWidth - 2) * bills / (bills + oldDues),
                            height: 8,
                            color: DesignLook.action,
                          ),
                          const SizedBox(width: 2),
                          Expanded(child: Container(height: 8, color: rest)),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
              ],
              part(DesignLook.action, 'Unpaid bills', unpaid, bills),
              if (oldDues > 0) ...[
                const SizedBox(height: AppSpacing.sm),
                part(rest, 'Old dues', 'Opening dues not paid yet', oldDues),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _FigureRow extends StatelessWidget {
  const _FigureRow({required this.label, required this.note, required this.value, required this.onTap, this.color});
  final String label;
  final String note;
  final String value;
  final Color? color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 4,
                  children: [
                    Text(label, style: DesignType.elms(16, DesignInk.primary, FontWeight.w500)),
                    Text(note, style: DesignType.elms(14, DesignInk.subtitle, FontWeight.w400)),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Text(
                value,
                style: DesignType.elms(17, color ?? DesignInk.primary, FontWeight.w600)
                    .copyWith(fontFeatures: tabularFigures),
              ),
            ],
          ),
        ),
      );
}

/// Quotation and Inventory until they are built.
class ComingSoonScreen extends StatelessWidget {
  const ComingSoonScreen({super.key, required this.what});
  final String what;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: AppColors.surface0,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.construction_rounded, size: 48, color: AppColors.surface3),
              const SizedBox(height: AppSpacing.sm),
              Text('$what is coming soon.', style: Theme.of(context).textTheme.titleMedium),
            ],
          ),
        ),
      );
}
