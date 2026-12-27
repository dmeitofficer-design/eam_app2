// lib/features/machines/presentation/screens/machine_detail_screen.dart

import '../../../../core/shell/shell_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:url_launcher/url_launcher.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/theme/design_type.dart';
import '../../../../core/widgets/error_state_widget.dart';
import '../../../../shared/widgets/client_tag.dart';
import '../../../../shared/widgets/design_kit.dart';
import '../../../../shared/widgets/document_list.dart' show tabularFigures;
import '../../../../shared/widgets/section_header.dart';
import '../../../../shared/widgets/updated_by_label.dart';
import '../../../clients/presentation/screens/installed_machines.dart';
import '../../../approvals/data/models/approval_status.dart';
import '../../../approvals/data/repositories/approvals_repository.dart';
import '../../../approvals/presentation/approval_widgets.dart';
import '../../../approvals/presentation/delete_or_request.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/feedback.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../../../config/data/repositories/config_repository.dart';
import '../../../config/presentation/bloc/config_bloc.dart';
import '../../../engineers/presentation/screens/engineer_form_sheet.dart';
import '../../data/models/installed_machine.dart';
import '../../data/models/machine_part.dart';
import '../../data/repositories/machines_repository.dart';
import '../../../purchases/data/models/purchase_bill.dart';
import '../../../purchases/data/repositories/purchases_repository.dart';
import '../../../purchases/presentation/widgets/purchase_widgets.dart';
import '../bloc/machines_bloc.dart';
import '../widgets/machine_form.dart' show machineDetailNames;
import 'add_machine_page.dart';
import 'invoice_viewer_screen.dart';

class MachineDetailScreen extends StatefulWidget {
  const MachineDetailScreen({
    super.key,
    required this.machineId,
    required this.clientId,
  });
  final String machineId;
  final String clientId;

  @override
  State<MachineDetailScreen> createState() => _MachineDetailScreenState();
}

class _MachineDetailScreenState extends State<MachineDetailScreen> {
  @override
  void initState() {
    super.initState();
    context.read<MachinesBloc>().add(MachineFetchByIdRequested(widget.machineId));
  }

  Future<void> _openEdit(InstalledMachine machine) async {
    final result = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => MultiBlocProvider(
          providers: [
            BlocProvider.value(value: context.read<MachinesBloc>()),
            BlocProvider(
              create: (_) => ConfigBloc(
                repository: context.read<ConfigRepository>(),
              )..add(ConfigLoadRequested()),
            ),
          ],
          child: AddMachinePage(
            hospitalId: widget.clientId,
            existingMachine: machine,
          ),
        ),
      ),
    );
    if (result == true && mounted) {
      _reload();
      AppFeedback.success(context, 'Machine updated.');
    }
  }

  Future<void> _deleteMachine(InstalledMachine machine, {required bool ownSubmission}) async {
    final label = '${machine.brand} ${machine.model}';
    final deleted = await deleteOrRequest(
      context,
      target: DeletionTarget.machine,
      id: machine.id,
      label: label,
      link: '/clients/${widget.clientId}/machine/${machine.id}',
      ownSubmission: ownSubmission,
      consequence: 'This deletes "$label" with its parts and engineer assignments.',
      deleteNow: () => context.read<MachinesRepository>().deleteMachine(machine.id),
    );
    if (deleted && mounted) {
      context.read<MachinesBloc>().add(MachinesFetchRequested(widget.clientId));
      Navigator.of(context).pop();
    }
  }

  void _reload() {
    context.read<MachinesBloc>().add(MachineFetchByIdRequested(widget.machineId));
  }

  @override
  Widget build(BuildContext context) {
    final authState = context.watch<AuthBloc>().state;
    final profile = authState is AuthAuthenticated ? authState.profile : null;
    final isAdmin = profile?.isAdmin ?? false;

    return BlocBuilder<MachinesBloc, MachinesState>(
      builder: (context, state) {
        final machine = state is MachineDetailLoaded ? state.machine : null;
        final isOwn = machine?.createdBy != null && machine?.createdBy == profile?.id;
        final ownPending = isOwn && machine?.approvalStatus == ApprovalStatus.pending;
        final ownUnapproved = isOwn && machine?.approvalStatus != ApprovalStatus.approved;
        return Scaffold(
          backgroundColor: AppColors.surface0,
          appBar: ShellBar(
            leading: BackButton(onPressed: () => Navigator.of(context).pop()),
            // Brand and model are the first thing on the page.
            title: const Text('Machine'),
            actions: [
              if (machine != null && (isAdmin || ownPending))
                IconButton(
                  icon: const Icon(Icons.edit_rounded),
                  tooltip: 'Edit machine',
                  onPressed: () => _openEdit(machine),
                ),
              // Super admins delete, admins request deletion, submitters withdraw.
              if (machine != null && (isAdmin || ownUnapproved))
                IconButton(
                  icon: const Icon(Icons.delete_rounded),
                  tooltip: 'Delete machine',
                  color: AppColors.error,
                  onPressed: () => _deleteMachine(machine, ownSubmission: ownUnapproved),
                ),
            ],
          ),
          body: switch (state) {
            MachineDetailLoaded() => _MachineDetailBody(
                header: ApprovalBanner(
                  status: state.machine.approvalStatus,
                  rejectionReason: state.machine.rejectionReason,
                  submittedBy: isOwn ? null : state.machine.updatedByName,
                  canReview: isAdmin,
                  review: ({required bool approve, String? reason}) =>
                      context.read<ApprovalsRepository>().reviewMachine(
                            state.machine.id,
                            approve: approve,
                            reason: reason,
                          ),
                  onReviewed: _reload,
                ),
                machine: state.machine,
                signedInvoiceUrl: state.signedInvoiceUrl,
                isAdmin: isAdmin,
              ),
            MachinesError() => ErrorStateWidget(rawError: state.message, onRetry: _reload),
            _ => Center(child: CircularProgressIndicator(color: DesignLook.link)),
          },
        );
      },
    );
  }
}

