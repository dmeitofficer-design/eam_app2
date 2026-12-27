// lib/features/clients/presentation/screens/clients_screen.dart

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import '../../../../shared/widgets/client_tag.dart';
import '../../../../shared/widgets/design_kit.dart';
import '../../../../shared/widgets/document_list.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/design_type.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/widgets/error_state_widget.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../../../config/data/repositories/config_repository.dart';
import '../../../config/presentation/bloc/config_bloc.dart';
import '../../../approvals/data/models/approval_status.dart';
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

  List<String> _distinct(Iterable<String> xs) => (xs.map((e) => e.trim()).where((e) => e.isNotEmpty).toSet().toList())
    ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

  List<String> _modelOptions(ClientsState s, String? type) => _distinct(
        (s.machines ?? const []).where((m) => type == null || m.machineType == type).map((m) => m.brandModel),
      );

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
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(errorMessage, style: DesignType.elms(15, Colors.white, FontWeight.w500)),
          backgroundColor: DesignLook.destroy,
          behavior: SnackBarBehavior.floating,
          action: SnackBarAction(
            label: 'Retry',
            textColor: Colors.white,
            onPressed: () => _fetchClients(force: true),
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final isDesktop = MediaQuery.sizeOf(context).width >= AppConstants.tabletBreakpoint;
    final authState = context.watch<AuthBloc>().state;
    // Operators and managers can add too; their clients wait for approval.
    final canAdd = authState is AuthAuthenticated && authState.profile.canAddClients;
    final hPad = isDesktop ? AppSpacing.xl : AppSpacing.md;

    return Scaffold(
      backgroundColor: AppColors.surface0,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── Header + Search + Filters ──────────────────
            Padding(
              padding: EdgeInsets.fromLTRB(hPad, AppSpacing.md, hPad, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Count ··· Add client
                  HiddenWhileTyping(
                    child: Row(
                      children: [
                        Expanded(
                          child: BlocBuilder<ClientsBloc, ClientsState>(
                            buildWhen: (p, c) => p.total != c.total || p.hasActiveFilters != c.hasActiveFilters,
                            builder: (context, state) => Text(
                              '${state.total} ${state.total == 1 ? 'client' : 'clients'}'
                              '${state.hasActiveFilters ? ' found' : ''}',
                              style: DesignType.elms(22, DesignInk.primary, FontWeight.w600)
                                  .copyWith(fontFeatures: tabularFigures),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                        if (canAdd)
                          // The Excel download is hidden behind a hold on purpose.
                          Tooltip(
                            message: 'Hold to download the list as Excel',
                            child: ElevatedButton.icon(
                              onPressed: _openAddClient,
                              onLongPress: _openExport,
                              icon: const Icon(Icons.add_rounded, size: 20),
                              label: const Text('Add client'),
                              style: DesignLook.pill(DesignLook.action, height: 44),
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
                    style: designFieldText,
                    decoration: InputDecoration(
                      hintText: 'Search name, ID, phone or place',
                      hintStyle: DesignType.elms(15, DesignInk.subtitle, FontWeight.w400),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: AppRadius.inputField,
                        borderSide: BorderSide(color: DesignLook.link, width: 1.5),
                      ),
                      prefixIcon: Icon(Icons.search_rounded, color: DesignInk.subtitle, size: 20),
                      suffixIcon: BlocBuilder<ClientsBloc, ClientsState>(
                        buildWhen: (p, c) => p.searchQuery != c.searchQuery,
                        builder: (context, state) {
                          if (state.searchQuery.isEmpty) {
                            return const SizedBox.shrink();
                          }
                          return IconButton(
                            tooltip: 'Clear search',
                            icon: const Icon(Icons.close_rounded, size: 20),
                            color: DesignInk.subtitle,
                            onPressed: () {
                              _searchCtrl.clear();
                              _bloc.add(const ClientsSearchChanged(''));
                            },
                          );
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Sort and filters
            BlocBuilder<ClientsBloc, ClientsState>(
              buildWhen: (p, c) =>
                  p.machines != c.machines ||
                  p.machineTypeFilter != c.machineTypeFilter ||
                  p.modelFilter != c.modelFilter ||
                  p.divisionFilter != c.divisionFilter ||
                  p.facilityTypeFilter != c.facilityTypeFilter ||
                  p.hasActiveFilters != c.hasActiveFilters ||
                  p.sort != c.sort,
              builder: (context, s) => SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.symmetric(horizontal: hPad, vertical: AppSpacing.xxs),
                child: Row(
                  spacing: AppSpacing.xs,
                  children: [
                    _SortChip(current: s.sort, onSelected: (v) => _bloc.add(ClientsSortChanged(v))),
                    _FilterChip<DivisionType>(
                      name: 'Division',
                      value: s.divisionFilter,
                      items: DivisionType.values,
                      itemLabel: (d) => d.label,
                      onChanged: (d) => _bloc.add(ClientsDivisionFilterChanged(d)),
                    ),
                    _FilterChip<FacilityType>(
                      name: 'Facility type',
                      value: s.facilityTypeFilter,
                      items: FacilityType.values,
                      itemLabel: (f) => f.title,
                      onChanged: (f) => _bloc.add(ClientsFacilityFilterChanged(f)),
                    ),
                    _FilterChip<String>(
                      name: 'Machine type',
                      value: s.machineTypeFilter,
                      items: _distinct((s.machines ?? const []).map((m) => m.machineType)),
                      itemLabel: (t) => t,
                      onChanged: (t) => _bloc.add(
                        ClientsMachineFilterChanged(
                          machineType: t,
                          // Keep the model only if it is of this type.
                          model: t == null || _modelOptions(s, t).contains(s.modelFilter) ? s.modelFilter : null,
                        ),
                      ),
                    ),
                    _FilterChip<String>(
                      name: 'Model',
                      value: s.modelFilter,
                      items: _modelOptions(s, s.machineTypeFilter),
                      itemLabel: (m) => m,
                      onChanged: (m) =>
                          _bloc.add(ClientsMachineFilterChanged(machineType: s.machineTypeFilter, model: m)),
                    ),
                    if (s.hasActiveFilters)
                      TextButton(
                        onPressed: _clearAll,
                        style: TextButton.styleFrom(
                          foregroundColor: DesignLook.link,
                          textStyle: DesignType.elms(14, DesignLook.link, FontWeight.w500),
                        ),
                        child: const Text('Clear all'),
                      ),
                  ],
                ),
              ),
            ),
            BlocBuilder<ClientsBloc, ClientsState>(
              buildWhen: (p, c) => p.isLoading != c.isLoading,
              // A thin bar while new results load over the old list.
              builder: (context, state) => SizedBox(
                height: 2,
                child: state.isLoading && state.clients.isNotEmpty
                    ? LinearProgressIndicator(minHeight: 2, color: DesignLook.link)
                    : Divider(height: 1, color: DesignLook.hairline),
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
                    return Center(child: CircularProgressIndicator(color: DesignLook.link));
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
                      color: DesignLook.link,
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
                                  Text(
                                    filtered ? 'No clients match' : 'No clients yet',
                                    style: DesignType.elms(16, DesignInk.subtitle, FontWeight.w400),
                                  ),
                                  if (filtered)
                                    TextButton(
                                      onPressed: _clearAll,
                                      style: TextButton.styleFrom(foregroundColor: DesignLook.link),
                                      child: const Text('Clear filters'),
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
                    color: DesignLook.link,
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
                      child: ListView.builder(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: EdgeInsets.fromLTRB(hPad, AppSpacing.md, hPad, AppSpacing.lg),
                        itemCount: clients.length + (state.hasMore ? 1 : 0),
                        // Built lazily, so each row draws its own part of the card.
                        itemBuilder: (_, i) {
                          if (i == clients.length) return const _LoadingMoreRow();
                          final c = clients[i];
                          const corner = Radius.circular(AppRadius.md);
                          return Material(
                            color: DesignLook.fill,
                            clipBehavior: Clip.antiAlias,
                            borderRadius: BorderRadius.vertical(
                              top: i == 0 ? corner : Radius.zero,
                              bottom: i == clients.length - 1 ? corner : Radius.zero,
                            ),
                            child: Column(
                              children: [
                                if (i > 0) Divider(height: 1, indent: 16, endIndent: 16, color: DesignLook.hairline),
                                _ClientRow(
                                  client: c,
                                  status: !showStat
                                      ? null
                                      : state.sort == ClientSort.warrantyExpired
                                          ? _expired(state.stats[c.id]?.expired ?? 0)
                                          : _installed(state.stats[c.id]?.total ?? 0),
                                  onTap: () => context.push('/clients/${c.id}'),
                                ),
                              ],
                            ),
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

(String, Color) _expired(int n) => ('$n expired', n > 0 ? DesignLook.dangerText : DesignInk.subtitle);

(String, Color) _installed(int n) => (n == 1 ? '1 machine' : '$n machines', DesignInk.primary);

// ── Sort and filter chips ────────────────────────────────────

BorderSide get _chipEdge => BorderSide(color: DesignInk.primary.withValues(alpha: 0.24));
TextStyle _chipText(Color color) => DesignType.elms(14, color, FontWeight.w500);

class _SortChip extends StatelessWidget {
  const _SortChip({required this.current, required this.onSelected});
  final ClientSort current;
  final ValueChanged<ClientSort> onSelected;

  @override
  Widget build(BuildContext context) => PopupMenuButton<ClientSort>(
        tooltip: 'Sort by',
        color: DesignLook.surface,
        position: PopupMenuPosition.under,
        onSelected: onSelected,
        itemBuilder: (_) => [
          for (final s in ClientSort.values)
            PopupMenuItem(
              value: s,
              height: 44,
              child: Text(s.label, style: _chipText(s == current ? DesignLook.link : DesignInk.primary)),
            ),
        ],
        child: Chip(
          avatar: Icon(Icons.sort_rounded, size: 18, color: DesignInk.subtitle),
          label: Text(current.label),
          labelStyle: _chipText(DesignInk.primary),
          backgroundColor: AppColors.surface0,
          side: _chipEdge,
          shape: const StadiumBorder(),
        ),
      );
}

/// Opens a list of [items]; once one is chosen, a tap clears it.
class _FilterChip<T> extends StatelessWidget {
  const _FilterChip({
    required this.name,
    required this.value,
    required this.items,
    required this.itemLabel,
    required this.onChanged,
  });

  final String name;
  final T? value;
  final List<T> items;
  final String Function(T) itemLabel;
  final ValueChanged<T?> onChanged;

  Future<void> _pick(BuildContext context) async {
    final picked = await showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      backgroundColor: DesignLook.surface,
      builder: (_) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.xs, AppSpacing.md, AppSpacing.xs),
              child: Text(name, style: DesignType.elms(18, DesignInk.primary, FontWeight.w600)),
            ),
            for (final item in items)
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                title: Text(itemLabel(item), style: DesignType.elms(16, DesignInk.primary, FontWeight.w400)),
                onTap: () => Navigator.pop(context, item),
              ),
          ],
        ),
      ),
    );
    if (picked != null) onChanged(picked);
  }

  @override
  Widget build(BuildContext context) {
    final v = value;
    final color = v == null ? DesignInk.primary : DesignLook.link;
    return ActionChip(
      tooltip: v == null ? name : 'Clear ${name.toLowerCase()}',
      onPressed: () => v == null ? _pick(context) : onChanged(null),
      label: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: AppSpacing.xxs,
        children: [
          Text(v == null ? name : itemLabel(v)),
          Icon(v == null ? Icons.keyboard_arrow_down_rounded : Icons.close_rounded, size: 18, color: color),
        ],
      ),
      labelStyle: _chipText(color),
      backgroundColor: v == null ? AppColors.surface0 : AppColors.accentSurface,
      side: v == null ? _chipEdge : BorderSide(color: color),
      shape: const StadiumBorder(),
    );
  }
}

// ── Client row ───────────────────────────────────────────────

class _ClientRow extends StatelessWidget {
  const _ClientRow({required this.client, required this.onTap, this.status});
  final HospitalClient client;
  final VoidCallback onTap;

  /// Machine count (or expired warranties) shown while sorting by it.
  final (String, Color)? status;

  @override
  Widget build(BuildContext context) {
    final c = client;
    final wide = MediaQuery.sizeOf(context).width >= AppConstants.tabletBreakpoint;
    final small = DesignType.elms(14, DesignInk.subtitle, FontWeight.w400);
    final kind = [c.facilityType.title, if (c.genre.isNotEmpty) c.genre].join(' · ');
    // The division is left out on phones when the district says enough.
    final where = wide ? c.place : '${c.district.isEmpty ? c.division.label : c.district} · $kind';
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
        child: Row(
          children: [
            Expanded(
              flex: 3,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 6,
                children: [
                  Text(
                    c.name,
                    style: DesignType.elms(16, DesignInk.primary, FontWeight.w500),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Row(
                    children: [
                      if (c.clientCode.isNotEmpty) ...[
                        ClientTag(c.clientCode),
                        const SizedBox(width: AppSpacing.xs),
                      ],
                      Expanded(child: Text(where, style: small, maxLines: 1, overflow: TextOverflow.ellipsis)),
                    ],
                  ),
                ],
              ),
            ),
            if (wide) ...[
              const SizedBox(width: AppSpacing.md),
              Expanded(flex: 2, child: Text(kind, style: DesignType.elms(15, DesignInk.primary, FontWeight.w400))),
            ],
            if (wide || status != null || c.approvalStatus != ApprovalStatus.approved) ...[
              const SizedBox(width: AppSpacing.md),
              ConstrainedBox(
                // One width on desktop, so the middle column lines up.
                constraints: BoxConstraints(minWidth: wide ? 120 : 0, maxWidth: 120),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  spacing: 4,
                  children: [
                    if (c.approvalStatus == ApprovalStatus.pending) DocStatus(('Pending', DesignLook.warnText)),
                    if (c.approvalStatus == ApprovalStatus.rejected) DocStatus(('Rejected', DesignLook.dangerText)),
                    if (status != null) DocStatus(status!),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
