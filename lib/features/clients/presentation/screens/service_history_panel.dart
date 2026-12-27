// lib/features/clients/presentation/screens/service_history_panel.dart
//
// Who from smartHr visited this client, when, why and what was done.

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/design_type.dart';
import '../../../../core/utils/error_formatter.dart';
import '../../../../shared/widgets/design_kit.dart';
import '../../../../shared/widgets/document_list.dart';
import '../../../../shared/widgets/section_header.dart';
import '../../data/models/service_entry.dart';
import '../../data/repositories/clients_repository.dart';

class ServiceHistoryPanel extends StatefulWidget {
  const ServiceHistoryPanel({super.key, required this.clientId});
  final String clientId;

  @override
  State<ServiceHistoryPanel> createState() => _ServiceHistoryPanelState();
}

class _ServiceHistoryPanelState extends State<ServiceHistoryPanel> {
  late Future<List<ServiceEntry>> _future = _load();

  Future<List<ServiceEntry>> _load() => context.read<ClientsRepository>().getServiceHistory(widget.clientId);

  @override
  Widget build(BuildContext context) {
    final small = DesignType.elms(15, DesignInk.subtitle, FontWeight.w400);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: 'Service history',
          trailing: IconButton(
            icon: Icon(Icons.refresh_rounded, size: 20, color: DesignInk.subtitle),
            tooltip: 'Reload',
            onPressed: () => setState(() => _future = _load()),
          ),
        ),
        FutureBuilder<List<ServiceEntry>>(
          future: _future,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return Center(child: CircularProgressIndicator(color: DesignLook.link));
            }
            if (snap.hasError) {
              return Text(ErrorFormatter.format(snap.error!), style: small);
            }
            final entries = snap.data!;
            if (entries.isEmpty) {
              return Text('No visits or jobs from smartHr yet', style: small);
            }
            return DesignRowCard(children: [for (final e in entries) _EntryTile(entry: e)]);
          },
        ),
      ],
    );
  }
}

class _EntryTile extends StatelessWidget {
  const _EntryTile({required this.entry});
  final ServiceEntry entry;

  @override
  Widget build(BuildContext context) {
    final fmt = DateFormat('d MMM yyyy');
    final when =
        entry.endDate != null ? '${fmt.format(entry.date)} to ${fmt.format(entry.endDate!)}' : fmt.format(entry.date);
    final what = [entry.kindLabel, if (entry.jobType != null) entry.jobType!].join(' · ');
    final small = DesignType.elms(14, DesignInk.subtitle, FontWeight.w400).copyWith(height: 1.35);
    final report = entry.report?.trim() ?? '';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                Text(
                  entry.title.isEmpty ? what : entry.title,
                  style: DesignType.elms(16, DesignInk.primary, FontWeight.w500),
                ),
                Text([when, if (entry.title.isNotEmpty) what].join(' · '), style: small),
                if (entry.staff.isNotEmpty) Text(entry.staff.join(', '), style: small),
                if (report.isNotEmpty)
                  Text(
                    report,
                    style: DesignType.elms(15, DesignInk.primary, FontWeight.w400).copyWith(height: 1.35),
                  ),
              ],
            ),
          ),
          if (entry.status.isNotEmpty) ...[
            const SizedBox(width: AppSpacing.md),
            DocStatus(('${entry.status[0].toUpperCase()}${entry.status.substring(1)}', DesignInk.subtitle)),
          ],
        ],
      ),
    );
  }
}