// ── Body ─────────────────────────────────────────────────────

class _MachineDetailBody extends StatelessWidget {
  const _MachineDetailBody({
    required this.header,
    required this.machine,
    required this.isAdmin,
    this.signedInvoiceUrl,
  });

  final Widget header;
  final InstalledMachine machine;
  final bool isAdmin;
  final String? signedInvoiceUrl;

  @override
  Widget build(BuildContext context) {
    final isDesktop = MediaQuery.sizeOf(context).width >= AppConstants.tabletBreakpoint;
    final facts = machineFacts(machine);
    final card = _MachineCard(machine: machine);
    final sections = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.lg,
      children: [
        if (facts.isNotEmpty) _Facts(facts),
        if (machine.parts.isNotEmpty) _Parts(machine.parts),
        // Admins only: it leads to the bills with their prices.
        if (isAdmin) _PurchasedParts(machineId: machine.id),
        _Engineers(machine: machine, isAdmin: isAdmin),
        if (machine.invoiceUrl != null) _Invoice(machine: machine, signedUrl: signedInvoiceUrl),
      ],
    );
    return SingleChildScrollView(
      padding: EdgeInsets.all(isDesktop ? AppSpacing.xl : AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          if (isDesktop)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: 320, child: card),
                const SizedBox(width: AppSpacing.lg),
                Expanded(child: sections),
              ],
            )
          else ...[
            card,
            const SizedBox(height: AppSpacing.lg),
            sections,
          ],
        ],
      ),
    );
  }
}

TextStyle get _name => DesignType.elms(16, DesignInk.primary, FontWeight.w500);
TextStyle get _value => DesignType.elms(15, DesignInk.primary, FontWeight.w400).copyWith(height: 1.35);
TextStyle get _small => DesignType.elms(14, DesignInk.subtitle, FontWeight.w400).copyWith(height: 1.35);
const _rowPadding = EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm);

// ── What it is, and its warranty ─────────────────────────────

class _MachineCard extends StatelessWidget {
  const _MachineCard({required this.machine});
  final InstalledMachine machine;

  @override
  Widget build(BuildContext context) {
    final m = machine;
    final fmt = DateFormat('d MMM yyyy');
    final (warranty, color) = warrantyStatus(m);
    final hasWarranty = m.warrantyPeriod > 0;
    final author = _small.copyWith(fontSize: 13);
    final divider = Divider(height: AppSpacing.xl, color: DesignLook.hairline);
    return DesignCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('${m.brand} ${m.model}', style: DesignType.elms(22, DesignInk.primary, FontWeight.w600)),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (m.serialNumber?.isNotEmpty ?? false) ClientTag(m.serialNumber!),
              Text(m.machineType.label, style: _small),
            ],
          ),
          divider,
          Text(warranty, style: DesignType.elms(18, color, FontWeight.w600)),
          const SizedBox(height: 4),
          Text(
            hasWarranty
                ? '${m.warrantyPeriod}-month warranty, '
                    '${fmt.format(m.installationDate)} to ${fmt.format(m.warrantyExpiryDate)}'
                : 'Installed ${fmt.format(m.installationDate)}',
            style: _small.copyWith(fontFeatures: tabularFigures),
          ),
          if (hasWarranty) ...[
            const SizedBox(height: AppSpacing.sm),
            WarrantyTimeline(m),
          ],
          if (m.notes?.isNotEmpty ?? false) ...[divider, Text(m.notes!, style: _value)],
          divider,
          if (m.installationEngineerName?.isNotEmpty ?? false) ...[
            Text('Installed by ${m.installationEngineerName}', style: author),
            const SizedBox(height: 4),
          ],
          UpdatedByLabel(name: m.createdByName, at: m.createdAt, prefix: 'Added by', style: author),
          const SizedBox(height: 4),
          UpdatedByLabel(name: m.updatedByName, at: m.updatedAt, style: author),
        ],
      ),
    );
  }
}

