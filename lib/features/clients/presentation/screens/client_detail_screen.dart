// lib/features/clients/presentation/screens/client_detail_screen.dart

import '../../../../core/shell/shell_bar.dart';
import '../../../challans/presentation/widgets/client_challans_panel.dart';
import '../../../ledger/presentation/client_ledger_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/design_type.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/utils/feedback.dart';
import '../../../../core/widgets/error_state_widget.dart';
import '../../../../shared/widgets/client_tag.dart';
import '../../../../shared/widgets/design_kit.dart';
import '../../../../shared/widgets/section_header.dart';
import '../../../../shared/widgets/updated_by_label.dart';
import '../../../approvals/data/models/approval_status.dart';
import '../../../approvals/data/repositories/approvals_repository.dart';
import '../../../approvals/presentation/approval_widgets.dart';
import '../../../approvals/presentation/delete_or_request.dart';
import '../../../machines/presentation/bloc/machines_bloc.dart';
import '../../../auth/data/models/user_profile.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../../../config/data/repositories/config_repository.dart';
import '../../../config/presentation/bloc/config_bloc.dart';
import '../../data/repositories/clients_repository.dart';
import '../../data/models/hospital_client.dart';
import '../bloc/clients_bloc.dart';
import 'add_client_page.dart';
import 'client_pin_sheet.dart';
import 'installed_machines.dart';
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
      client.createdBy != null && client.createdBy == _myId && client.approvalStatus != ApprovalStatus.approved;

  @override
  Widget build(BuildContext context) {
    final isDesktop = MediaQuery.sizeOf(context).width >= AppConstants.tabletBreakpoint;
    final authState = context.watch<AuthBloc>().state;
    final profile = authState is AuthAuthenticated ? authState.profile : null;
    final isAdmin = profile?.isAdmin ?? false;
    final client = _client;
    final isOwn = client != null && client.createdBy != null && client.createdBy == profile?.id;
    final ownPending = isOwn && client.approvalStatus == ApprovalStatus.pending;
    final canEdit = isAdmin || ownPending;
    // Super admins delete, admins request deletion, submitters withdraw.
    final canDelete = (profile?.isAdmin ?? false) || (isOwn && client.approvalStatus != ApprovalStatus.approved);
    final canAddMachine =
        (profile?.canSubmit ?? false) && client != null && (client.approvalStatus == ApprovalStatus.approved || isOwn);

    return Scaffold(
      backgroundColor: AppColors.surface0,
      appBar: ShellBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => context.go('/clients'),
        ),
        // The name is the first thing on the page.
        title: const Text('Client'),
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
                  ? const Center(child: Text('Client not found'))
                  : SingleChildScrollView(
                      padding: EdgeInsets.all(isDesktop ? AppSpacing.xl : AppSpacing.md),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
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
                              context.read<ClientsBloc>().add(const ClientsFetchRequested(forceRefresh: true));
                            },
                          ),
                          _page(isDesktop, isAdmin, canAddMachine, profile),
                        ],
                      ),
                    ),
    );
  }

  Widget _page(bool isDesktop, bool isAdmin, bool canAddMachine, UserProfile? profile) {
    final card = _ClientProfileCard(client: _client!, onEditPin: isAdmin ? _editPin : null);
    final sections = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.lg,
      children: [
        _MachinesList(
          canAdd: canAddMachine,
          clientId: widget.clientId,
          onAddMachine: _openAddMachine,
          onRetry: _fetchMachines,
        ),
        if (profile?.canSeeEngineers ?? false) ServiceHistoryPanel(clientId: widget.clientId),
        if (profile?.canUsePortal ?? false) ...[
          ClientLedgerPanel(clientId: widget.clientId),
          ClientChallansPanel(clientId: widget.clientId),
        ],
      ],
    );
    return isDesktop
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 320, child: card),
              const SizedBox(width: AppSpacing.lg),
              Expanded(child: sections),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppSpacing.lg,
            children: [card, sections],
          );
  }
}

// ── Client Profile Card ──────────────────────────────────────

class _ClientProfileCard extends StatelessWidget {
  const _ClientProfileCard({required this.client, this.onEditPin});
  final HospitalClient client;

  /// Admins only: set, move or clear the map pin.
  final VoidCallback? onEditPin;

  Future<void> _call(BuildContext context) async {
    final url = Uri.parse('tel:${client.contactPersonPhone.replaceAll(RegExp(r'[^\d+]'), '')}');
    var ok = false;
    try {
      ok = await canLaunchUrl(url) && await launchUrl(url);
    } catch (_) {
      // Nothing here can place a call; said below.
    }
    if (!ok && context.mounted) AppFeedback.error(context, 'Could not call ${client.contactPersonPhone}');
  }

