// lib/features/ledger/presentation/client_ledger_panel.dart
//
// Client detail screen: the client's balance, and the way to the ledger.
// Shown to portal users only.

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/error_formatter.dart';
import '../data/client_ledger.dart';
import '../data/ledger_repository.dart';

class ClientLedgerPanel extends StatefulWidget {
  const ClientLedgerPanel({super.key, required this.clientId});
  final String clientId;

  @override
  State<ClientLedgerPanel> createState() => _ClientLedgerPanelState();
}

class _ClientLedgerPanelState extends State<ClientLedgerPanel> {
  late Future<ClientLedger> _future = _fetch();

  Future<ClientLedger> _fetch() => context.read<LedgerRepository>().forClient(widget.clientId);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Ledger', style: theme.textTheme.titleMedium),
        const SizedBox(height: AppSpacing.sm),
        Material(
          color: AppColors.surface1,
          shape: RoundedRectangleBorder(borderRadius: AppRadius.card, side: BorderSide(color: AppColors.surface2)),
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            leading: const Icon(Icons.account_balance_wallet_rounded, color: AppColors.accent),
            title: FutureBuilder<ClientLedger>(
              future: _future,
              builder: (_, s) => Text(
                s.hasError
                    ? ErrorFormatter.format(s.error!)
                    : s.hasData
                        ? balanceText(s.data!.balance)
                        : 'Loading…',
              ),
            ),
            subtitle: const Text('Opening due, advances, bills and payments'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () async {
              await context.push('/clients/${widget.clientId}/ledger');
              if (mounted) setState(() => _future = _fetch());
            },
          ),
        ),
      ],
    );
  }
}