// ── Details ──────────────────────────────────────────────────

typedef FactGroup = (String title, List<(String, String)> rows);

/// What is filled in about a machine, group by group.
List<FactGroup> machineFacts(InstalledMachine m) {
  FactGroup group(String title, List<(String, String?)> rows) => (
        title,
        [
          for (final (label, value) in rows)
            if (value != null && value.trim().isNotEmpty) (label, value),
        ],
      );
  return [
    if (m.machineType == MachineType.printer)
      group('Printer', [
        ('AE title', m.printerAe),
        ('IP address 1', m.printerIp1),
        ('IP address 2', m.printerIp2),
        ('Port', m.printerPort),
        ('PC version', m.printerPcVersion),
        ('MB version', m.printerMbVersion),
        ('Imager version', m.printerImagerVersion),
      ]),
    if (m.machineType == MachineType.xRay)
      group('X-ray serial numbers', [
        ('Console', m.xrayConsoleSl),
        ('Tube', m.xrayTubeSl),
        ('Generator', m.xrayGeneratorSl),
      ]),
    if (m.machineType == MachineType.fpd)
      group('Detector and software', [
        ('Acquisition ID', m.fpdAcqId),
        ('Software', m.fpdSoftware),
        ('Software version', m.fpdVersion),
        ('Module', m.fpdModule),
        ('License key', m.fpdLicense),
        ('License type', m.fpdLicenseType),
        ('Dongle serial', m.fpdDongleSerial),
      ]),
    group('Workstation PC', [
      ('CPU', m.pcCpu),
      ('RAM', m.pcRam),
      ('Storage', m.pcStorage),
      ('Operating system', m.pcOs),
      ('Motherboard', m.pcMobo),
      ('LAN ports', m.pcLanPorts?.toString()),
    ]),
    group('Network', [
      for (final (i, ip) in m.assignedIps.indexed) (m.assignedIps.length == 1 ? 'IP address' : 'IP address ${i + 1}', ip),
    ]),
    group('Other', [for (final e in m.customMetadata.entries) (machineDetailNames[e.key] ?? e.key, e.value)]),
  ].where((g) => g.$2.isNotEmpty).toList();
}

