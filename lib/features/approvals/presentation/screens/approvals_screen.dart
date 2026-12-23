// lib/features/approvals/presentation/screens/approvals_screen.dart

import '../../../../core/shell/shell_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/design_type.dart';
import '../../../../core/utils/error_formatter.dart';
import '../../../../core/utils/feedback.dart';
import '../../../auth/data/models/user_profile.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../../../clients/data/models/hospital_client.dart';
import '../../../clients/presentation/bloc/clients_bloc.dart';
import '../../../notifications/presentation/notifications_cubit.dart';
import '../../data/models/deletion_request.dart';
import '../../data/repositories/approvals_repository.dart';
import '../delete_or_request.dart';
import '../../../../core/shell/sub_page.dart';
import '../../../../shared/widgets/design_kit.dart';

/// Admins review data entry submissions here; super admins also decide
/// deletion requests. Admins see the status of their own requests.
class ApprovalsScreen extends StatefulWidget {
  const ApprovalsScreen({super.key});

  @override
  State<ApprovalsScreen> createState() => _ApprovalsScreenState();
}

class _ApprovalsScreenState extends State<ApprovalsScreen> {
  List<HospitalClient> _clients = const [];
  List<PendingMachine> _machines = const [];
  List<DeletionRequest> _deletions = const [];
  bool _loading = true;
  Object? _error;
  final Set<String> _busy = {};

  ApprovalsRepository get _repo => context.read<ApprovalsRepository>();

  @override
  void initState() {
    super.initState();
    _load(refresh: false);
  }

