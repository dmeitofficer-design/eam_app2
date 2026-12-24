// lib/features/ledger/data/ledger_repository.dart
//
// Client ledgers (migrations 033, 035 and 036). Reads go to the tables; every
// write is an RPC that checks the role and the amounts left on the server, and
// waits as a voucher until a second person approves it.

import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/cache/offline_cache.dart';
import '../../bills/data/models/bill.dart';
import 'client_balance.dart';
import 'client_ledger.dart';
import 'ledger_voucher.dart';

class LedgerRepository {
  LedgerRepository({SupabaseClient? client}) : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;

  static const _pageLimit = 1000; // PostgREST's default row limit

  static List<LedgerEntry> _entries(Object? rows) =>
      [for (final e in rows as List) LedgerEntry.fromJson(e as Map<String, dynamic>)];
  static List<LedgerVoucher> _vouchers(Object? rows) =>
      [for (final v in rows as List) LedgerVoucher.fromJson(v as Map<String, dynamic>)];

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
      OfflineCache.get(
        'ledger-vouchers:$clientId',
        () => _client
            .from('ledger_vouchers')
            .select()
            .eq('client_id', clientId)
            .or('status.eq.pending,and(status.eq.approved,kind.eq.reversal)')
            .order('created_at'),
      ),
    ]);
    return ClientLedger(
      _entries(data[0]),
      [for (final b in data[1] as List) Bill.fromJson(b as Map<String, dynamic>)],
      vouchers: _vouchers(data[2]),
    );
  }

  /// Transactions waiting for approval, oldest first: one bill's, or all.
  Future<List<LedgerVoucher>> waiting({String? billId}) async => _vouchers(
        await OfflineCache.get('ledger-waiting:${billId ?? ''}', () {
          final q = _client.from('ledger_vouchers').select().eq('status', 'pending');
          return (billId == null ? q : q.eq('bill_id', billId)).order('created_at');
        }),
      );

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
  }

  /// Asks to reverse a ledger entry or a bill payment (one of the two).
  Future<void> reverse({String? entryId, String? paymentId, required String reason}) async {
    await _client.rpc('reverse_entry', params: {'p_ledger': entryId, 'p_payment': paymentId, 'p_reason': reason});
    OfflineCache.invalidate('ledger');
  }

  Future<void> review(String voucherId, {required bool approve, String? reason}) async {
    await _client.rpc('review_voucher', params: {'p_id': voucherId, 'approve': approve, 'reason': reason});
    OfflineCache.invalidate('ledger');
    OfflineCache.invalidate('sales-bills');
  }

  /// Takes back what the signed-in user recorded, while it waits.
  Future<void> withdraw(String voucherId) async {
    await _client.rpc('withdraw_voucher', params: {'p_id': voucherId});
    OfflineCache.invalidate('ledger');
  }
}
