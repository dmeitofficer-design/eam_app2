// lib/features/ledger/presentation/client_ledger_panel.dart
//
// Client detail screen: the client's balance, and the way to the ledger.
// Shown to portal users only.

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import '../../../core/theme/design_type.dart';
import '../../../core/utils/error_formatter.dart';
import '../../../shared/widgets/design_kit.dart';
import '../../../shared/widgets/section_header.dart';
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader(title: 'Ledger'),
        DesignCard(
          padding: EdgeInsets.zero,
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            title: FutureBuilder<ClientLedger>(
              future: _future,
              builder: (_, s) => Text(
                s.hasError
                    ? ErrorFormatter.format(s.error!)
                    : s.hasData
                        ? balanceText(s.data!.balance)
                        : 'Loading…',
                style: DesignType.elms(16, DesignInk.primary, FontWeight.w500),
              ),
            ),
            // On the text: the app's list color would override the tile's styles.
            subtitle: Text(
              'Opening due, advances, bills and payments',
              style: DesignType.elms(14, DesignInk.subtitle, FontWeight.w400).copyWith(height: 1.35),
            ),
            trailing: Icon(Icons.chevron_right_rounded, color: DesignInk.subtitle),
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
