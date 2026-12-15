// lib/features/clients/data/repositories/clients_repository.dart

import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/hospital_client.dart';
import '../models/service_entry.dart';
import '../../../../core/utils/error_formatter.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/cache/offline_cache.dart';

class ClientsRepository {
  ClientsRepository({SupabaseClient? client})
      : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;

  static const _pageLimit = 1000; // PostgREST's default row limit

  PostgrestFilterBuilder<PostgrestList> _filtered(String columns, ClientQuery q) {
    var b = _client.from(AppConstants.tableHospitalClients).select(columns);
    // Commas and brackets would break the or() filter syntax.
    final s = q.search.replaceAll(RegExp(r'[,()]'), ' ').trim();
    if (s.isNotEmpty) {
      b = b.or('name.ilike.%$s%,client_code.ilike.%$s%,contact_person_phone.ilike.%$s%,address.ilike.%$s%');
    }
    if (q.division != null) b = b.eq('division', q.division!.label);
    if (q.facilityType != null) b = b.eq('facility_type', q.facilityType!.label);
    return b;
  }

  static List<HospitalClient> _parse(Object? rows) => [
        for (final e in rows as List) HospitalClient.fromJson(e as Map<String, dynamic>),
      ];

  /// Saved for offline use unless it is a search (one copy per keystroke).
  Future<dynamic> _cached(ClientQuery q, String key, Future<Object?> Function() fetch) =>
      q.search.isEmpty ? OfflineCache.get(key, fetch) : fetch();

  /// One page of clients matching [q] and how many match in all.
  Future<({List<HospitalClient> rows, int total})> getClientsPage(
    ClientQuery q, {
    required int from,
    required int size,
  }) async {
    final data = await _cached(q, 'clients:${q.key}:$from:$size', () async {
      final res = await _filtered('*', q)
          .order(q.orderBy, ascending: q.ascending)
          .order('id')
          .range(from, from + size - 1)
          .count(CountOption.exact);
      return {'rows': res.data, 'total': res.count};
    }) as Map;
    return (rows: _parse(data['rows']), total: data['total'] as int);
  }

  /// id, name and created_at of every client matching [q]: enough to order
  /// the list by machine counts before loading whole rows page by page.
  Future<List<Map<String, dynamic>>> getClientIndex(ClientQuery q) async {
    final data = await _cached(q, 'clients-index:${q.key}', () async {
      final out = <Map<String, dynamic>>[];
      for (var from = 0;; from += _pageLimit) {
        final rows = await _filtered('id, name, created_at', q).order('id').range(from, from + _pageLimit - 1);
        out.addAll(rows);
        if (rows.length < _pageLimit) return out;
      }
    });
    return (data as List).cast<Map<String, dynamic>>();
  }

  /// Whole rows for [ids], in that order.
  Future<List<HospitalClient>> getClientsByIds(List<String> ids) async {
    if (ids.isEmpty) return const [];
    final data = await OfflineCache.get(
      'clients-ids:${_stableHash(ids.join())}',
      () => _client.from(AppConstants.tableHospitalClients).select().inFilter('id', ids),
    );
    final byId = {for (final c in _parse(data)) c.id: c};
    return [for (final id in ids) if (byId[id] != null) byId[id]!];
  }

  /// Every client matching [q] (the Excel export, pickers).
  Future<List<HospitalClient>> getAllClients([ClientQuery q = const ClientQuery()]) async {
    final out = <HospitalClient>[];
    for (var from = 0;; from += _pageLimit) {
      final page = await getClientsPage(q, from: from, size: _pageLimit);
      out.addAll(page.rows);
      if (page.rows.length < _pageLimit) return out;
    }
  }

  /// FNV-1a: String.hashCode changes between runs, cache keys must not.
  static String _stableHash(String s) {
    var h = 0x811c9dc5;
    for (final c in s.codeUnits) {
      h = ((h ^ c) * 0x01000193) & 0xffffffff;
    }
    return h.toRadixString(16);
  }

  /// Fetch single client by ID
  Future<HospitalClient> getClientById(String id) async {
    final data = await OfflineCache.get('client:$id', () => _client
        .from(AppConstants.tableHospitalClients)
        .select()
        .eq('id', id)
        .single(),);
    return HospitalClient.fromJson(data as Map<String, dynamic>);
  }

  Future<HospitalClient> createClient(HospitalClient client) async {
    final data = await _client
        .from(AppConstants.tableHospitalClients)
        .insert(client.toJson())
        .select()
        .single();
    return HospitalClient.fromJson(data);
  }

