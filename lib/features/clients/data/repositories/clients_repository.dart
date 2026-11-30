// lib/features/clients/data/repositories/clients_repository.dart

import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/hospital_client.dart';
import '../models/service_entry.dart';
import '../../../../core/utils/error_formatter.dart';
import '../../../../core/constants/app_constants.dart';

class ClientsRepository {
  ClientsRepository({SupabaseClient? client})
      : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;

  /// Fetch all clients with optional search + filters
  Future<List<HospitalClient>> getClients({
    String? searchQuery,
    DivisionType? division,
    FacilityType? facilityType,
  }) async {
    final query = _client
        .from(AppConstants.tableHospitalClients)
        .select()
        .order('name', ascending: true);

    // Note: Supabase Flutter SDK builds queries via chaining;
    // we conditionally apply filters below.
    final List<dynamic> data;

    if (searchQuery != null && searchQuery.isNotEmpty) {
      // Full-text search on name, or ilike on phone/address
      data = await _client
          .from(AppConstants.tableHospitalClients)
          .select()
          .or(
            'name.ilike.%$searchQuery%,'
            'contact_person_phone.ilike.%$searchQuery%,'
            'address.ilike.%$searchQuery%',
          )
          .order('name', ascending: true);
    } else if (division != null && facilityType != null) {
      data = await _client
          .from(AppConstants.tableHospitalClients)
          .select()
          .eq('division', division.label)
          .eq('facility_type', facilityType.label)
          .order('name', ascending: true);
    } else if (division != null) {
      data = await _client
          .from(AppConstants.tableHospitalClients)
          .select()
          .eq('division', division.label)
          .order('name', ascending: true);
    } else if (facilityType != null) {
      data = await _client
          .from(AppConstants.tableHospitalClients)
          .select()
          .eq('facility_type', facilityType.label)
          .order('name', ascending: true);
    } else {
      data = await query;
    }

    return data.map((e) => HospitalClient.fromJson(e as Map<String, dynamic>)).toList();
  }

  /// Fetch single client by ID
  Future<HospitalClient> getClientById(String id) async {
    final data = await _client
        .from(AppConstants.tableHospitalClients)
        .select()
        .eq('id', id)
        .single();
    return HospitalClient.fromJson(data);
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
    const page = 1000; // PostgREST's default row limit
    final out = <MachineRow>[];
    for (var from = 0;; from += page) {
      final rows = await _client
          .from(AppConstants.viewInstalledMachines)
          .select('hospital_id, machine_type, brand, model, serial_number, '
              'installation_date, warranty_period')
          .order('id')
          .range(from, from + page - 1);
      out.addAll((rows as List<dynamic>)
          .map((r) => MachineRow.fromJson(r as Map<String, dynamic>)),);
      if (rows.length < page) return out;
    }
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
