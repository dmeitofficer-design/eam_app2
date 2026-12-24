// lib/features/bills/presentation/screens/bills_screen.dart
//
// Bills against challans: list, search and filters. Portal users only.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/theme/design_type.dart';
import '../../../../core/utils/error_formatter.dart';
import '../../../../core/utils/feedback.dart';
import '../../../../shared/widgets/design_kit.dart';
import '../../../../shared/widgets/document_list.dart';
import '../../data/models/bill.dart';
import '../../data/repositories/bills_repository.dart';
import 'bill_form_page.dart';

enum _Filter {
  all('All'),
  owed('Owed'),
  review('Awaiting approval'),
  rejected('Rejected'),
  voided('Void');

  const _Filter(this.label);
  final String label;

  bool test(Bill b) => switch (this) {
        all => true,
        owed => b.isOwed,
        review => b.isPending,
        rejected => b.isRejected,
        voided => b.isVoid,
      };
}

class BillsScreen extends StatefulWidget {
  const BillsScreen({super.key});

  @override
  State<BillsScreen> createState() => _BillsScreenState();
}

class _BillsScreenState extends State<BillsScreen> {
  List<Bill>? _bills;
  String? _error;
  String _query = '';
  _Filter _filter = _Filter.all;

  @override
  void initState() {
    super.initState();
    _load(refresh: false);
  }

  Future<void> _load({bool refresh = true}) async {
    try {
      final list = await context.read<BillsRepository>().getBills(refresh: refresh);
      if (mounted) {
        setState(() {
          _bills = list;
          _error = null;
        });
      }
    } catch (e) {
      if (!mounted) return;
      if (_bills == null) {
        setState(() => _error = e.toString());
      } else {
        AppFeedback.error(context, ErrorFormatter.format(e));
      }
    }
  }

  Future<void> _new() async {
    final id = await Navigator.of(context, rootNavigator: true)
        .push<String>(MaterialPageRoute(builder: (_) => const BillFormPage()));
    if (id == null || !mounted) return;
    await _load();
    if (!mounted) return;
    await context.push('/bills/$id');
    if (mounted) unawaited(_load());
  }

  Future<void> _open(Bill b) async {
    unawaited(HapticFeedback.selectionClick());
    await context.push('/bills/${b.id}', extra: b);
    if (mounted) unawaited(_load());
  }

  @override
  Widget build(BuildContext context) {
    final all = _bills;
    final q = _query.trim().toLowerCase();
    final awaiting = all?.where((b) => b.isPending).length ?? 0;
    final owed = all?.fold(0, (s, b) => b.isOwed ? s + b.outstanding : s) ?? 0;

    return DocumentListView<Bill>(
      title: all == null ? 'Bills' : 'Tk ${taka(owed)} owed',
      note: all == null
          ? 'Bills against delivery challans'
          : '${all.length == 1 ? '1 bill' : '${all.length} bills'} · $awaiting awaiting approval',
      actions: [
        ElevatedButton.icon(
          onPressed: _new,
          icon: const Icon(Icons.add_rounded, size: 20),
          label: const Text('New bill'),
          style: DesignLook.pill(DesignLook.action, height: 44),
        ),
      ],
      searchHint: 'Search bill, customer, PO or item',
      onSearch: (v) => setState(() => _query = v),
      filters: [
        for (final f in _Filter.values)
          (
            label: f == _Filter.review && awaiting > 0 ? '${f.label} ($awaiting)' : f.label,
            selected: _filter == f,
            onTap: () => setState(() => _filter = f),
          ),
      ],
      items: all == null
          ? null
          : [
              for (final b in all)
                if (_filter.test(b) && (q.isEmpty || b.searchText.contains(q))) b,
            ],
      dateOf: (b) => b.date,
      rowBuilder: (b, date) => DocRow(
        client: b.clientName,
        line: '${b.billNo} · $date',
        about: b.challanNos.isEmpty ? '' : 'Challan ${b.challanNos.join(', ')}',
        amount: 'Tk ${taka(b.net)}',
        // Approved bills show what is paid; others their approval state.
        statuses: [b.canSavePdf ? payStatus(b) : billStatus(b)],
        isVoid: b.isVoid,
        onTap: () => _open(b),
      ),
      emptyText: (all ?? const []).isEmpty ? 'No bills yet' : 'No bills match',
      error: _error,
      onRetry: () {
        setState(() => _error = null);
        unawaited(_load());
      },
      onRefresh: _load,
    );
  }
}

/// Where the bill stands in approval.
(String, Color) billStatus(Bill b) => b.isVoid
    ? ('Void', DesignInk.subtitle)
    : b.isPending
        ? ('Awaiting approval', DesignLook.warnText)
        : b.isRejected
            ? ('Rejected', DesignLook.dangerText)
            : ('Approved', DesignLook.approveText);

/// What is paid of an approved bill.
(String, Color) payStatus(Bill b) => switch (b.payStatus) {
      PayStatus.paid => ('Paid', DesignLook.approveText),
      PayStatus.partly => ('Tk ${taka(b.outstanding)} owed', DesignLook.warnText),
      PayStatus.unpaid => ('Unpaid', DesignLook.dangerText),
    };
