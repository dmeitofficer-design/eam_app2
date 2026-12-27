// lib/features/clients/presentation/screens/clients_screen.dart

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:shimmer/shimmer.dart';
import '../../../../shared/widgets/design_kit.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/widgets/error_state_widget.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../../../config/data/repositories/config_repository.dart';
import '../../../config/presentation/bloc/config_bloc.dart';
import '../../../approvals/data/models/approval_status.dart';
import '../../../approvals/presentation/approval_widgets.dart';
import '../../data/models/hospital_client.dart';
import '../../data/repositories/clients_repository.dart';
import '../bloc/clients_bloc.dart';
import 'add_client_page.dart';
import 'client_export.dart';

class ClientsScreen extends StatefulWidget {
  const ClientsScreen({super.key});
  @override
  State<ClientsScreen> createState() => _ClientsScreenState();
}

class _ClientsScreenState extends State<ClientsScreen> {
  final _searchCtrl = TextEditingController();

  ClientsBloc get _bloc => context.read<ClientsBloc>();

  @override
  void initState() {
    super.initState();
    // Keeps the list from last time; only the first visit loads.
    _bloc.add(const ClientsFetchRequested());
    _searchCtrl.text = _bloc.state.searchQuery;
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _fetchClients({bool force = false}) => _bloc.add(ClientsFetchRequested(forceRefresh: force));

  Future<void> _refresh() async {
    _fetchClients(force: true);
    await _bloc.stream.firstWhere((s) => !s.isLoading);
  }

  void _clearAll() {
    _searchCtrl.clear();
    _bloc.add(ClientsFilterCleared());
  }

  List<String> _distinct(Iterable<String> xs) =>
      (xs.map((e) => e.trim()).where((e) => e.isNotEmpty).toSet().toList())
        ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

  List<String> _modelOptions(ClientsState s, String? type) => _distinct((s.machines ?? const [])
      .where((m) => type == null || m.machineType == type)
      .map((m) => m.brandModel),);

  void _openExport() {
    final s = _bloc.state;
    final repo = context.read<ClientsRepository>();
    showClientExportDialog(
      context,
      count: s.total,
      loadClients: _bloc.loadAllMatching,
      loadMachines: () async => s.machines ?? await repo.getMachineRows(),
      scopeLabel: s.hasActiveFilters ? 'current filters' : 'all clients',
    );
  }

  void _openAddClient() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => MultiBlocProvider(
          providers: [
            BlocProvider.value(value: _bloc),
            BlocProvider(
              create: (_) => ConfigBloc(
                repository: context.read<ConfigRepository>(),
              )..add(ConfigLoadRequested()),
            ),
          ],
          child: const AddClientPage(),
        ),
      ),
    );
  }

  void _showErrorSnackBar(String errorMessage) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          errorMessage,
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w500),
        ),
        backgroundColor: Colors.redAccent.shade700,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        action: SnackBarAction(
          label: 'RETRY',
          textColor: Colors.amberAccent,
          onPressed: () => _fetchClients(force: true),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final width = MediaQuery.of(context).size.width;
    final isDesktop = width >= AppConstants.tabletBreakpoint;
    final authState = context.watch<AuthBloc>().state;
    // Operators and managers can add too; their clients wait for approval.
    final canAdd =
        authState is AuthAuthenticated && authState.profile.canAddClients;
    final hPad = isDesktop ? AppSpacing.xl : AppSpacing.md;

    return Scaffold(
      backgroundColor: AppColors.surface0,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── Header + Search + Filters ──────────────────
            Padding(
              padding: EdgeInsets.fromLTRB(hPad, hPad, hPad, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Title · sort ··· Add Client
                  HiddenWhileTyping(
                    child: Row(
                      children: [
                        Expanded(
                          child: BlocBuilder<ClientsBloc, ClientsState>(
                            buildWhen: (p, c) =>
                                p.total != c.total || p.sort != c.sort || p.isLoading != c.isLoading,
                            builder: (context, state) => Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    _SortButton(
                                      current: state.sort,
                                      loading: state.isLoading && state.sort.needsCounts,
                                      onSelected: (s) => _bloc.add(ClientsSortChanged(s)),
                                    ),
                                  ],
                                ),
                                Text(
                                  '${state.total} facilities · ${state.sort.label}',
                                  style: theme.textTheme.bodyMedium,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        if (canAdd)
                          Tooltip(
                            message: 'Hold to download the list as Excel',
                            child: ElevatedButton.icon(
                              onPressed: _openAddClient,
                              onLongPress: _openExport,
                              icon: const Icon(Icons.add_rounded, size: 18),
                              label: const Text('Add Client'),
                              style: ElevatedButton.styleFrom(
                                minimumSize: const Size(0, 44),
                                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                                shape: const StadiumBorder(),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),

                  // Search bar
                  TextField(
                    controller: _searchCtrl,
                    onChanged: (q) => _bloc.add(ClientsSearchChanged(q)),
                    decoration: InputDecoration(
                      hintText: 'Search by name, ID, phone, location…',
                      prefixIcon: Icon(
                        Icons.search_rounded,
                        color: AppColors.textTertiary,
                        size: 20,
                      ),
                      suffixIcon: BlocBuilder<ClientsBloc, ClientsState>(
                        buildWhen: (p, c) => p.searchQuery != c.searchQuery,
                        builder: (context, state) {
                          if (state.searchQuery.isEmpty) {
                            return const SizedBox.shrink();
                          }
                          return IconButton(
                            icon: const Icon(Icons.close_rounded, size: 18),
                            color: AppColors.textTertiary,
                            onPressed: () {
                              _searchCtrl.clear();
                              _bloc.add(const ClientsSearchChanged(''));
                            },
                          );
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),

                  // Filter chips
                  BlocBuilder<ClientsBloc, ClientsState>(
                    buildWhen: (p, c) =>
                        p.machines != c.machines ||
                        p.machineTypeFilter != c.machineTypeFilter ||
                        p.modelFilter != c.modelFilter,
                    builder: (context, s) => _FilterRow(
                      onClearAll: _clearAll,
                      machineChips: [
                        _DropdownChip<String>(
                          label: s.machineTypeFilter ?? 'Machine Type',
                          isActive: s.machineTypeFilter != null,
                          items: _distinct((s.machines ?? const []).map((m) => m.machineType)),
                          itemLabel: (t) => t,
                          // Keep the model only if it is of this type.
                          onSelected: (t) => _bloc.add(ClientsMachineFilterChanged(
                            machineType: t,
                            model: _modelOptions(s, t).contains(s.modelFilter) ? s.modelFilter : null,
                          ),),
                          onCleared: () => _bloc.add(ClientsMachineFilterChanged(model: s.modelFilter)),
                        ),
                        _DropdownChip<String>(
                          label: s.modelFilter ?? 'Model',
                          isActive: s.modelFilter != null,
                          items: _modelOptions(s, s.machineTypeFilter),
                          itemLabel: (m) => m,
                          onSelected: (m) => _bloc.add(
                            ClientsMachineFilterChanged(machineType: s.machineTypeFilter, model: m),
                          ),
                          onCleared: () =>
                              _bloc.add(ClientsMachineFilterChanged(machineType: s.machineTypeFilter)),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            BlocBuilder<ClientsBloc, ClientsState>(
              buildWhen: (p, c) => p.isLoading != c.isLoading,
              // A thin bar while new results load over the old list.
              builder: (context, state) => SizedBox(
                height: 2,
                child: state.isLoading && state.clients.isNotEmpty
                    ? const LinearProgressIndicator(minHeight: 2)
                    : const Divider(height: 1),
              ),
            ),

            // ── List ──────────────────────────────────────
            Expanded(
              child: BlocConsumer<ClientsBloc, ClientsState>(
                listenWhen: (p, c) => c.error != null && p.error != c.error,
                listener: (context, state) {
                  // Errors over a list already shown go to a SnackBar.
                  if (state.clients.isNotEmpty) _showErrorSnackBar(state.error!);
                },
                builder: (context, state) {
                  if (state.isLoading && state.clients.isEmpty) {
                    return _ShimmerList();
                  }

                  // Render full error retry view when no clients are cached/available
                  if (state.error != null && state.clients.isEmpty) {
                    return ErrorStateWidget(
                      rawError: state.error!,
                      onRetry: () => _fetchClients(force: true),
                    );
                  }

                  final clients = state.clients;
                  final filtered = state.hasActiveFilters;
                  if (clients.isEmpty) {
                    return RefreshIndicator(
                      color: AppColors.accent,
                      backgroundColor: AppColors.surface1,
                      onRefresh: _refresh,
                      child: CustomScrollView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        slivers: [
                          SliverFillRemaining(
                            hasScrollBody: false,
                            child: Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.search_off_rounded,
                                      size: 48, color: AppColors.surface3,),
                                  const SizedBox(height: AppSpacing.sm),
                                  Text(
                                    filtered
                                        ? 'No clients match your filters.'
                                        : 'No clients yet.',
                                    style: theme.textTheme.bodyLarge
                                        ?.copyWith(color: AppColors.textSecondary),
                                  ),
                                  const SizedBox(height: AppSpacing.md),
                                  if (filtered)
                                    TextButton(
                                      onPressed: _clearAll,
                                      child: const Text('Clear filters'),
                                    )
                                  else if (canAdd)
                                    ElevatedButton.icon(
                                      onPressed: _openAddClient,
                                      icon: const Icon(Icons.add_rounded, size: 18),
                                      label: const Text('Add first client'),
                                      style: ElevatedButton.styleFrom(
                                        minimumSize: const Size(0, 44),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  }

                  final showStat = state.sort.needsCounts;
                  return RefreshIndicator(
                    color: AppColors.accent,
                    backgroundColor: AppColors.surface1,
                    onRefresh: _refresh,
                    // Ask for the next page about a screen before the end.
                    child: NotificationListener<ScrollNotification>(
                      onNotification: (n) {
                        if (n.metrics.axis == Axis.vertical &&
                            n.metrics.extentAfter < 600 &&
                            state.hasMore &&
                            !state.isLoadingMore) {
                          _bloc.add(const ClientsLoadMore());
                        }
                        return false;
                      },
                      child: ListView.separated(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: EdgeInsets.fromLTRB(hPad, AppSpacing.md, hPad, AppSpacing.md),
                        itemCount: clients.length + (state.hasMore ? 1 : 0),
                        separatorBuilder: (_, __) =>
                            const SizedBox(height: AppSpacing.sm),
                        itemBuilder: (_, i) {
                          if (i == clients.length) return const _LoadingMoreRow();
                          final c = clients[i];
                          return _ClientCard(
                            client: c,
                            stat: !showStat
                                ? null
                                : state.sort == ClientSort.warrantyExpired
                                    ? (count: state.stats[c.id]?.expired ?? 0, expired: true)
                                    : (count: state.stats[c.id]?.total ?? 0, expired: false),
                            onTap: () => context.push('/clients/${c.id}'),
                          );
                        },
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Spinner at the end of the list while the next page loads.
class _LoadingMoreRow extends StatelessWidget {
  const _LoadingMoreRow();

  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.symmetric(vertical: AppSpacing.md),
        child: Center(
          child: SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2)),
        ),
      );
}

// ── Filter row ───────────────────────────────────────────────

class _FilterRow extends StatelessWidget {
  const _FilterRow({required this.machineChips, required this.onClearAll});

  /// Machine type / model chips.
  final List<Widget> machineChips;
  final VoidCallback onClearAll;

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<ClientsBloc, ClientsState>(
      buildWhen: (p, c) =>
          p.divisionFilter != c.divisionFilter ||
          p.facilityTypeFilter != c.facilityTypeFilter ||
          p.hasActiveFilters != c.hasActiveFilters,
      builder: (context, state) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            _DropdownChip<DivisionType>(
              label: state.divisionFilter?.label ?? 'Division',
              isActive: state.divisionFilter != null,
              items: DivisionType.values,
              itemLabel: (d) => d.label,
              onSelected: (d) => context
                  .read<ClientsBloc>()
                  .add(ClientsDivisionFilterChanged(d)),
              onCleared: () => context
                  .read<ClientsBloc>()
                  .add(const ClientsDivisionFilterChanged(null)),
            ),
            const SizedBox(width: AppSpacing.xs),
            _DropdownChip<FacilityType>(
              label: state.facilityTypeFilter?.label ?? 'Facility Type',
              isActive: state.facilityTypeFilter != null,
              items: FacilityType.values,
              itemLabel: (f) => f.label,
              onSelected: (f) => context
                  .read<ClientsBloc>()
                  .add(ClientsFacilityFilterChanged(f)),
              onCleared: () => context
                  .read<ClientsBloc>()
                  .add(const ClientsFacilityFilterChanged(null)),
            ),
            for (final chip in machineChips) ...[
              const SizedBox(width: AppSpacing.xs),
              chip,
            ],
            if (state.hasActiveFilters) ...[
              const SizedBox(width: AppSpacing.xs),
              TextButton.icon(
                onPressed: onClearAll,
                icon: const Icon(Icons.close_rounded, size: 14),
                label: const Text('Clear all'),
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.textSecondary,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DropdownChip<T> extends StatelessWidget {
  const _DropdownChip({
    required this.label,
    required this.isActive,
    required this.items,
    required this.itemLabel,
    required this.onSelected,
    required this.onCleared,
  });

  final String label;
  final bool isActive;
  final List<T> items;
  final String Function(T) itemLabel;
  final void Function(T) onSelected;
  final VoidCallback onCleared;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () async {
        if (isActive) { onCleared(); return; }
        final result = await showModalBottomSheet<T>(
          context: context,
          isScrollControlled: true,
          backgroundColor: AppColors.surface1,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
          ),
          builder: (_) => SafeArea(
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Text(
                      label,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                  ),
                  Divider(height: 1, thickness: 1, color: AppColors.surface3),
                  ...items.asMap().entries.map((entry) {
                    final index = entry.key;
                    final item = entry.value;
                    final rowBgColor = index.isEven ? AppColors.surface4 : AppColors.surface1;

                    return DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(
                            color: AppColors.surface2,
                            width: 1.0,
                          ),
                        ),
                      ),
                      child: ListTile(
                        dense: true, 
                        tileColor: rowBgColor,
                        shape: const RoundedRectangleBorder(
                          borderRadius: BorderRadius.zero,
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.lg,
                          vertical: 2, 
                        ),
                        title: Text(
                          itemLabel(item),
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w500,
                              ),
                        ),
                        onTap: () => Navigator.pop(context, item),
                      ),
                    );
                  }),
                  const SizedBox(height: AppSpacing.md),
                ],
              ),
            ),
          ),
        );
        if (result != null) onSelected(result);
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xs,
        ),
        decoration: BoxDecoration(
          color: isActive ? AppColors.accentSurface : AppColors.surface2,
          borderRadius: AppRadius.chip,
          border: Border.all(
            color: isActive ? AppColors.accent : AppColors.surface3,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: isActive ? AppColors.accent : AppColors.textSecondary,
                fontWeight:
                    isActive ? FontWeight.w700 : FontWeight.w500,
              ),
            ),  
            const SizedBox(width: AppSpacing.xxs),
            Icon(
              isActive
                  ? Icons.close_rounded
                  : Icons.keyboard_arrow_down_rounded,
              size: 14,
              color: isActive ? AppColors.accent : AppColors.textTertiary,
            ),
          ],
        ),
      ),
    );
  }
}

// ── Client card ──────────────────────────────────────────────

class _ClientCard extends StatelessWidget {
  const _ClientCard({required this.client, required this.onTap, this.stat});
  final HospitalClient client;
  final VoidCallback onTap;

  /// Machine count (or expired-warranty count) shown while sorting by it.
  final ({int count, bool expired})? stat;

  IconData _facilityIcon(FacilityType type) {
    switch (type) {
      case FacilityType.hospital:
        return Icons.local_hospital_rounded;
      case FacilityType.clinic:
        return Icons.medical_services_rounded;
      case FacilityType.diagnosticCenter:
        return Icons.biotech_rounded;
      case FacilityType.government:
        return Icons.account_balance_rounded;
      case FacilityType.medicalCheckupCenter:
        return Icons.domain_rounded;
      case FacilityType.reseller:
        return Icons.handshake_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: AppColors.surface1,
      borderRadius: AppRadius.card,
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadius.card,
        child: Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            borderRadius: AppRadius.card,
            border: Border.all(color: AppColors.surface2),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppColors.surface2,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                ),
                child: Icon(
                  _facilityIcon(client.facilityType),
                  color: AppColors.textSecondary,
                  size: 22,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            client.clientCode.isEmpty
                                ? client.name
                                : '${client.clientCode} · ${client.name}',
                            style: theme.textTheme.titleSmall,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (client.approvalStatus != ApprovalStatus.approved) ...[
                          const SizedBox(width: AppSpacing.xs),
                          ApprovalChip(status: client.approvalStatus),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Icon(Icons.location_on_rounded,
                            size: 11, color: AppColors.textTertiary,),
                        const SizedBox(width: 2),
                        Expanded(
                          child: Text(
                            [
                              if (client.district.isNotEmpty) client.district,
                              client.division.label,
                              client.facilityType.label,
                            ].join(' · '),
                            style: theme.textTheme.bodySmall,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    if (client.genre.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        client.genre,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: AppColors.accent,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              if (stat != null) ...[
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${stat!.count}',
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: stat!.expired && stat!.count > 0 ? AppColors.error : null,
                      ),
                    ),
                    Text(
                      stat!.expired ? 'expired' : (stat!.count == 1 ? 'machine' : 'machines'),
                      style: theme.textTheme.labelSmall?.copyWith(color: AppColors.textTertiary),
                    ),
                  ],
                ),
                const SizedBox(width: AppSpacing.xs),
              ],
              Icon(Icons.chevron_right_rounded,
                  color: AppColors.textTertiary,),
            ],
          ),
        ),
      ),
    );
  }
}

/// Sort icon next to the title; the menu marks the current order.
class _SortButton extends StatelessWidget {
  const _SortButton({required this.current, required this.loading, required this.onSelected});
  final ClientSort current;
  final bool loading;
  final ValueChanged<ClientSort> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDefault = current == ClientSort.nameAsc;
    return PopupMenuButton<ClientSort>(
      tooltip: 'Sort clients',
      initialValue: current,
      onSelected: onSelected,
      position: PopupMenuPosition.under,
      icon: loading
          ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
          : Badge(
              // A dot when the list isn't in the default order.
              isLabelVisible: !isDefault,
              smallSize: 7,
              backgroundColor: AppColors.accent,
              child: Icon(Icons.sort_rounded, color: AppColors.textSecondary),
            ),
      itemBuilder: (_) => [
        PopupMenuItem<ClientSort>(
          enabled: false,
          height: 32,
          child: Text(
            'SORT BY',
            style: theme.textTheme.labelSmall?.copyWith(letterSpacing: 1.2, color: AppColors.textTertiary),
          ),
        ),
        for (final s in ClientSort.values)
          PopupMenuItem<ClientSort>(
            value: s,
            child: Row(
              children: [
                Icon(s.icon, size: 18, color: AppColors.textSecondary),
                const SizedBox(width: AppSpacing.sm),
                Expanded(child: Text(s.label)),
                if (s == current) const Icon(Icons.check_rounded, size: 18, color: AppColors.accent),
              ],
            ),
          ),
      ],
    );
  }
}

class _ShimmerList extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Shimmer.fromColors(
      baseColor: AppColors.surface1,
      highlightColor: AppColors.surface2,
      child: ListView.separated(
        padding: const EdgeInsets.all(AppSpacing.md),
        itemCount: 7,
        separatorBuilder: (_, __) =>
            const SizedBox(height: AppSpacing.sm),
        itemBuilder: (_, __) => Container(
          height: 80,
          decoration: BoxDecoration(
            color: AppColors.surface1,
            borderRadius: AppRadius.card,
          ),
        ),
      ),
    );
  }
}