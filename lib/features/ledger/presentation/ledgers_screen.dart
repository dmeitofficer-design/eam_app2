// lib/features/ledger/presentation/ledgers_screen.dart
//
// Portal > Sales > Ledger: every client's due and advance on one page, with
// search, filters and totals. A line opens that client's ledger.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/design_type.dart';
import '../../../core/utils/error_formatter.dart';
import '../../../core/utils/feedback.dart';
import '../../../shared/widgets/design_kit.dart';
import '../../auth/presentation/bloc/auth_bloc.dart';
import '../../bills/data/models/bill.dart';
import '../data/client_balance.dart';
import '../data/ledger_repository.dart';
import '../data/ledger_voucher.dart';

class LedgersScreen extends StatefulWidget {
  const LedgersScreen({super.key, this.filter = BalanceFilter.due});

  /// Where to start (the Overview's Advances card starts at advances).
  final BalanceFilter filter;

  @override
  State<LedgersScreen> createState() => _LedgersScreenState();
}

class _LedgersScreenState extends State<LedgersScreen> {
  List<ClientBalance>? _all;
  List<LedgerVoucher> _waiting = const [];
  String? _error;
  final _search = TextEditingController();
  late BalanceFilter _filter = widget.filter;
  BalanceSort _sort = BalanceSort.amount;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final repo = context.read<LedgerRepository>();
      final data = await Future.wait<Object>([repo.balances(), repo.waiting()]);
      if (mounted) {
        setState(() {
          _all = data[0] as List<ClientBalance>;
          _waiting = data[1] as List<LedgerVoucher>;
          _error = null;
        });
      }
    } catch (e) {
      if (!mounted) return;
      if (_all == null) {
        setState(() => _error = ErrorFormatter.format(e));
      } else {
        AppFeedback.error(context, ErrorFormatter.format(e));
      }
    }
  }

  Future<void> _open(ClientBalance b) async {
    unawaited(HapticFeedback.selectionClick());
    await context.push(b.clientId == null ? '/bills' : '/clients/${b.clientId}/ledger');
    if (mounted) unawaited(_load());
  }

  @override
  Widget build(BuildContext context) => DesignFormTheme(child: Builder(builder: _page));

  Widget _page(BuildContext context) {
    final theme = Theme.of(context);
    final wide = MediaQuery.sizeOf(context).width >= AppConstants.tabletBreakpoint;
    final hPad = wide ? AppSpacing.xl : AppSpacing.md;
    final all = _all ?? const <ClientBalance>[];
    final shown = pickBalances(all, _filter, _sort, _search.text);

    final top = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(hPad, AppSpacing.md, hPad, AppSpacing.xs),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              HiddenWhileTyping(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_waiting.isNotEmpty) _waitingBar(theme),
                    _summary(shown),
                    const SizedBox(height: AppSpacing.md),
                  ],
                ),
              ),
              TextField(
                controller: _search,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: 'Search client name, ID or phone',
                  prefixIcon: Icon(Icons.search_rounded, color: DesignInk.subtitle, size: 20),
                  suffixIcon: _search.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          icon: const Icon(Icons.close_rounded, size: 20),
                          color: DesignInk.subtitle,
                          onPressed: () => setState(_search.clear),
                        ),
                ),
              ),
              const SizedBox(height: AppSpacing.xxs),
              _controls(all),
              if (wide)
                Padding(
                  padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.xs, AppSpacing.md, 0),
                  child: _Cells(
                    cells: const ['Old due', 'Unpaid bills', 'Advance', 'Balance'],
                    header: true,
                    child: Text('Client', style: theme.textTheme.bodySmall),
                  ),
                ),
            ],
          ),
        ),
        Divider(height: 1, color: DesignLook.hairline),
      ],
    );
    final list = RefreshIndicator(
      onRefresh: _load,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          // Phones: the top scrolls along, or it fills all the room the keyboard leaves.
          if (!wide) SliverToBoxAdapter(child: top),
          _list(theme, shown, wide, hPad),
        ],
      ),
    );
    return Scaffold(
      backgroundColor: AppColors.surface0,
      body: SafeArea(
        child: wide
            ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [top, Expanded(child: list)])
            : list,
      ),
    );
  }

  /// How many transactions wait, and the way to them.
  Widget _waitingBar(ThemeData theme) {
    final auth = context.watch<AuthBloc>().state;
    final forMe = auth is AuthAuthenticated ? _waiting.where((v) => v.canReview(auth.profile)).length : 0;
    final n = _waiting.length;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Material(
        color: DesignLook.warnText.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.md),
          onTap: () async {
            await context.push('/ledger/waiting');
            if (mounted) unawaited(_load());
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
            child: Row(
              children: [
                Icon(Icons.hourglass_top_rounded, size: 20, color: DesignLook.warnText),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    '$n ${n == 1 ? 'transaction waits' : 'transactions wait'} for approval'
                    '${forMe == 0 ? '' : ', $forMe for you'}',
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: DesignInk.subtitle),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Totals of the lines on screen.
  Widget _summary(List<ClientBalance> shown) {
    final small = DesignType.elms(14, DesignInk.subtitle, FontWeight.w400);
    if (_all == null) return Text('Dues and advances of every client', style: small);
    Widget total(String label, int amount) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 4,
          children: [
            Text('Tk ${taka(amount)}', style: DesignType.elms(22, DesignInk.primary, FontWeight.w600)),
            Text(label, style: small),
          ],
        );
    return Wrap(
      spacing: AppSpacing.xl,
      runSpacing: AppSpacing.sm,
      children: [
        total(
            'Due · ${shown.length == 1 ? '1 client' : '${shown.length} clients'}', shown.fold(0, (s, b) => s + b.due)),
        total('Advance held', shown.fold(0, (s, b) => s + b.advance)),
      ],
    );
  }

  Widget _controls(List<ClientBalance> all) {
    final side = BorderSide(color: DesignInk.primary.withValues(alpha: 0.24));
    TextStyle label(Color color) => DesignType.elms(14, color, FontWeight.w500);
    return Wrap(
      spacing: AppSpacing.xs,
      children: [
        for (final f in BalanceFilter.values)
          ChoiceChip(
            label: Text(_all == null ? f.label : '${f.label} (${all.where(f.test).length})'),
            labelStyle: label(_filter == f ? DesignLook.link : DesignInk.primary),
            selected: _filter == f,
            showCheckmark: false,
            backgroundColor: AppColors.surface0,
            selectedColor: AppColors.accentSurface,
            side: side,
            shape: const StadiumBorder(),
            onSelected: (_) {
              HapticFeedback.selectionClick();
              setState(() => _filter = f);
            },
          ),
        PopupMenuButton<BalanceSort>(
          tooltip: 'Sort by',
          color: DesignLook.surface,
          position: PopupMenuPosition.under,
          onSelected: (s) {
            HapticFeedback.selectionClick();
            setState(() => _sort = s);
          },
          itemBuilder: (_) => [
            for (final s in BalanceSort.values)
              PopupMenuItem(
                value: s,
                height: 44,
                child: Text(s.label, style: label(s == _sort ? DesignLook.link : DesignInk.primary)),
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

  /// A sliver: the clients, or why there are none.
  Widget _list(ThemeData theme, List<ClientBalance> shown, bool wide, double hPad) {
    if (_error != null) {
      return SliverFillRemaining(
        hasScrollBody: false,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(_error!, textAlign: TextAlign.center),
            TextButton(
              onPressed: () {
                setState(() => _error = null);
                unawaited(_load());
              },
              child: const Text('Try again'),
            ),
          ],
        ),
      );
    }
    if (_all == null) {
      return const SliverFillRemaining(hasScrollBody: false, child: Center(child: CircularProgressIndicator()));
    }
    return shown.isEmpty
        ? SliverList.list(
            children: [
              const SizedBox(height: 80),
              Text(
                _search.text.trim().isNotEmpty
                    ? 'No client matches here.'
                    : _filter == BalanceFilter.advance
                        ? 'No advances held.'
                        : 'Nobody owes anything.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge,
              ),
              // To record a first due or advance for someone.
              if (_filter != BalanceFilter.all)
                Center(
                  child: TextButton(
                    onPressed: () => setState(() => _filter = BalanceFilter.all),
                    child: const Text('Look in all clients'),
                  ),
                ),
            ],
          )
        : SliverPadding(
            padding: EdgeInsets.fromLTRB(hPad, AppSpacing.md, hPad, AppSpacing.lg),
            sliver: SliverList.builder(
              itemCount: shown.length,
              // Built lazily, so each row draws its own part of the card.
              itemBuilder: (_, i) {
                final radius = BorderRadius.vertical(
                  top: i == 0 ? const Radius.circular(AppRadius.md) : Radius.zero,
                  bottom: i == shown.length - 1 ? const Radius.circular(AppRadius.md) : Radius.zero,
                );
                return Material(
                  color: DesignLook.fill,
                  borderRadius: radius,
                  child: InkWell(
                    onTap: () => _open(shown[i]),
                    borderRadius: radius,
                    child: Column(
                      children: [
                        if (i > 0) Divider(height: 1, indent: 16, endIndent: 16, color: DesignLook.hairline),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
                          child: _row(theme, shown[i], wide),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          );
  }

  Widget _row(ThemeData theme, ClientBalance b, bool wide) {
    final muted = theme.textTheme.bodySmall;
    final oldest = b.oldestDue;
    final days = oldest == null ? null : DateTime.now().difference(oldest).inDays;
    final client = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(b.name, style: theme.textTheme.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
        Text(
          b.clientId == null
              ? 'Not in the client list: see Bills'
              : [b.code, b.phone].where((s) => s.isNotEmpty).join('  ·  '),
          style: muted,
        ),
        if (oldest != null) Text('Due since ${billDate(oldest)}${days! > 0 ? ' ($days days)' : ''}', style: muted),
      ],
    );
    final balance = b.balance == 0 ? '0.00' : '${taka(b.balance.abs())} ${b.balance > 0 ? 'due' : 'advance'}';
    String amount(int v) => v == 0 ? '' : taka(v);
    if (wide) {
      return _Cells(
        cells: [
          amount(b.oldDue),
          if (b.unpaidBills == 0)
            ''
          else
            '${taka(b.billsDue)}\n${b.unpaidBills} ${b.unpaidBills == 1 ? 'bill' : 'bills'}',
          amount(b.advance),
          balance,
        ],
        child: client,
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: client),
        const SizedBox(width: AppSpacing.sm),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(balance, style: theme.textTheme.titleSmall),
            // The parts, when the balance alone hides one.
            if (b.due > 0 && b.advance > 0) ...[
              Text('Due ${taka(b.due)}', style: muted),
              Text('Advance ${taka(b.advance)}', style: muted),
            ],
          ],
        ),
      ],
    );
  }
}

/// One line of the desktop table: [child], then the amounts.
class _Cells extends StatelessWidget {
  const _Cells({required this.child, required this.cells, this.header = false});
  final Widget child;
  final List<String> cells;
  final bool header;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final style = header ? text.bodySmall : text.bodyMedium;
    return DefaultTextStyle.merge(
      style: style,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: child),
          for (final (i, c) in cells.indexed)
            SizedBox(width: i == 3 ? 180 : 130, child: Text(c, style: style, textAlign: TextAlign.right)),
        ],
      ),
    );
  }
}
