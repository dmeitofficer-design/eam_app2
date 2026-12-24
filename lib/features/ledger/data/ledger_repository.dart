// lib/features/ledger/data/ledger_repository.dart
//
// Client ledgers (migrations 033 and 035). Reads go to the tables; every write is an
// RPC that checks the role and the amounts left on the server.

import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/cache/offline_cache.dart';
import '../../bills/data/models/bill.dart';
import 'client_balance.dart';
import 'client_ledger.dart';

class LedgerRepository {
  LedgerRepository({SupabaseClient? client}) : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;

  static const _pageLimit = 1000; // PostgREST's default row limit

  static List<LedgerEntry> _entries(Object? rows) =>
      [for (final e in rows as List) LedgerEntry.fromJson(e as Map<String, dynamic>)];

  Future<ClientLedger> forClient(String clientId) async {
    final data = await Future.wait<dynamic>([
      OfflineCache.get(
        'ledger:$clientId',
        () => _client.from('client_ledger').select().eq('client_id', clientId).order('created_at'),
      ),
      OfflineCache.get(
        'ledger-bills:$clientId',
        () => _client.from('bills').select(Bill.select).eq('client_id', clientId).order('bill_no'),
      ),
    ]);
    return ClientLedger(
      _entries(data[0]),
      [for (final b in data[1] as List) Bill.fromJson(b as Map<String, dynamic>)],
    );
  }

  /// Every client's due and advance, added up by the database.
  Future<List<ClientBalance>> balances() async {
    final data = await OfflineCache.get(
      'ledger-balances',
      () => _allPages((from, to) => _client.rpc<PostgrestList>('client_balances').order('name').order('client_id').range(from, to)),
    );
    return [for (final b in data as List) ClientBalance.fromJson(b as Map<String, dynamic>)];
  }

  static Future<PostgrestList> _allPages(Future<PostgrestList> Function(int from, int to) page) async {
    final out = <Map<String, dynamic>>[];
    for (var from = 0;; from += _pageLimit) {
      final rows = await page(from, from + _pageLimit - 1);
      out.addAll(rows);
      if (rows.length < _pageLimit) return out;
    }
  }

  /// Every client's entries (Sales Overview totals).
  Future<List<LedgerEntry>> all({bool refresh = true}) async => _entries(
        await OfflineCache.get(
          'ledger-all',
          refresh: refresh,
          () => _allPages((from, to) => _client.from('client_ledger').select().order('id').range(from, to)),
        ),
      );

  Future<void> add(String clientId, LedgerEntry e) async {
    await _client.rpc('add_client_ledger', params: {'p_client': clientId, 'p': e.toPayload()});
    OfflineCache.invalidate('ledger');
  }

  /// Uses [amount] paisa of an advance on a bill, or on the old due ([billId] null).
  Future<void> useAdvance(String advanceId, {String? billId, required int amount}) async {
    await _client.rpc('use_advance', params: {'p_advance': advanceId, 'p_bill': billId, 'p_amount': amount / 100});
    OfflineCache.invalidate('ledger');
    OfflineCache.invalidate('sales-bills');
  }

  Future<void> delete(String id) async {
    await _client.rpc('delete_client_ledger', params: {'p_id': id});
    OfflineCache.invalidate('ledger');
  }
}