class _Facts extends StatelessWidget {
  const _Facts(this.groups);
  final List<FactGroup> groups;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHeader(title: 'Details'),
          DesignRowCard(
            children: [
              for (final (title, rows) in groups)
                Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: AppSpacing.xs,
                    children: [
                      Text(title, style: _name),
                      for (final (label, value) in rows)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(flex: 4, child: Text(label, style: _small)),
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(
                              flex: 5,
                              child: Text(value, style: _value.copyWith(fontFeatures: tabularFigures)),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      );
}

// ── Parts ────────────────────────────────────────────────────

class _Parts extends StatelessWidget {
  const _Parts(this.parts);
  final List<MachinePart> parts;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHeader(title: 'Parts'),
          DesignRowCard(
            children: [
              for (final p in parts)
                Container(
                  width: double.infinity,
                  padding: _rowPadding,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 4,
                    children: [
                      Text(p.partName, style: _name),
                      Text(
                        p.serialNumber.isEmpty ? 'No serial number' : 'S/N ${p.serialNumber}',
                        style: _small.copyWith(fontFeatures: tabularFigures),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      );
}

/// Parts from vendor bills linked to this machine.
class _PurchasedParts extends StatefulWidget {
  const _PurchasedParts({required this.machineId});
  final String machineId;

  @override
  State<_PurchasedParts> createState() => _PurchasedPartsState();
}

class _PurchasedPartsState extends State<_PurchasedParts> {
  late Future<List<MachinePurchasedPart>> _parts = _fetch();

  Future<List<MachinePurchasedPart>> _fetch() =>
      context.read<PurchasesRepository>().getPartsForMachine(widget.machineId);

  void _reload() => setState(() {
        _parts = _fetch();
      });

  Future<void> _openBill(String billId) async {
    await context.push('/purchases/$billId');
    if (mounted) _reload(); // links may have changed
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<MachinePurchasedPart>>(
        future: _parts,
        builder: (context, snap) {
          final parts = snap.data;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SectionHeader(title: 'Purchased parts'),
              if (snap.hasError)
                Row(
                  children: [
                    Expanded(
                      child: Text('Could not load purchased parts', style: _small.copyWith(color: DesignLook.dangerText)),
                    ),
                    TextButton(
                      onPressed: _reload,
                      style: TextButton.styleFrom(foregroundColor: DesignLook.link),
                      child: const Text('Try again'),
                    ),
                  ],
                )
              else if (parts == null)
                LinearProgressIndicator(minHeight: 2, color: DesignLook.link)
              else if (parts.isEmpty)
                Text('None yet. Link a part to this machine from its bill in Purchases.', style: _small)
              else
                DesignRowCard(
                  children: [
                    for (final p in parts)
                      InkWell(
                        onTap: () => _openBill(p.billId),
                        child: Padding(
                          padding: _rowPadding,
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  spacing: 4,
                                  children: [
                                    Text(p.item.description, style: _name),
                                    Text(
                                      'S/N ${p.serial.serialNo} · ${p.billNo} · ${formatBillDate(p.item.billDate)}',
                                      style: _small.copyWith(fontFeatures: tabularFigures),
                                    ),
                                    WarrantyLabel(item: p.item),
                                  ],
                                ),
                              ),
                              Icon(Icons.chevron_right_rounded, size: 20, color: DesignInk.subtitle),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
            ],
          );
        },
      );
}

// ── Engineers ────────────────────────────────────────────────

class _Engineers extends StatelessWidget {
  const _Engineers({required this.machine, required this.isAdmin});
  final InstalledMachine machine;
  final bool isAdmin;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHeader(title: 'Engineers'),
          if (machine.engineers.isEmpty)
            Text('No engineers assigned', style: _small)
          else
            DesignRowCard(
              children: [
                for (final e in machine.engineers)
                  Padding(
                    padding: _rowPadding,
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 4,
                            children: [
                              Text(e.name, style: e.isActive ? _name : _name.copyWith(color: DesignInk.subtitle)),
                              Text(
                                '${e.phone ?? 'No phone number'} · ${e.statusLabel}',
                                style: _small.copyWith(fontFeatures: tabularFigures),
                              ),
                            ],
                          ),
                        ),
                        if (isAdmin)
                          IconButton(
                            icon: const Icon(Icons.edit_rounded, size: 20),
                            color: DesignInk.subtitle,
                            tooltip: 'Edit engineer',
                            onPressed: () => EngineerFormSheet.show(context, machineId: machine.id, engineer: e),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
        ],
      );
}

// ── Invoice ──────────────────────────────────────────────────

class _Invoice extends StatelessWidget {
  const _Invoice({required this.machine, this.signedUrl});
  final InstalledMachine machine;
  final String? signedUrl;

  void _view(BuildContext context) => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => InvoiceViewerScreen(
            signedUrl: signedUrl!,
            title: 'Invoice, ${machine.brand} ${machine.model}',
          ),
        ),
      );

  Future<void> _download(BuildContext context) async {
    final uri = Uri.parse(signedUrl!);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else if (context.mounted) {
      AppFeedback.error(context, 'Could not open the invoice.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final path = machine.invoiceUrl!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader(title: 'Invoice'),
        DesignCard(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(path.split('/').last, style: _name),
              const SizedBox(height: 4),
              Text(signedUrl == null ? 'PDF' : 'PDF, ready for 1 hour', style: _small),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: signedUrl == null
                    ? [
                        OutlinedButton(
                          onPressed: () => context.read<MachinesBloc>().add(MachineInvoiceUrlRequested(path)),
                          style: DesignLook.outlinePill(DesignInk.primary),
                          child: const Text('Get invoice'),
                        ),
                      ]
                    : [
                        ElevatedButton(
                          onPressed: () => _view(context),
                          style: DesignLook.pill(DesignLook.action),
                          child: const Text('View'),
                        ),
                        OutlinedButton(
                          onPressed: () => _download(context),
                          style: DesignLook.outlinePill(DesignInk.primary),
                          child: const Text('Download'),
                        ),
                      ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
