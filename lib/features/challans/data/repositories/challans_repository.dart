// lib/features/challans/data/repositories/challans_repository.dart
//
// Delivery challans (migration 020). Reads go to the tables (RLS shows each
// portal user what they may see); every write is an RPC that applies the
// approval rules on the server.

import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../../core/cache/offline_cache.dart';
import '../models/delivery_challan.dart';

/// A client to pick as bill-to or final destination.
class ClientOption {
  const ClientOption({required this.id, required this.name, required this.address, this.contactName, this.contactPhone});
  final String id;
  final String name;
  final String address;
  final String? contactName;
  final String? contactPhone;

  factory ClientOption.fromJson(Map<String, dynamic> j) => ClientOption(
        id: j['id'] as String,
        name: j['name'] as String,
        address: j['address'] as String? ?? '',
        contactName: j['contact_person_name'] as String?,
        contactPhone: j['contact_person_phone'] as String?,
      );
}

class ChallansRepository {
  ChallansRepository({SupabaseClient? client}) : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;

  // shortcut: loads every challan for local search; page it once old challans (3-4k) are imported.
  Future<List<DeliveryChallan>> getChallans({bool refresh = true}) async {
    final data = await OfflineCache.get('challans', refresh: refresh, () => _client
        .from('delivery_challans')
        .select(DeliveryChallan.select)
        .order('challan_date', ascending: false)
        .order('challan_no', ascending: false),);
    return [for (final e in data as List) DeliveryChallan.fromJson(e as Map<String, dynamic>)];
  }

  Future<DeliveryChallan> getChallan(String id) async {
    final data = await _client.from('delivery_challans').select(DeliveryChallan.select).eq('id', id).single();
    return DeliveryChallan.fromJson(data);
  }

  /// Challans billed or delivered to one client (client detail screen).
  Future<List<DeliveryChallan>> getForClient(String clientId) async {
    final data = await _client
        .from('delivery_challans')
        .select(DeliveryChallan.select)
        .or('client_id.eq.$clientId,deliver_client_id.eq.$clientId')
        .order('challan_date', ascending: false);
    return [for (final e in data as List) DeliveryChallan.fromJson(e as Map<String, dynamic>)];
  }

  Future<List<ClientOption>> getClientOptions() async {
    final data = await OfflineCache.get('challan-clients', () => _client
        .from('hospital_clients')
        .select('id, name, address, contact_person_name, contact_person_phone')
        .order('name'),);
    return [for (final e in data as List) ClientOption.fromJson(e as Map<String, dynamic>)];
  }

  /// Creates ([id] null) or replaces a challan; returns its id. Store keepers'
  /// and accountants' saves wait for approval.
  Future<String> save(String? id, DeliveryChallan c) async {
    final saved = await _client.rpc('save_challan', params: {'p_id': id, 'p': c.toPayload()});
    OfflineCache.invalidate('challan');
    return saved as String;
  }

  Future<void> review(String id, {required bool approve, String? reason}) =>
      _client.rpc('review_challan', params: {'p_id': id, 'approve': approve, 'reason': reason});

  Future<void> voidChallan(String id, String reason) =>
      _client.rpc('void_challan', params: {'p_id': id, 'reason': reason});

  /// True when deleted (to the Trash), false when a delete request was sent.
  Future<bool> delete(String id, {String? reason}) async =>
      await _client.rpc('delete_challan', params: {'p_id': id, 'reason': reason}) as bool;

  /// Super admin, end of testing: deletes every CN challan for good and
  /// starts numbering at CN0001 again. Returns how many were deleted.
  Future<int> resetAll() async {
    final n = await _client.rpc('reset_challans') as int;
    OfflineCache.invalidate('challan');
    return n;
  }

  Future<void> reviewDelete(String id, {required bool approve, String? note}) =>
      _client.rpc('review_challan_delete', params: {'p_id': id, 'approve': approve, 'note': note});

  /// False when the model was already in the library.
  Future<bool> addLibraryModel({required String brand, required String model, String? genre}) async =>
      await _client.rpc('add_library_model', params: {'p_brand': brand, 'p_model': model, 'p_genre': genre})
          as bool;

  Future<void> setModelWarranty(String model, int? months) =>
      _client.rpc('set_model_warranty', params: {'p_model': model, 'p_months': months ?? 0});
}
