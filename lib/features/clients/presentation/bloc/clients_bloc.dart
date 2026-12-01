// lib/features/clients/presentation/bloc/clients_bloc.dart
//
// The client list, loaded a page at a time as the user scrolls. Name and
// date orders come straight from the server; machine-based orders and
// filters first rank a light id list, then load those ids page by page.

import 'package:equatable/equatable.dart';
import 'package:flutter/material.dart' show IconData, Icons;
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/utils/error_formatter.dart';
import '../../data/models/hospital_client.dart';
import '../../data/repositories/clients_repository.dart';

/// Client list orders offered by the sort menu.
enum ClientSort {
  newest('Last added', Icons.schedule_rounded),
  oldest('First added', Icons.history_rounded),
  nameAsc('Name A–Z', Icons.sort_by_alpha_rounded),
  nameDesc('Name Z–A', Icons.sort_by_alpha_rounded),
  mostInstalls('Most installations', Icons.trending_up_rounded),
  fewestInstalls('Fewest installations', Icons.trending_down_rounded),
  warrantyExpired('Warranty expired', Icons.gpp_bad_rounded);

  const ClientSort(this.label, this.icon);
  final String label;
  final IconData icon;

  bool get needsCounts => this == mostInstalls || this == fewestInstalls || this == warrantyExpired;
}

typedef MachineStats = Map<String, ({int total, int expired})>;

// ── Events ──────────────────────────────────────────────────

abstract class ClientsEvent extends Equatable {
  @override List<Object?> get props => [];
  const ClientsEvent();
}

/// Loads the first page; without [forceRefresh] a list already loaded stays.
class ClientsFetchRequested extends ClientsEvent {
  final bool forceRefresh;
  const ClientsFetchRequested({this.forceRefresh = false});
  @override
  List<Object?> get props => [forceRefresh];
}

/// The user scrolled near the end of what is loaded.
class ClientsLoadMore extends ClientsEvent {
  const ClientsLoadMore();
}

class ClientsSearchChanged extends ClientsEvent {
  final String query;
  const ClientsSearchChanged(this.query);
  @override List<Object?> get props => [query];
}

class ClientsDivisionFilterChanged extends ClientsEvent {
  final DivisionType? division;
  const ClientsDivisionFilterChanged(this.division);
  @override List<Object?> get props => [division];
}

class ClientsFacilityFilterChanged extends ClientsEvent {
  final FacilityType? facilityType;
  const ClientsFacilityFilterChanged(this.facilityType);
  @override List<Object?> get props => [facilityType];
}

class ClientsMachineFilterChanged extends ClientsEvent {
  final String? machineType;
  final String? model;
  const ClientsMachineFilterChanged({this.machineType, this.model});
  @override List<Object?> get props => [machineType, model];
}

class ClientsSortChanged extends ClientsEvent {
  final ClientSort sort;
  const ClientsSortChanged(this.sort);
  @override List<Object?> get props => [sort];
}

class ClientsFilterCleared extends ClientsEvent {}

// ── State ────────────────────────────────────────────────────

class ClientsState extends Equatable {
  /// Loaded so far, in display order.
  final List<HospitalClient> clients;

  /// How many clients match in all (more load on scroll).
  final int total;
  final bool isLoading;
  final bool isLoadingMore;
  final String? error;
  final String searchQuery;
  final DivisionType? divisionFilter;
  final FacilityType? facilityTypeFilter;
  final String? machineTypeFilter;
  final String? modelFilter;
  final ClientSort sort;

  /// Every visible machine (light rows): machine filters, counts, export.
  final List<MachineRow>? machines;
  final MachineStats stats;

  const ClientsState({
    this.clients = const [],
    this.total = 0,
    this.isLoading = false,
    this.isLoadingMore = false,
    this.error,
    this.searchQuery = '',
    this.divisionFilter,
    this.facilityTypeFilter,
    this.machineTypeFilter,
    this.modelFilter,
    this.sort = ClientSort.nameAsc,
    this.machines,
    this.stats = const {},
  });

