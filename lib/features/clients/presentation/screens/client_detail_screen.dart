// lib/features/clients/presentation/screens/client_detail_screen.dart

import '../../../../core/shell/shell_bar.dart';
import '../../../challans/presentation/widgets/client_challans_panel.dart';
import '../../../ledger/presentation/client_ledger_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/utils/feedback.dart';
import '../../../../core/widgets/error_state_widget.dart';
import '../../../../shared/widgets/updated_by_label.dart';
import '../../../approvals/data/models/approval_status.dart';
import '../../../approvals/data/repositories/approvals_repository.dart';
import '../../../approvals/presentation/approval_widgets.dart';
import '../../../approvals/presentation/delete_or_request.dart';
import '../../../machines/data/models/installed_machine.dart';
import '../../../machines/presentation/bloc/machines_bloc.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../../../config/data/repositories/config_repository.dart';
import '../../../config/presentation/bloc/config_bloc.dart';
import '../../data/repositories/clients_repository.dart';
import '../../data/models/hospital_client.dart';
import '../bloc/clients_bloc.dart';
import 'add_client_page.dart';
import 'client_pin_sheet.dart';
import 'service_history_panel.dart';
import '../../../machines/presentation/screens/add_machine_page.dart';

class ClientDetailScreen extends StatefulWidget {
  const ClientDetailScreen({super.key, required this.clientId});
  final String clientId;

  @override
  State<ClientDetailScreen> createState() => _ClientDetailScreenState();
}

class _ClientDetailScreenState extends State<ClientDetailScreen> {
  HospitalClient? _client;
  bool _loadingClient = true;
  String? _clientError;

  @override
  void initState() {
    super.initState();
    _loadClient();
    _fetchMachines();
  }

  void _fetchMachines() {
    context.read<MachinesBloc>().add(MachinesFetchRequested(widget.clientId));
  }

  Future<void> _loadClient() async {
    setState(() {
      _loadingClient = true;
      _clientError = null;
    });
    try {
      final repo = context.read<ClientsRepository>();
      final client = await repo.getClientById(widget.clientId);
      if (mounted) {
        setState(() {
          _client = client;
          _loadingClient = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _clientError = e.toString();
          _loadingClient = false;
        });
      }
    }
  }