  Future<void> _load({bool refresh = true}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        _repo.fetchPendingClients(refresh: refresh),
        _repo.fetchPendingMachines(refresh: refresh),
        _repo.fetchDeletionRequests(refresh: refresh),
      ]);
      if (!mounted) return;
      setState(() {
        _clients = results[0] as List<HospitalClient>;
        _machines = results[1] as List<PendingMachine>;
        _deletions = results[2] as List<DeletionRequest>;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Runs a review action for the item [key], then reloads everything.
  Future<void> _run(String key, Future<void> Function() action, String done) async {
    setState(() => _busy.add(key));
    try {
      await action();
      if (!mounted) return;
      AppFeedback.success(context, done);
      context.read<NotificationsCubit>().refresh();
      context.read<ClientsBloc>().add(const ClientsFetchRequested(forceRefresh: true));
      await _load();
    } catch (e) {
      if (mounted) AppFeedback.error(context, ErrorFormatter.format(e));
    } finally {
      if (mounted) setState(() => _busy.remove(key));
    }
  }

  Future<String?> _askRejectReason() => askForText(
        context,
        title: 'Reject submission',
        message: 'The submitter will see your reason',
        hint: 'Reason (optional)',
        confirmLabel: 'Reject',
        destructive: true,
      );

  Future<void> _reviewClient(HospitalClient c, bool approve) async {
    String? reason;
    if (!approve) {
      reason = await _askRejectReason();
      if (reason == null) return;
    }
    await _run(
      c.id,
      () => _repo.reviewClient(c.id, approve: approve, reason: reason),
      approve ? '${c.name} approved' : '${c.name} rejected',
    );
  }

  Future<void> _reviewMachine(PendingMachine p, bool approve) async {
    String? reason;
    if (!approve) {
      reason = await _askRejectReason();
      if (reason == null) return;
    }
    final m = p.machine;
    await _run(
      m.id,
      () => _repo.reviewMachine(m.id, approve: approve, reason: reason),
      approve ? '${m.brand} ${m.model} approved' : '${m.brand} ${m.model} rejected',
    );
  }

  Future<void> _reviewDeletion(DeletionRequest r, bool approve) async {
    final String? note;
    if (approve) {
      note = await askForText(
        context,
        title: 'Delete ${r.targetLabel}?',
        message: 'The ${r.kindLabel.toLowerCase()} goes to the Trash, where it can be restored for a few days.',
        hint: 'Note for ${r.requestedByName ?? 'the admin'} (optional)',
        confirmLabel: 'Delete',
        destructive: true,
      );
    } else {
      note = await askForText(
        context,
        title: 'Keep ${r.targetLabel}?',
        message: 'The deletion request will be rejected',
        hint: 'Reason (optional)',
        confirmLabel: 'Reject request',
      );
    }
    if (note == null) return;
    await _run(
      r.id,
      () => _repo.reviewDeletion(r.id, approve: approve, note: note),
      approve ? '${r.targetLabel} deleted' : 'Deletion request rejected',
    );
  }

  Future<void> _cancelDeletion(DeletionRequest r) =>
      _run(r.id, () => _repo.cancelDeletionRequest(r.id), 'Request cancelled');

  /// Reject and Approve (or Delete) for the item [key].
  List<Widget> _decide(
    String key, {
    required VoidCallback onApprove,
    required VoidCallback onReject,
    bool delete = false,
  }) {
    final busy = _busy.contains(key);
    return [
      OutlinedButton(
        onPressed: busy ? null : onReject,
        style: DesignLook.outlinePill(DesignLook.dangerText),
        child: const Text('Reject'),
      ),
      ElevatedButton(
        onPressed: busy ? null : onApprove,
        style: DesignLook.pill(delete ? DesignLook.destroy : DesignLook.approve),
        child: busy
            ? SizedBox.square(
                dimension: 16,
                child: CircularProgressIndicator(strokeWidth: 2, color: DesignInk.subtitle),
              )
            : Text(delete ? 'Delete' : 'Approve'),
      ),
    ];
  }

  Widget _myRequest(DeletionRequest r) {
    final (status, color) = switch (r.status) {
      'approved' => ('Deleted', DesignLook.approveText),
      'rejected' => ('Rejected', DesignLook.dangerText),
      _ => ('Waiting', DesignInk.subtitle),
    };
    final reviewer = firstNameOf(r.reviewedByName);
    return _ItemRow(
      icon: Icons.delete_outlined,
      title: r.targetLabel,
      detail: [
        r.kindLabel,
        if (!r.isPending && reviewer.isNotEmpty) '$status by $reviewer',
        if (r.reviewNote?.isNotEmpty ?? false) r.reviewNote!,
      ].join(' · '),
      signature: 'Requested ${DateFormat('d MMM yyyy').format(r.createdAt.toLocal())}',
      actionsInline: true,
      actions: [
        if (r.isPending)
          OutlinedButton(
            onPressed: _busy.contains(r.id) ? null : () => _cancelDeletion(r),
            style: DesignLook.outlinePill(DesignInk.primary),
            child: const Text('Cancel'),
          )
        else
          Text(status, style: DesignType.elms(14, color, FontWeight.w500)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthBloc>().state;
    if (auth is! AuthAuthenticated) return const SizedBox.shrink();
    final me = auth.profile;

    return Scaffold(
      backgroundColor: AppColors.surface0,
      appBar: ShellBar(
        leading: const SubPageBackButton(),
        title: const Text('Approvals'),
        actions: [
          if (me.isSuperAdmin)
            TextButton.icon(
              onPressed: () => context.push('/trash'),
              icon: const Icon(Icons.delete_outlined, size: 20),
              label: Text('Trash', style: DesignType.elms(15, DesignLook.link, FontWeight.w500)),
              style: TextButton.styleFrom(foregroundColor: DesignLook.link),
            ),
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _loading ? null : _load,
          ),
        ],
      ),
      body: _buildBody(me),
    );
  }

  Widget _buildBody(UserProfile me) {
    if (_loading && _clients.isEmpty && _machines.isEmpty && _deletions.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                ErrorFormatter.format(_error),
                textAlign: TextAlign.center,
                style: DesignType.elms(15, DesignInk.primary, FontWeight.w400),
              ),
              const SizedBox(height: AppSpacing.md),
              ElevatedButton.icon(
                onPressed: _load,
                style: DesignLook.pill(DesignLook.action),
                icon: const Icon(Icons.refresh_rounded, size: 20),
                label: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    final pendingDeletions = _deletions.where((r) => r.isPending).toList();
    final toReview = me.isSuperAdmin ? pendingDeletions : const <DeletionRequest>[];
    final mine = _deletions.where((r) => r.requestedBy == me.id).toList();

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: [
          _SectionTitle('New submissions', count: _clients.length + _machines.length),
          if (_clients.isEmpty && _machines.isEmpty)
            const _EmptyNote('Nothing waiting for approval')
          else
            DesignRowCard(
              children: [
                for (final c in _clients)
                  _ItemRow(
                    icon: Icons.local_hospital_outlined,
                    title: c.name,
                    // A set: district and division often share a name (Dhaka).
                    detail: {
                      'Client',
                      if (c.district.isNotEmpty) c.district,
                      c.division.label,
                      c.facilityType.label,
                    }.join(' · '),
                    signature: _signature('Sent', c.updatedByName, c.createdAt),
                    onTap: () => context.push('/clients/${c.id}'),
                    actions: _decide(c.id, onApprove: () => _reviewClient(c, true), onReject: () => _reviewClient(c, false)),
                  ),
                for (final p in _machines)
                  _ItemRow(
                    icon: Icons.precision_manufacturing_outlined,
                    title: '${p.machine.brand} ${p.machine.model}',
                    detail: 'Machine · ${p.machine.machineType.label} at ${p.clientName}',
                    signature: _signature('Sent', p.machine.updatedByName, p.machine.createdAt),
                    onTap: () => context.push('/clients/${p.machine.hospitalId}/machine/${p.machine.id}'),
                    actions: _decide(
                      p.machine.id,
                      onApprove: () => _reviewMachine(p, true),
                      onReject: () => _reviewMachine(p, false),
                    ),
                  ),
              ],
            ),
          const SizedBox(height: AppSpacing.lg),
          if (me.isSuperAdmin) ...[
            _SectionTitle('Deletion requests', count: toReview.length),
            if (toReview.isEmpty)
              const _EmptyNote('No deletion requests waiting')
            else
              DesignRowCard(
                children: [
                  for (final r in toReview)
                    _ItemRow(
                      icon: Icons.delete_outlined,
                      title: r.targetLabel,
                      detail: [r.kindLabel, if (r.reason?.isNotEmpty ?? false) 'Reason: ${r.reason}'].join(' · '),
                      signature: _signature('Requested', r.requestedByName, r.createdAt),
                      onTap: r.targetLink == null ? null : () => context.push(r.targetLink!),
                      actions: _decide(
                        r.id,
                        delete: true,
                        onApprove: () => _reviewDeletion(r, true),
                        onReject: () => _reviewDeletion(r, false),
                      ),
                    ),
                ],
              ),
          ] else ...[
            _SectionTitle('My deletion requests', count: mine.where((r) => r.isPending).length),
            if (mine.isEmpty)
              const _EmptyNote('You have not requested any deletions')
            else
              DesignRowCard(children: [for (final r in mine) _myRequest(r)]),
          ],
          const SizedBox(height: AppSpacing.xl),
        ],
      ),
    );
  }
}

/// Who sent an item and when; the same line on every item.
String _signature(String verb, String? by, DateTime at) {
  final local = at.toLocal();
  final thisYear = local.year == DateTime.now().year;
  return [
    by == null ? verb : '$verb by ${firstNameOf(by)}',
    DateFormat(thisYear ? 'd MMM, h:mm a' : 'd MMM yyyy, h:mm a').format(local),
  ].join(' · ');
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text, {required this.count});
  final String text;
  final int count;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Text.rich(
          TextSpan(
            text: text,
            style: DesignType.elms(15, DesignInk.primary, FontWeight.w600),
            children: [
              if (count > 0)
                TextSpan(text: '  $count', style: DesignType.elms(13, DesignInk.subtitle, FontWeight.w400)),
            ],
          ),
        ),
      );
}