  Future<HospitalClient> updateClient(HospitalClient client) async {
    final data = await _client
        .from(AppConstants.tableHospitalClients)
        .update(client.toJson())
        .eq('id', client.id)
        .select()
        .single();
    return HospitalClient.fromJson(data);
  }

  /// Admin only (enforced in the database). Both null clears the pin.
  Future<HospitalClient> setLocation(String id, double? lat, double? lng) async {
    final data = await _client
        .from(AppConstants.tableHospitalClients)
        .update({'latitude': lat, 'longitude': lng})
        .eq('id', id)
        .select()
        .single();
    return HospitalClient.fromJson(data);
  }

  /// Visits and jobs at this client, from smartHr (data entry and above).
  Future<List<ServiceEntry>> getServiceHistory(String clientId) async {
    try {
      final res = await _client.functions.invoke(
        'smarthr-history',
        body: {'client_id': clientId},
      );
      final entries = (res.data as Map)['entries'] as List? ?? const [];
      return entries
          .map((e) => ServiceEntry.fromJson(e as Map<String, dynamic>))
          .toList();
    } on FunctionException catch (e) {
      final code = e.details is Map ? (e.details as Map)['error'] : null;
      throw AppException(
        code == 'smarthr_unavailable'
            ? 'smartHr is not reachable right now.'
            : 'Could not load the service history.',
      );
    }
  }

  /// Every installed machine the caller can see (approved ones, plus their
  /// own submissions / everything for admins), lightly: enough for client
  /// filters, stats and the Excel export.
  Future<List<MachineRow>> getMachineRows() async {
    final data = await OfflineCache.get('machine-rows', () async {
      final out = <Map<String, dynamic>>[];
      for (var from = 0;; from += _pageLimit) {
        final rows = await _client
            .from(AppConstants.viewInstalledMachines)
            .select('hospital_id, machine_type, brand, model, serial_number, '
                'installation_date, warranty_period')
            .order('id')
            .range(from, from + _pageLimit - 1);
        out.addAll(rows);
        if (rows.length < _pageLimit) return out;
      }
    });
    return [for (final r in data as List) MachineRow.fromJson(r as Map<String, dynamic>)];
  }

  /// Installed machines per client (total and with expired warranty).
  static Map<String, ({int total, int expired})> machineStats(
      List<MachineRow> rows,) {
    final stats = <String, ({int total, int expired})>{};
    final now = DateTime.now();
    for (final m in rows) {
      final prev = stats[m.hospitalId] ?? (total: 0, expired: 0);
      stats[m.hospitalId] = (
        total: prev.total + 1,
        expired: prev.expired + (now.isBefore(m.warrantyExpiry) ? 0 : 1),
      );
    }
    return stats;
  }

  Future<void> deleteClient(String id) async {
    await _client
        .from(AppConstants.tableHospitalClients)
        .delete()
        .eq('id', id);
  }
}

/// One installed machine, as the client list needs it.
class MachineRow {
  const MachineRow({
    required this.hospitalId,
    required this.machineType,
    required this.brand,
    required this.model,
    required this.installationDate,
    required this.warrantyMonths,
    this.serial,
  });

  factory MachineRow.fromJson(Map<String, dynamic> m) => MachineRow(
        hospitalId: m['hospital_id'] as String,
        machineType: m['machine_type'] as String? ?? '',
        brand: m['brand'] as String? ?? '',
        model: m['model'] as String? ?? '',
        serial: m['serial_number'] as String?,
        installationDate: DateTime.parse(m['installation_date'] as String),
        warrantyMonths: m['warranty_period'] as int,
      );

  final String hospitalId;
  final String machineType;
  final String brand;
  final String model;
  final String? serial;
  final DateTime installationDate;
  final int warrantyMonths;

  String get brandModel => '$brand $model'.trim();

  /// Same rule as InstalledMachine.warrantyExpiryDate.
  DateTime get warrantyExpiry => DateTime(
        installationDate.year + (installationDate.month + warrantyMonths - 1) ~/ 12,
        (installationDate.month + warrantyMonths - 1) % 12 + 1,
        installationDate.day,
      );
}

/// Search, filters and order for the client list.
class ClientQuery {
  const ClientQuery({
    this.search = '',
    this.division,
    this.facilityType,
    this.orderBy = 'name',
    this.ascending = true,
  });

  final String search;
  final DivisionType? division;
  final FacilityType? facilityType;
  final String orderBy;
  final bool ascending;

  /// Cache key of everything but the search.
  String get key => '${division?.name}|${facilityType?.name}|$orderBy|$ascending';
}