  Future<void> _openEdit() async {
    if (_client == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => MultiBlocProvider(
          providers: [
            BlocProvider.value(value: context.read<ClientsBloc>()),
            BlocProvider(
              create: (_) => ConfigBloc(
                repository: context.read<ConfigRepository>(),
              )..add(ConfigLoadRequested()),
            ),
          ],
          child: AddClientPage(existingClient: _client),
        ),
      ),
    );
    _loadClient();
  }

  Future<void> _editPin() async {
    final client = _client;
    if (client == null) return;
    final updated = await showClientPinSheet(context, client);
    if (updated != null && mounted) {
      setState(() => _client = updated);
      AppFeedback.success(
        context,
        updated.hasLocation ? 'Map pin saved.' : 'Map pin cleared.',
      );
    }
  }

  Future<void> _openAddMachine() async {
    if (_client == null) return;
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
          child: AddMachinePage(hospitalId: widget.clientId),
        ),
      ),
    );
    if (result == true && mounted) {
      _fetchMachines();
      final auth = context.read<AuthBloc>().state;
      final needsApproval = auth is AuthAuthenticated && auth.profile.needsApproval;
      AppFeedback.success(
        context,
        needsApproval ? 'Machine submitted for admin approval.' : 'Machine added.',
      );
    }
  }

  Future<void> _deleteClient() async {
    final client = _client;
    if (client == null) return;
    final deleted = await deleteOrRequest(
      context,
      target: DeletionTarget.client,
      id: client.id,
      label: client.name,
      link: '/clients/${client.id}',
      ownSubmission: _isOwnUnapproved(client),
      consequence: 'This deletes "${client.name}". '
          'Clients that still have machines cannot be deleted.',
      deleteNow: () => context.read<ClientsRepository>().deleteClient(client.id),
    );
    if (deleted && mounted) {
      context.read<ClientsBloc>().add(const ClientsFetchRequested(forceRefresh: true));
      context.go('/clients');
    }
  }

  String? get _myId {
    final auth = context.read<AuthBloc>().state;
    return auth is AuthAuthenticated ? auth.profile.id : null;
  }

  bool _isOwnUnapproved(HospitalClient client) =>
      client.createdBy != null &&
      client.createdBy == _myId &&
      client.approvalStatus != ApprovalStatus.approved;

  void _showErrorSnackBar(String errorMessage) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          errorMessage,
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w500),
        ),
        backgroundColor: Colors.redAccent.shade700,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        action: SnackBarAction(
          label: 'RETRY',
          textColor: Colors.amberAccent,
          onPressed: _fetchMachines,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    final isDesktop = width >= AppConstants.tabletBreakpoint;
    final authState = context.watch<AuthBloc>().state;
    final profile = authState is AuthAuthenticated ? authState.profile : null;
    final isAdmin = profile?.isAdmin ?? false;
    final client = _client;
    final isOwn = client != null && client.createdBy != null && client.createdBy == profile?.id;
    final ownPending = isOwn && client.approvalStatus == ApprovalStatus.pending;
    final canEdit = isAdmin || ownPending;
    // Super admins delete, admins request deletion, submitters withdraw.
    final canDelete = (profile?.isAdmin ?? false) ||
        (isOwn && client.approvalStatus != ApprovalStatus.approved);
    final canAddMachine = (profile?.canSubmit ?? false) &&
        client != null &&
        (client.approvalStatus == ApprovalStatus.approved || isOwn);

    return Scaffold(
      backgroundColor: AppColors.surface0,
      appBar: ShellBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => context.go('/clients'),
        ),
        title: Text(
          _client?.name ?? 'Client Detail',
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          if (canEdit && _client != null)
            IconButton(
              icon: const Icon(Icons.edit_rounded),
              tooltip: 'Edit client',
              onPressed: _openEdit,
            ),
          if (canDelete && _client != null)
            IconButton(
              icon: const Icon(Icons.delete_rounded),
              tooltip: 'Delete client',
              color: AppColors.error,
              onPressed: _deleteClient,
            ),
        ],
      ),
      body: _loadingClient
          ? const Center(child: CircularProgressIndicator())
          : _clientError != null
              ? ErrorStateWidget(
                  rawError: _clientError!,
                  onRetry: () {
                    _loadClient();
                    _fetchMachines();
                  },
                )
              : _client == null
                  ? const Center(child: Text('Client not found.'))
                  : BlocListener<MachinesBloc, MachinesState>(
                      listener: (context, state) {
                        if (state is MachinesError) {
                          _showErrorSnackBar(state.message);
                        }
                      },
                      child: SingleChildScrollView(
                        padding: EdgeInsets.all(
                          isDesktop ? AppSpacing.xl : AppSpacing.md,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ApprovalBanner(
                              status: _client!.approvalStatus,
                              rejectionReason: _client!.rejectionReason,
                              submittedBy: isOwn ? null : _client!.updatedByName,
                              canReview: isAdmin,
                              review: ({required bool approve, String? reason}) =>
                                  context.read<ApprovalsRepository>().reviewClient(
                                        _client!.id,
                                        approve: approve,
                                        reason: reason,
                                      ),
                              onReviewed: () {
                                _loadClient();
                                context.read<ClientsBloc>().add(
                                    const ClientsFetchRequested(forceRefresh: true));
                              },
                            ),
                            isDesktop
                            ? Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  SizedBox(
                                    width: 320,
                                    child: _ClientProfileCard(
                                      client: _client!,
                                      onEditPin: isAdmin ? _editPin : null,
                                    ),
                                  ),
                                  const SizedBox(width: AppSpacing.lg),
                                  Expanded(
                                    child: _MachinesList(
                                      canAdd: canAddMachine,
                                      clientId: widget.clientId,
                                      onAddMachine: _openAddMachine,
                                      onRetry: _fetchMachines,
                                    ),
                                  ),
                                ],
                              )
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _ClientProfileCard(
                                    client: _client!,
                                    onEditPin: isAdmin ? _editPin : null,
                                  ),
                                  const SizedBox(height: AppSpacing.lg),
                                  _MachinesList(
                                    canAdd: canAddMachine,
                                    clientId: widget.clientId,
                                    onAddMachine: _openAddMachine,
                                    onRetry: _fetchMachines,
                                  ),
                                ],
                              ),
                            if (profile?.canSeeEngineers ?? false) ...[
                              const SizedBox(height: AppSpacing.lg),
                              ServiceHistoryPanel(clientId: widget.clientId),
                            ],
                            if (profile?.canUsePortal ?? false) ...[
                              const SizedBox(height: AppSpacing.lg),
                              ClientLedgerPanel(clientId: widget.clientId),
                              const SizedBox(height: AppSpacing.lg),
                              ClientChallansPanel(clientId: widget.clientId),
                            ],
                          ],
                        ),
                      ),
                    ),
    );
  }
}

