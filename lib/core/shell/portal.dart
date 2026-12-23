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

import '../../features/auth/presentation/bloc/auth_bloc.dart';
import '../../features/bills/data/models/bill.dart';
import '../../features/bills/data/repositories/bills_repository.dart';
import '../../features/ledger/data/client_ledger.dart';
import '../../features/ledger/data/ledger_repository.dart';
import '../../core/utils/error_formatter.dart';
import '../constants/app_constants.dart';
import '../theme/app_theme.dart';
import '../theme/theme_controller.dart';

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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: AppColors.surface0,
      body: FutureBuilder<(List<Bill>, List<LedgerEntry>)>(
        future: _data,
        builder: (context, s) {
          if (s.hasError) {
            return Center(child: Text('Could not load the sales figures: ${ErrorFormatter.format(s.error!)}'));
          }
          if (!s.hasData) return const Center(child: CircularProgressIndicator());
          final (bills, entries) = s.data!;
          final ledger = ClientLedger(entries, bills);
          final now = DateTime.now();
          bool thisMonth(DateTime d) => d.year == now.year && d.month == now.month;
          final live = bills.where((b) => b.canSavePdf);
          final cards = [
            ('Owed', 'Tk ${taka(ledger.billsOwed + ledger.oldDueLeft)}',
                '${live.where((b) => b.isOwed).length} bills not fully paid'
                    '${ledger.oldDueLeft > 0 ? ', and Tk ${taka(ledger.oldDueLeft)} old dues' : ''}', Icons.account_balance_wallet_rounded, '/ledger'),
            ('Received this month', 'Tk ${taka(receivedIn(now, entries, bills))}',
                'Payments and advances in ${_month(now)}', Icons.payments_rounded, '/bills'),
            ('Advances held', 'Tk ${taka(ledger.unusedAdvance)}', 'Received, not used on a bill yet',
                Icons.savings_rounded, '/ledger?show=advance'),
            ('Billed this month', 'Tk ${taka(live.where((b) => thisMonth(b.date)).fold(0, (t, b) => t + b.net))}',
                '${live.where((b) => thisMonth(b.date)).length} approved bills', Icons.request_quote_rounded, '/bills'),
            ('Awaiting approval', '${bills.where((b) => b.isPending).length}', 'Bills waiting for a manager or admin',
                Icons.hourglass_top_rounded, '/bills'),
          ];
          return RefreshIndicator(
            onRefresh: () async {
              final f = _get();
              setState(() => _data = f);
              await f;
            },
            child: ListView(
              padding: const EdgeInsets.all(AppSpacing.lg),
              children: [
                Wrap(
                  spacing: AppSpacing.md,
                  runSpacing: AppSpacing.md,
                  children: [
                    for (final (label, value, note, icon, path) in cards)
                      SizedBox(
                        width: 260,
                        child: Material(
                          color: AppColors.surface1,
                          borderRadius: AppRadius.card,
                          child: InkWell(
                            borderRadius: AppRadius.card,
                            onTap: () => unawaited(context.push(path).then((_) {
                              if (mounted) setState(() => _data = _get(refresh: false));
                            }),),
                            child: Container(
                              padding: const EdgeInsets.all(AppSpacing.md),
                              decoration: BoxDecoration(
                                borderRadius: AppRadius.card,
                                border: Border.all(color: AppColors.surface2),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Icon(icon, color: AppColors.accent),
                                  const SizedBox(height: AppSpacing.sm),
                                  Text(label, style: theme.textTheme.labelLarge),
                                  Text(value, style: theme.textTheme.headlineSmall),
                                  Text(note, style: theme.textTheme.bodySmall),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  static String _month(DateTime d) => const [
        'January', 'February', 'March', 'April', 'May', 'June',
        'July', 'August', 'September', 'October', 'November', 'December',
      ][d.month - 1];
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
