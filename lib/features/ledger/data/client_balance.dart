// lib/features/ledger/data/client_balance.dart
//
// One client's line on the portal's Ledger page, added up by the database
// (client_balances(), migration 035). Money is in paisa.

int _paisa(Object? v) => (num.parse('$v') * 100).round();

class ClientBalance {
  const ClientBalance({
    this.clientId,
    this.code = '',
    required this.name,
    this.phone = '',
    this.oldDue = 0,
    this.billsDue = 0,
    this.unpaidBills = 0,
    this.advance = 0,
    this.oldestDue,
  });

  /// Null: unpaid bills whose client was deleted, so there is no ledger to open.
  final String? clientId;
  final String code;
  final String name;
  final String phone;
  final int oldDue;
  final int billsDue;
  final int unpaidBills;

  /// Unused.
  final int advance;

  /// Date of the oldest unpaid bill or old due.
  final DateTime? oldestDue;

  int get due => oldDue + billsDue;

  /// Above 0 the client owes us, below 0 we hold their advance.
  int get balance => due - advance;

  factory ClientBalance.fromJson(Map<String, dynamic> j) => ClientBalance(
        clientId: j['client_id'] as String?,
        code: j['client_code'] as String? ?? '',
        name: j['name'] as String,
        phone: j['phone'] as String? ?? '',
        oldDue: _paisa(j['old_due']),
        billsDue: _paisa(j['bills_due']),
        unpaidBills: (j['unpaid_bills'] as num).toInt(),
        advance: _paisa(j['advance']),
        oldestDue: j['oldest_due'] == null ? null : DateTime.parse(j['oldest_due'] as String),
      );
}

enum BalanceFilter {
  due('Due'),
  advance('Advance held'),
  all('All clients');

  const BalanceFilter(this.label);
  final String label;

  bool test(ClientBalance b) => switch (this) {
        due => b.due > 0,
        advance => b.advance > 0,
        all => true,
      };
}

enum BalanceSort {
  amount('Highest amount'),
  oldest('Oldest due'),
  name('Name');

  const BalanceSort(this.label);
  final String label;
}

/// The lines to show: [filter] and [query] (name, client ID, phone), in order.
List<ClientBalance> pickBalances(List<ClientBalance> all, BalanceFilter filter, BalanceSort sort, String query) {
  final q = query.trim().toLowerCase();
  int byName(ClientBalance a, ClientBalance b) => a.name.toLowerCase().compareTo(b.name.toLowerCase());
  int amount(ClientBalance b) => switch (filter) {
        BalanceFilter.due => b.due,
        BalanceFilter.advance => b.advance,
        BalanceFilter.all => b.balance.abs(),
      };
  final far = DateTime(9999);
  return [
    for (final b in all)
      if (filter.test(b) && (q.isEmpty || '${b.name} ${b.code} ${b.phone}'.toLowerCase().contains(q))) b,
  ]..sort((a, b) {
      final c = switch (sort) {
        BalanceSort.amount => amount(b).compareTo(amount(a)),
        BalanceSort.oldest => (a.oldestDue ?? far).compareTo(b.oldestDue ?? far),
        BalanceSort.name => 0,
      };
      return c != 0 ? c : byName(a, b);
    });
}