class _EmptyNote extends StatelessWidget {
  const _EmptyNote(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => DesignCard(
        padding: const EdgeInsets.all(16),
        child: SizedBox(
          width: double.infinity,
          child: Text(text, style: DesignType.elms(14, DesignInk.subtitle, FontWeight.w400)),
        ),
      );
}

/// One item: what it is, its details and its signature line. [actions] sit
/// on the right when there is room, below the text on phones.
class _ItemRow extends StatelessWidget {
  const _ItemRow({
    required this.icon,
    required this.title,
    required this.detail,
    required this.signature,
    this.onTap,
    required this.actions,
    this.actionsInline = false,
  });

  final IconData icon;
  final String title;
  final String detail;
  final String signature;

  /// Opens the item; shown by the arrow after its title.
  final VoidCallback? onTap;
  final List<Widget> actions;

  /// Keep [actions] beside the text on phones too.
  final bool actionsInline;

  @override
  Widget build(BuildContext context) {
    final small = DesignType.elms(13, DesignInk.subtitle, FontWeight.w400);
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Flexible(child: Text(title, style: DesignType.elms(16, DesignInk.primary, FontWeight.w500))),
            if (onTap != null) Icon(Icons.chevron_right_rounded, size: 20, color: DesignInk.subtitle),
          ],
        ),
        const SizedBox(height: 4),
        Text(detail, style: small),
        const SizedBox(height: 4),
        Text(signature, style: small),
      ],
    );
    final buttons = Wrap(
      spacing: 8,
      runSpacing: 4,
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: actions,
    );

    return InkWell(
      onTap: onTap,
      child: LayoutBuilder(
        builder: (context, box) {
          final inline = actionsInline || box.maxWidth >= 600;
          return Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, inline ? 12 : 8),
            child: Row(
              children: [
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(icon, size: 20, color: DesignInk.subtitle),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            text,
                            if (!inline) ...[const SizedBox(height: 4), buttons],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (inline) ...[const SizedBox(width: 12), buttons],
              ],
            ),
          );
        },
      ),
    );
  }
}