  ClientsState copyWith({
    List<HospitalClient>? clients,
    int? total,
    bool? isLoading,
    bool? isLoadingMore,
    String? error,
    String? searchQuery,
    DivisionType? Function()? divisionFilter,
    FacilityType? Function()? facilityTypeFilter,
    String? Function()? machineTypeFilter,
    String? Function()? modelFilter,
    ClientSort? sort,
    List<MachineRow>? machines,
  }) =>
      ClientsState(
        clients: clients ?? this.clients,
        total: total ?? this.total,
        isLoading: isLoading ?? this.isLoading,
        isLoadingMore: isLoadingMore ?? this.isLoadingMore,
        error: error,
        searchQuery: searchQuery ?? this.searchQuery,
        divisionFilter: divisionFilter != null ? divisionFilter() : this.divisionFilter,
        facilityTypeFilter: facilityTypeFilter != null ? facilityTypeFilter() : this.facilityTypeFilter,
        machineTypeFilter: machineTypeFilter != null ? machineTypeFilter() : this.machineTypeFilter,
        modelFilter: modelFilter != null ? modelFilter() : this.modelFilter,
        sort: sort ?? this.sort,
        machines: machines ?? this.machines,
        stats: machines != null ? ClientsRepository.machineStats(machines) : stats,
      );

  bool get hasMore => clients.length < total;
  bool get machineFilterActive => machineTypeFilter != null || modelFilter != null;

  /// Machine order or filter: rank ids locally, then load them.
  bool get ranksLocally => sort.needsCounts || machineFilterActive;

  bool get hasActiveFilters =>
      searchQuery.isNotEmpty || divisionFilter != null || facilityTypeFilter != null || machineFilterActive;

  ClientQuery get query => ClientQuery(
        search: searchQuery,
        division: divisionFilter,
        facilityType: facilityTypeFilter,
        orderBy: switch (sort) {
          ClientSort.newest || ClientSort.oldest => 'created_at',
          _ => 'name',
        },
        ascending: sort != ClientSort.newest && sort != ClientSort.nameDesc,
      );

  @override
  List<Object?> get props => [
        clients,
        total,
        isLoading,
        isLoadingMore,
        error,
        searchQuery,
        divisionFilter,
        facilityTypeFilter,
        machineTypeFilter,
        modelFilter,
        sort,
        machines,
      ];
}

/// Ids of [index] rows (id, name, created_at) that pass the machine filters,
/// in [s]'s order. Ties fall back to name.
List<String> rankClientIds(ClientsState s, List<Map<String, dynamic>> index) {
  final machines = s.machines ?? const <MachineRow>[];
  final allowed = !s.machineFilterActive
      ? null
      : {
          for (final m in machines)
            if ((s.machineTypeFilter == null || m.machineType == s.machineTypeFilter) &&
                (s.modelFilter == null || m.brandModel == s.modelFilter))
              m.hospitalId,
        };
  final rows = index.where((r) => allowed == null || allowed.contains(r['id'])).toList();
  String name(Map<String, dynamic> r) => (r['name'] as String? ?? '').toLowerCase();
  String created(Map<String, dynamic> r) => r['created_at'] as String? ?? '';
  int installs(Map<String, dynamic> r) => s.stats[r['id']]?.total ?? 0;
  int expired(Map<String, dynamic> r) => s.stats[r['id']]?.expired ?? 0;
  int byName(Map<String, dynamic> a, Map<String, dynamic> b) => name(a).compareTo(name(b));
  int then(int d, Map<String, dynamic> a, Map<String, dynamic> b) => d != 0 ? d : byName(a, b);

  rows.sort(switch (s.sort) {
    ClientSort.newest => (a, b) => created(b).compareTo(created(a)),
    ClientSort.oldest => (a, b) => created(a).compareTo(created(b)),
    ClientSort.nameAsc => byName,
    ClientSort.nameDesc => (a, b) => byName(b, a),
    ClientSort.mostInstalls => (a, b) => then(installs(b).compareTo(installs(a)), a, b),
    ClientSort.fewestInstalls => (a, b) => then(installs(a).compareTo(installs(b)), a, b),
    ClientSort.warrantyExpired => (a, b) => then(expired(b).compareTo(expired(a)), a, b),
  },);
  return [for (final r in rows) r['id'] as String];
}

// ── BLoC ─────────────────────────────────────────────────────

