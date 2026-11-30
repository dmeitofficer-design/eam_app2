// lib/features/clients/presentation/screens/machine_config_page.dart
//
// Machine library editor: brand → model → genre, plus the plain option
// lists (brands, genres, machine types) the forms pick from.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/feedback.dart';
import '../../../config/data/models/machine_config.dart';
import '../../../config/presentation/bloc/config_bloc.dart';
import '../../../config/presentation/widgets/library_field.dart';
import '../../../approvals/data/repositories/approvals_repository.dart';
import '../../../approvals/presentation/delete_or_request.dart';

class MachineConfigPage extends StatelessWidget {
  const MachineConfigPage({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider.value(
      value: context.read<ConfigBloc>(),
      child: const _MachineConfigView(),
    );
  }
}

class _MachineConfigView extends StatelessWidget {
  const _MachineConfigView();

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        backgroundColor: AppColors.surface0,
        appBar: AppBar(
          title: const Text('Machine Library'),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: () => Navigator.of(context).pop(),
          ),
          bottom: const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              Tab(text: 'Models'),
              Tab(text: 'Brands'),
              Tab(text: 'Genres'),
              Tab(text: 'Machine Types'),
            ],
          ),
        ),
        body: BlocConsumer<ConfigBloc, ConfigState>(
          listener: (context, state) {
            if (state.error != null) AppFeedback.error(context, state.error!);
            if (state.successMessage != null) {
              AppFeedback.success(context, state.successMessage!);
            }
          },
          builder: (context, state) {
            if (state.isLoading && !state.isLoaded) {
              return const Center(child: CircularProgressIndicator());
            }
            return TabBarView(
              children: [
                _ModelsTab(state: state),
                _ConfigSection(
                  title: 'Brands',
                  configType: 'brand',
                  items: state.ofType('brand'),
                  hint: 'e.g. Mindray',
                  subtitle: (v) => '${state.modelsFor(brand: v).length} models',
                ),
                _ConfigSection(
                  title: 'Genres',
                  configType: 'genre',
                  items: state.ofType('genre'),
                  hint: 'e.g. 500mA X-ray',
                  subtitle: (v) => '${state.modelsFor(genre: v).length} models',
                ),
                _ConfigSection(
                  title: 'Machine Types',
                  configType: 'machine_type',
                  items: state.ofType('machine_type'),
                  hint: 'e.g. CT Scanner',
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

Future<void> _confirmDelete(BuildContext context, MachineConfig item, String group) =>
    deleteOrRequest(
      context,
      target: DeletionTarget.config,
      id: item.id,
      label: '"${item.value}" ($group)',
      consequence: 'Remove "${item.value}" from $group?',
      deleteNow: () async =>
          context.read<ConfigBloc>().add(ConfigOptionDeleted(item.id)),
    );

// ── Models tab ───────────────────────────────────────────────

class _ModelsTab extends StatefulWidget {
  const _ModelsTab({required this.state});
  final ConfigState state;

  @override
  State<_ModelsTab> createState() => _ModelsTabState();
}

class _ModelsTabState extends State<_ModelsTab> {
  String _query = '';
  String? _brand;

  bool _match(MachineConfig m) {
    final q = _query.toLowerCase().replaceAll(' ', '');
    String n(String? s) => (s ?? '').toLowerCase().replaceAll(' ', '');
    return (_brand == null || n(m.brand) == n(_brand)) &&
        (q.isEmpty || n(m.value).contains(q) || n(m.brand).contains(q) || n(m.genre).contains(q));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = widget.state;
    final shown = state.models.where(_match).toList();
    final groups = <String, List<MachineConfig>>{};
    for (final m in shown) {
      (groups[m.brand?.trim().isNotEmpty == true ? m.brand! : 'No brand'] ??= []).add(m);
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.md, AppSpacing.md, 0),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  onChanged: (v) => setState(() => _query = v),
                  decoration: InputDecoration(
                    hintText: 'Search model, brand or genre (e.g. 500mA)',
                    prefixIcon: Icon(Icons.search_rounded, size: 20, color: AppColors.textTertiary),
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              ElevatedButton.icon(
                onPressed: () => showModelSheet(context, brand: _brand),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Model'),
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  shape: const StadiumBorder(),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            children: [
              for (final b in [null, ...state.brands])
                Padding(
                  padding: const EdgeInsets.only(right: AppSpacing.xs),
                  child: ChoiceChip(
                    label: Text(b == null
                        ? 'All · ${state.models.length}'
                        : '$b · ${state.modelsFor(brand: b).length}',),
                    selected: _brand == b,
                    onSelected: (_) {
                      HapticFeedback.selectionClick();
                      setState(() => _brand = b);
                    },
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Expanded(
          child: shown.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.precision_manufacturing_outlined, size: 48, color: AppColors.surface3),
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        state.models.isEmpty ? 'No models in the library yet.' : 'No models match.',
                        style: theme.textTheme.bodyLarge?.copyWith(color: AppColors.textSecondary),
                      ),
                    ],
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.xs, AppSpacing.md, AppSpacing.xxl),
                  children: [
                    for (final e in groups.entries) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(AppSpacing.xxs, AppSpacing.md, 0, AppSpacing.xs),
                        child: Row(
                          children: [
                            Text(
                              e.key.toUpperCase(),
                              style: theme.textTheme.labelSmall?.copyWith(
                                letterSpacing: 1.4,
                                color: AppColors.textTertiary,
                              ),
                            ),
                            const SizedBox(width: AppSpacing.xs),
                            Text('${e.value.length}', style: theme.textTheme.labelSmall),
                            const SizedBox(width: AppSpacing.sm),
                            const Expanded(child: Divider()),
                          ],
                        ),
                      ),
                      Container(
                        clipBehavior: Clip.antiAlias,
                        decoration: BoxDecoration(
                          color: AppColors.surface1,
                          borderRadius: AppRadius.card,
                          border: Border.all(color: AppColors.surface2),
                        ),
                        child: Column(
                          children: [
                            for (final m in e.value)
                              ListTile(
                                dense: true,
                                onTap: () => showModelSheet(context, existing: m),
                                title: Text(
                                  m.value,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                                ),
                                subtitle: (m.genre ?? '').isEmpty
                                    ? null
                                    : Align(
                                        alignment: Alignment.centerLeft,
                                        child: Container(
                                          margin: const EdgeInsets.only(top: 2),
                                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: AppColors.accentSurface,
                                            borderRadius: AppRadius.chip,
                                          ),
                                          child: Text(
                                            m.genre!,
                                            style: theme.textTheme.labelSmall?.copyWith(color: AppColors.accent),
                                          ),
                                        ),
                                      ),
                                trailing: IconButton(
                                  icon: const Icon(Icons.delete_rounded, size: 18),
                                  color: AppColors.textTertiary,
                                  tooltip: 'Delete',
                                  onPressed: () => _confirmDelete(context, m, 'Models'),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      'Tap a model to edit it.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(color: AppColors.textTertiary),
                    ),
                  ],
                ),
        ),
      ],
    );
  }
}

/// Add or edit one library model. New brands / genres typed here are
/// added to their lists too.
Future<void> showModelSheet(BuildContext context, {MachineConfig? existing, String? brand}) {
  final bloc = context.read<ConfigBloc>();
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: AppColors.surface1,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (_) => BlocProvider.value(
      value: bloc,
      child: _ModelSheet(existing: existing, brand: brand),
    ),
  );
}

class _ModelSheet extends StatefulWidget {
  const _ModelSheet({this.existing, this.brand});
  final MachineConfig? existing;
  final String? brand;

  @override
  State<_ModelSheet> createState() => _ModelSheetState();
}

class _ModelSheetState extends State<_ModelSheet> {
  final _formKey = GlobalKey<FormState>();
  late String _brand = widget.existing?.brand ?? widget.brand ?? '';
  late String _genre = widget.existing?.genre ?? '';
  late final _model = TextEditingController(text: widget.existing?.value ?? '');

  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }

  String? _required(String? v) => (v ?? '').trim().isEmpty ? 'Required' : null;

  void _save() {
    if (!_formKey.currentState!.validate()) {
      HapticFeedback.mediumImpact();
      return;
    }
    final cfg = context.read<ConfigBloc>().state;
    final name = _model.text.trim();
    final clash = cfg.modelNamed(name);
    if (clash != null && clash.id != widget.existing?.id) {
      HapticFeedback.mediumImpact();
      AppFeedback.warning(context, '"$name" is already in the library (${clash.brand}).');
      return;
    }
    HapticFeedback.lightImpact();
    final brand = _brand.trim();
    final genre = _genre.trim();
    context.read<ConfigBloc>().add(widget.existing == null
        ? ConfigOptionAdded('model', name, brand: brand, genre: genre)
        : ConfigOptionUpdated(widget.existing!.id, name, brand: brand, genre: genre),);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cfg = context.watch<ConfigBloc>().state;
    Widget label(String t) => Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.xxs, top: AppSpacing.sm),
          child: Text(t, style: theme.textTheme.labelMedium),
        );

    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.md, 0, AppSpacing.md,
        MediaQuery.of(context).viewInsets.bottom + AppSpacing.md,
      ),
      child: SafeArea(
        top: false,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  widget.existing == null ? 'Add model' : 'Edit model',
                  style: theme.textTheme.titleLarge,
                ),
                label('Brand'),
                LibraryField(
                  value: _brand,
                  hint: 'Pick or type a new brand',
                  options: (q) => cfg.brandOptions(q),
                  onChanged: (v) => setState(() => _brand = v),
                  validator: _required,
                ),
                label('Model'),
                TextFormField(
                  controller: _model,
                  decoration: const InputDecoration(hintText: 'e.g. GXR-E40S'),
                  validator: _required,
                ),
                label('Genre / tube current'),
                LibraryField(
                  value: _genre,
                  hint: 'e.g. 500mA X-ray',
                  // Genres only: the model is being defined here.
                  options: (q) => cfg.genreOptions(q).where((o) => !o.isModel).toList(),
                  onChanged: (v) => setState(() => _genre = v),
                  validator: _required,
                ),
                const SizedBox(height: AppSpacing.lg),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(context),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 52),
                          shape: const StadiumBorder(),
                        ),
                        child: const Text('Cancel'),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: ElevatedButton(
                        onPressed: _save,
                        style: ElevatedButton.styleFrom(
                          minimumSize: const Size(0, 52),
                          shape: const StadiumBorder(),
                        ),
                        child: Text(widget.existing == null ? 'Add' : 'Save'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── Plain option lists ───────────────────────────────────────

class _ConfigSection extends StatefulWidget {
  const _ConfigSection({
    required this.title,
    required this.configType,
    required this.items,
    required this.hint,
    this.subtitle,
  });

  final String title;
  final String configType;
  final List<MachineConfig> items;
  final String hint;
  final String Function(String value)? subtitle;

  @override
  State<_ConfigSection> createState() => _ConfigSectionState();
}

class _ConfigSectionState extends State<_ConfigSection> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _add() {
    final value = _ctrl.text.trim();
    if (value.isEmpty) return;
    if (widget.items.any((e) => e.value.toLowerCase() == value.toLowerCase())) {
      AppFeedback.warning(context, '"$value" already exists.');
      return;
    }
    HapticFeedback.lightImpact();
    context.read<ConfigBloc>().add(ConfigOptionAdded(widget.configType, value));
    _ctrl.clear();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _ctrl,
                decoration: InputDecoration(hintText: 'Add — ${widget.hint}'),
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _add(),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            ElevatedButton(
              onPressed: _add,
              style: ElevatedButton.styleFrom(
                minimumSize: const Size(56, 48),
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
              ),
              child: const Icon(Icons.add_rounded, size: 20),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: AppColors.surface1,
            borderRadius: AppRadius.card,
            border: Border.all(color: AppColors.surface2),
          ),
          child: widget.items.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Text('No options yet.', style: theme.textTheme.bodySmall),
                )
              : Column(
                  children: [
                    for (final (i, item) in widget.items.indexed)
                      ColoredBox(
                        color: i.isEven
                            ? AppColors.surface1
                            : AppColors.surface3.withValues(alpha: 0.5),
                        child: ListTile(
                          dense: true,
                          leading: SizedBox(
                            width: 28,
                            child: Center(child: Text('${i + 1}', style: theme.textTheme.labelSmall)),
                          ),
                          title: Text(
                            item.value,
                            style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w500),
                          ),
                          subtitle: widget.subtitle == null ? null : Text(widget.subtitle!(item.value)),
                          trailing: IconButton(
                            icon: const Icon(Icons.delete_rounded, size: 18),
                            color: AppColors.textTertiary,
                            tooltip: 'Delete',
                            onPressed: () => _confirmDelete(context, item, widget.title),
                          ),
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}