// ── Client Profile Card ──────────────────────────────────────

class _ClientProfileCard extends StatelessWidget {
  const _ClientProfileCard({required this.client, this.onEditPin});
  final HospitalClient client;

  /// Admins only: set, move or clear the map pin.
  final VoidCallback? onEditPin;

  Future<void> _makeCall(BuildContext context, String phoneNumber) async {
    final cleanNumber = phoneNumber.replaceAll(RegExp(r'[^\d+]'), '');
    final Uri url = Uri.parse('tel:$cleanNumber');
    try {
      if (await canLaunchUrl(url)) {
        await launchUrl(url);
      } else {
        if (context.mounted) {
          AppFeedback.error(context, 'Could not initiate connection to $phoneNumber');
        }
      }
    } catch (e) {
      if (context.mounted) {
        AppFeedback.error(context, 'Error launching system phone service.');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: AppColors.surface1,
        borderRadius: AppRadius.card,
        border: Border.all(color: AppColors.surface2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'FACILITY PROFILE',
            style: theme.textTheme.labelSmall?.copyWith(
              letterSpacing: 1.5,
              color: AppColors.textTertiary,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Text(client.name, style: theme.textTheme.headlineSmall),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              _Badge(label: client.division.label, accent: true),
              _Badge(label: client.facilityType.label),
              if (client.genre.isNotEmpty)
                _Badge(label: client.genre, color: AppColors.surface3),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          const Divider(),
          const SizedBox(height: AppSpacing.md),
          if (client.clientCode.isNotEmpty) ...[
            _InfoRow(
              icon: Icons.badge_rounded,
              label: 'Client ID',
              value: client.clientCode,
            ),
            const SizedBox(height: AppSpacing.xs),
          ],
          _InfoRow(
            icon: Icons.location_on_rounded,
            label: 'Address',
            value: client.address,
          ),
          if (client.district.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs),
            _InfoRow(
              icon: Icons.map_rounded,
              label: 'District',
              value: client.district,
            ),
          ],
          const SizedBox(height: AppSpacing.xs),
          _InfoRow(
            icon: Icons.pin_drop_rounded,
            label: client.hasLocation && client.locationSetBy != null
                ? 'Map pin · set by ${client.locationSetBy}'
                : 'Map pin',
            value: client.hasLocation
                ? '${client.latitude!.toStringAsFixed(5)}, '
                    '${client.longitude!.toStringAsFixed(5)}'
                : 'Not set',
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (client.hasLocation)
                  IconButton(
                    icon: const Icon(Icons.map_rounded, size: 20),
                    tooltip: 'Open in Maps',
                    onPressed: () => openInMaps(context, client),
                  ),
                if (onEditPin != null)
                  IconButton(
                    icon: Icon(
                      client.hasLocation
                          ? Icons.edit_location_alt_rounded
                          : Icons.add_location_alt_rounded,
                      size: 20,
                    ),
                    tooltip: client.hasLocation ? 'Move or clear pin' : 'Set pin',
                    onPressed: onEditPin,
                  ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            'CONTACT PERSON',
            style: theme.textTheme.labelSmall?.copyWith(
              letterSpacing: 1.5,
              color: AppColors.textTertiary,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          _InfoRow(
            icon: Icons.person_rounded,
            label: 'Name',
            value: client.contactPersonName,
          ),
          const SizedBox(height: AppSpacing.xs),
          _InfoRow(
            icon: Icons.badge_rounded,
            label: 'Designation',
            value: client.contactPersonDesignation,
          ),
          const SizedBox(height: AppSpacing.xs),
          _InfoRow(
            icon: Icons.phone_rounded,
            label: 'Phone',
            value: client.contactPersonPhone.isNotEmpty
                ? client.contactPersonPhone
                : 'Not Provided',
            trailing: client.contactPersonPhone.isNotEmpty
                ? IconButton(
                    icon: const Icon(Icons.call_rounded,
                        color: AppColors.success, size: 20,),
                    tooltip: 'Call individual contact',
                    style: IconButton.styleFrom(
                      backgroundColor: AppColors.success.withValues(alpha: 0.12),
                      padding: const EdgeInsets.all(AppSpacing.xs),
                    ),
                    onPressed: () => _makeCall(context, client.contactPersonPhone),
                  )
                : null,
          ),
          const SizedBox(height: AppSpacing.md),
          UpdatedByLabel(
            name: client.createdByName,
            at: client.createdAt,
            prefix: 'Added by',
          ),
          UpdatedByLabel(name: client.updatedByName, at: client.updatedAt),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
    this.trailing,
  });
  final IconData icon;
  final String label;
  final String value;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Icon(icon, size: 16, color: AppColors.textTertiary),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: theme.textTheme.labelSmall),
              Text(
                value,
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: AppColors.textPrimary),
              ),
            ],
          ),
        ),
        if (trailing != null) ...[
          const SizedBox(width: AppSpacing.xs),
          trailing!,
        ],
      ],
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.label, this.accent = false, this.color});
  final String label;
  final bool accent;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final bg = color ?? (accent ? AppColors.accentSurface : AppColors.surface2);
    final fg = accent ? AppColors.accent : AppColors.textSecondary;
    final border = accent ? AppColors.accent : AppColors.surface3;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xxs,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: AppRadius.chip,
        border: Border.all(color: border),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(color: fg),
      ),
    );
  }
}