class ClientsBloc extends Bloc<ClientsEvent, ClientsState> {
  ClientsBloc({required ClientsRepository repository})
      : _repo = repository,
        super(const ClientsState()) {
    on<ClientsFetchRequested>(_onFetch);
    on<ClientsLoadMore>((_, emit) => _loadMore(emit));
    on<ClientsSearchChanged>((e, emit) => _reload(emit, state.copyWith(searchQuery: e.query)));
    on<ClientsDivisionFilterChanged>(
      (e, emit) => _reload(emit, state.copyWith(divisionFilter: () => e.division)),
    );
    on<ClientsFacilityFilterChanged>(
      (e, emit) => _reload(emit, state.copyWith(facilityTypeFilter: () => e.facilityType)),
    );
    on<ClientsMachineFilterChanged>(
      (e, emit) => _reload(
        emit,
        state.copyWith(machineTypeFilter: () => e.machineType, modelFilter: () => e.model),
      ),
    );
    on<ClientsSortChanged>((e, emit) => _reload(emit, state.copyWith(sort: e.sort)));
    on<ClientsFilterCleared>(
      (_, emit) => _reload(
        emit,
        ClientsState(sort: state.sort, machines: state.machines, stats: state.stats),
      ),
    );
  }

  final ClientsRepository _repo;

  /// About two screens of cards.
  static const pageSize = 30;

  /// Ranked ids while [ClientsState.ranksLocally]; pages are slices of it.
  List<String> _ids = const [];

  /// Bumped by every reload so a slow, older answer is dropped.
  int _generation = 0;

  Future<void> _onFetch(ClientsFetchRequested event, Emitter<ClientsState> emit) async {
    if (!event.forceRefresh && (state.clients.isNotEmpty || state.isLoading)) return;
    await _reload(emit, state, reloadMachines: event.forceRefresh);
  }

  Future<void> _reload(Emitter<ClientsState> emit, ClientsState next, {bool reloadMachines = false}) async {
    final gen = ++_generation;
    // The old list stays on screen until the new one arrives.
    emit(next.copyWith(isLoading: true, isLoadingMore: false));
    try {
      var s = state;
      if (s.machines == null || reloadMachines) {
        s = s.copyWith(machines: await _repo.getMachineRows());
      }
      final List<HospitalClient> rows;
      final int total;
      if (s.ranksLocally) {
        final ids = rankClientIds(s, await _repo.getClientIndex(s.query));
        rows = await _repo.getClientsByIds(ids.take(pageSize).toList());
        total = ids.length;
        if (gen == _generation) _ids = ids;
      } else {
        final page = await _repo.getClientsPage(s.query, from: 0, size: pageSize);
        rows = page.rows;
        total = page.total;
      }
      if (gen != _generation) return;
      emit(s.copyWith(clients: rows, total: total, isLoading: false));
    } catch (e) {
      if (gen != _generation) return;
      emit(state.copyWith(isLoading: false, error: ErrorFormatter.format(e)));
    }
  }

  Future<void> _loadMore(Emitter<ClientsState> emit) async {
    final s = state;
    if (s.isLoading || s.isLoadingMore || !s.hasMore) return;
    final gen = _generation;
    emit(s.copyWith(isLoadingMore: true));
    try {
      final from = s.clients.length;
      final List<HospitalClient> rows;
      int total = s.total;
      if (s.ranksLocally) {
        rows = await _repo.getClientsByIds(_ids.skip(from).take(pageSize).toList());
      } else {
        final page = await _repo.getClientsPage(s.query, from: from, size: pageSize);
        rows = page.rows;
        total = page.total;
      }
      if (gen != _generation) return;
      // Offline with no saved copy of the next page: stop here.
      emit(state.copyWith(
        clients: [...state.clients, ...rows],
        total: rows.isEmpty ? state.clients.length : total,
        isLoadingMore: false,
      ),);
    } catch (e) {
      if (gen != _generation) return;
      emit(state.copyWith(
        isLoadingMore: false,
        // Saved pages ran out while offline: show what there is.
        total: state.clients.length,
        error: ErrorFormatter.format(e),
      ),);
    }
  }

  /// Every client matching the current search, filters and order (export).
  Future<List<HospitalClient>> loadAllMatching() async {
    final s = state;
    final all = await _repo.getAllClients(s.query);
    if (!s.ranksLocally) return all;
    final byId = {for (final c in all) c.id: c};
    final index = [
      for (final c in all) {'id': c.id, 'name': c.name, 'created_at': c.createdAt.toIso8601String()},
    ];
    return [for (final id in rankClientIds(s, index)) byId[id]!];
  }
}
