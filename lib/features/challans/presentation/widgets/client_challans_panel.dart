// lib/features/challans/presentation/widgets/client_challans_panel.dart
//
// Client detail screen: the challans billed or delivered to this client.
// Shown to portal users only.

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../../../core/theme/design_type.dart';
import '../../../../core/utils/error_formatter.dart';
import '../../../../shared/widgets/design_kit.dart';
import '../../../../shared/widgets/section_header.dart';
import '../../data/models/delivery_challan.dart';
import '../../data/repositories/challans_repository.dart';
import '../screens/challans_screen.dart';

class ClientChallansPanel extends StatefulWidget {
  const ClientChallansPanel({super.key, required this.clientId});
  final String clientId;

  @override
  State<ClientChallansPanel> createState() => _ClientChallansPanelState();
}

class _ClientChallansPanelState extends State<ClientChallansPanel> {
  late Future<List<DeliveryChallan>> _future = _fetch();

  Future<List<DeliveryChallan>> _fetch() => context.read<ChallansRepository>().getForClient(widget.clientId);

  @override
  Widget build(BuildContext context) {
    final small = DesignType.elms(15, DesignInk.subtitle, FontWeight.w400);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader(title: 'Delivery challans'),
        FutureBuilder<List<DeliveryChallan>>(
          future: _future,
          builder: (context, snap) {
            if (snap.hasError) return Text(ErrorFormatter.format(snap.error!), style: small);
            final list = snap.data;
            if (list == null) return LinearProgressIndicator(color: DesignLook.link);
            if (list.isEmpty) return Text('No challans for this client yet', style: small);
            return DesignRowCard(
              children: [
                for (final c in list)
                  ChallanRow(
                    challan: c,
                    date: DateFormat('d MMM yyyy').format(c.date),
                    onTap: () async {
                      await context.push('/challans/${c.id}', extra: c);
                      if (mounted) setState(() => _future = _fetch());
                    },
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}