// ── Machines List ────────────────────────────────────────────

class _MachinesList extends StatelessWidget {
  const _MachinesList({
    required this.canAdd,
    required this.clientId,
    required this.onAddMachine,
    required this.onRetry,
  });
  final bool canAdd;
  final String clientId;
  final VoidCallback onAddMachine;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                'Installed Machines',
                style: theme.textTheme.titleLarge,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            if (canAdd)
              OutlinedButton.icon(
                onPressed: onAddMachine,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Add Machine'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 40),
                ),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        BlocBuilder<MachinesBloc, MachinesState>(
          builder: (context, state) {
            if (state is MachinesLoading) {
              return const Center(child: CircularProgressIndicator());
            }
            if (state is MachinesError) {
              return ErrorStateWidget(
                rawError: state.message,
                onRetry: onRetry,
              );
            }
            if (state is MachinesLoaded) {
              if (state.machines.isEmpty) {
                return Container(
                  padding: const EdgeInsets.all(AppSpacing.xl),
                  decoration: BoxDecoration(
                    color: AppColors.surface1,
                    borderRadius: AppRadius.card,
                    border: Border.all(color: AppColors.surface2),
                  ),
                  child: Center(
                    child: Column(
                      children: [
                        Icon(Icons.precision_manufacturing_rounded,
                            size: 40, color: AppColors.surface3,),
                        const SizedBox(height: AppSpacing.sm),
                        Text('No machines installed yet.',
                            style: theme.textTheme.bodyMedium,),
                        if (canAdd) ...[
                          const SizedBox(height: AppSpacing.sm),
                          OutlinedButton(
                            onPressed: onAddMachine,
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 40),
                            ),
                            child: const Text('Add first machine'),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              }
              return Column(
                children: state.machines
                    .map((m) => Padding(
                          padding:
                              const EdgeInsets.only(bottom: AppSpacing.sm),
                          child: _MachineCard(
                            machine: m,
                            clientId: clientId,
                          ),
                        ),)
                    .toList(),
              );
            }
            return const SizedBox.shrink();
          },
        ),
      ],
    );
  }
}

class _MachineCard extends StatelessWidget {
  const _MachineCard({required this.machine, required this.clientId});
  final InstalledMachine machine;
  final String clientId;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fmt = DateFormat('d MMM yyyy');