  @override
  Widget build(BuildContext context) {
    final c = client;
    final body = DesignType.elms(15, DesignInk.primary, FontWeight.w400).copyWith(height: 1.35);
    final small = DesignType.elms(14, DesignInk.subtitle, FontWeight.w400).copyWith(height: 1.35);
    final author = DesignType.elms(13, DesignInk.subtitle, FontWeight.w400).copyWith(height: 1.35);
    final link = TextButton.styleFrom(
      foregroundColor: DesignLook.link,
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
      textStyle: DesignType.elms(15, DesignLook.link, FontWeight.w500),
    );
    final divider = Divider(height: AppSpacing.xl, color: DesignLook.hairline);
    return DesignCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(c.name, style: DesignType.elms(22, DesignInk.primary, FontWeight.w600)),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (c.clientCode.isNotEmpty) ClientTag(c.clientCode),
              Text([c.facilityType.title, if (c.genre.isNotEmpty) c.genre].join(' · '), style: small),
            ],
          ),
          divider,
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 4,
                  children: [
                    Text(
                      c.contactPersonName.isEmpty ? 'No contact person' : c.contactPersonName,
                      style: DesignType.elms(16, DesignInk.primary, FontWeight.w500),
                    ),
                    if (c.contactPersonDesignation.isNotEmpty) Text(c.contactPersonDesignation, style: small),
                    Text(c.contactPersonPhone.isEmpty ? 'No phone number' : c.contactPersonPhone, style: body),
                  ],
                ),
              ),
              if (c.contactPersonPhone.isNotEmpty) ...[
                const SizedBox(width: AppSpacing.sm),
                ElevatedButton.icon(
                  onPressed: () => _call(context),
                  icon: const Icon(Icons.call_rounded, size: 18),
                  label: const Text('Call'),
                  style: DesignLook.pill(DesignLook.action, height: 44),
                ),
              ],
            ],
          ),
          divider,
          if (c.address.isNotEmpty) Text(c.address, style: body),
          const SizedBox(height: 4),
          Text(c.place, style: small),
          const SizedBox(height: 4),
          Text(
            c.hasLocation
                ? 'Map pin ${c.latitude!.toStringAsFixed(5)}, ${c.longitude!.toStringAsFixed(5)}'
                    '${c.locationSetBy == null ? '' : ', set by ${c.locationSetBy}'}'
                : 'No map pin',
            style: small,
          ),
          if (c.hasLocation || onEditPin != null)
            Transform.translate(
              // The text of the first link lines up with the lines above.
              offset: const Offset(-AppSpacing.xs, 0),
              child: Wrap(
                children: [
                  if (c.hasLocation)
                    TextButton(onPressed: () => openInMaps(context, c), style: link, child: const Text('Open in Maps')),
                  if (onEditPin != null)
                    TextButton(
                      onPressed: onEditPin,
                      style: link,
                      child: Text(c.hasLocation ? 'Move or clear pin' : 'Set pin'),
                    ),
                ],
              ),
            ),
          // The links above bring their own room for a finger.
          Divider(
              height: c.hasLocation || onEditPin != null ? AppSpacing.md : AppSpacing.xl, color: DesignLook.hairline),
          const SizedBox(height: 4),
          UpdatedByLabel(name: c.createdByName, at: c.createdAt, prefix: 'Added by', style: author),
          const SizedBox(height: 4),
          UpdatedByLabel(name: c.updatedByName, at: c.updatedAt, style: author),
        ],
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
  Widget build(BuildContext context) => BlocBuilder<MachinesBloc, MachinesState>(
        builder: (context, state) {
          final machines = state is MachinesLoaded ? state.machines : null;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionHeader(
                title: 'Installed machines',
                note: machines == null || machines.isEmpty ? null : warrantySummary(machines),
                trailing: !canAdd
                    ? null
                    : OutlinedButton.icon(
                        onPressed: onAddMachine,
                        icon: const Icon(Icons.add_rounded, size: 20),
                        label: const Text('Add machine'),
                        style: DesignLook.outlinePill(DesignInk.primary),
                      ),
              ),
              if (state is MachinesLoading) Center(child: CircularProgressIndicator(color: DesignLook.link)),
              if (state is MachinesError) ErrorStateWidget(rawError: state.message, onRetry: onRetry),
              if (machines != null)
                machines.isEmpty
                    ? Text(
                        'No machines installed yet',
                        style: DesignType.elms(15, DesignInk.subtitle, FontWeight.w400),
                      )
                    : InstalledMachines(machines: machines, clientId: clientId),
            ],
          );
        },
      );
}