    final Color warrantyColor;
    final String warrantyLabel;
    if (!machine.isWarrantyActive) {
      warrantyColor = AppColors.error;
      warrantyLabel = 'Warrenty Expired';
    } else if (machine.isWarrantyExpiringSoon) {
      warrantyColor = AppColors.warning;
      warrantyLabel = '${machine.warrantyLeftMonths} Month remaining';
    } else {
      warrantyColor = AppColors.success;
      warrantyLabel = '${machine.warrantyLeftMonths} Month remaining';
    }

    return Material(
      color: AppColors.surface1,
      borderRadius: AppRadius.card,
      child: InkWell(
        onTap: () => context.push('/clients/$clientId/machine/${machine.id}'),
        borderRadius: AppRadius.card,
        child: Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            borderRadius: AppRadius.card,
            border: Border.all(color: AppColors.surface2),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                '${machine.brand} ${machine.model}',
                                style: theme.textTheme.titleSmall,
                              ),
                            ),
                            if (machine.approvalStatus != ApprovalStatus.approved) ...[
                              const SizedBox(width: AppSpacing.xs),
                              ApprovalChip(status: machine.approvalStatus),
                            ],
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          machine.machineType.label,
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  _WarrantyBadge(
                    color: warrantyColor,
                    label: warrantyLabel,
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  value: machine.warrantyProgressFraction,
                  minHeight: 4,
                  backgroundColor: AppColors.surface3,
                  valueColor: AlwaysStoppedAnimation<Color>(warrantyColor),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Row(
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.xs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.calendar_today_rounded,
                                size: 12, color: AppColors.textTertiary,),
                            const SizedBox(width: 4),
                            Text(
                              'Installed ${fmt.format(machine.installationDate)}',
                              style: theme.textTheme.bodySmall,
                            ),
                          ],
                        ),
                        if (machine.parts.isNotEmpty)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.build_rounded,
                                  size: 12, color: AppColors.textTertiary,),
                              const SizedBox(width: 4),
                              Text(
                                '${machine.parts.length} part(s)',
                                style: theme.textTheme.bodySmall,
                              ),
                            ],
                          ),
                        if (machine.engineers.isNotEmpty)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.engineering_rounded,
                                  size: 12, color: AppColors.textTertiary,),
                              const SizedBox(width: 4),
                              Text(
                                '${machine.engineers.length} engineer(s)',
                                style: theme.textTheme.bodySmall,
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded,
                      size: 18, color: AppColors.textTertiary,),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WarrantyBadge extends StatelessWidget {
  const _WarrantyBadge({required this.color, required this.label});
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xxs,
        ),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: AppRadius.chip,
          border: Border.all(color: color.withValues(alpha: 0.4)),
        ),
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: color,
            fontWeight: FontWeight.w700,
          ),
        ),
      );
}