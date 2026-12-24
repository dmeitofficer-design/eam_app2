// lib/features/clients/presentation/screens/machine_config_page.dart
//
// Machine library editor: brand → model → genre, plus the plain option
// lists (brands, genres, machine types) the forms pick from.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/design_type.dart';
import '../../../../core/utils/feedback.dart';
import '../../../config/data/models/machine_config.dart';
import '../../../config/presentation/bloc/config_bloc.dart';
import '../../../config/presentation/widgets/library_field.dart';
import '../../../approvals/data/repositories/approvals_repository.dart';
import '../../../approvals/presentation/delete_or_request.dart';
import '../../../../shared/widgets/design_kit.dart';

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

/// The app theme with the type and blue of the newer screens.
ThemeData _libraryTheme(BuildContext context) {
  final theme = Theme.of(context);
  return theme.copyWith(
    textTheme: theme.textTheme.copyWith(
      bodyLarge: designFieldText,
      bodyMedium: DesignType.elms(15, DesignInk.primary, FontWeight.w400),
    ),
    inputDecorationTheme: theme.inputDecorationTheme.copyWith(
      hintStyle: DesignType.elms(15, DesignInk.subtitle, FontWeight.w400),
      focusedBorder: OutlineInputBorder(
        borderRadius: AppRadius.inputField,
        borderSide: BorderSide(color: DesignLook.link, width: 1.5),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: DesignLook.pill(DesignLook.action, height: 48),
    ),
  );
}

/// Keeps a line readable on desktop: a name and its delete button stay close.
class _Capped extends StatelessWidget {
  const _Capped({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Center(
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 880), child: child),
      );
}

class _MachineConfigView extends StatelessWidget {
  const _MachineConfigView();

  static String _count(int n) => n == 1 ? '1 model' : '$n models';

  @override
  Widget build(BuildContext context) => Theme(data: _libraryTheme(context), child: _page());

  Widget _page() {
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        backgroundColor: AppColors.surface0,
        appBar: AppBar(
          backgroundColor: AppColors.surface0,
          automaticallyImplyLeading: false,
          titleSpacing: 0,
          title: _Capped(
            child: Row(
              children: [
                const SizedBox(width: 4),
                Builder(
                  builder: (context) => IconButton(
                    tooltip: 'Back',
                    icon: const Icon(Icons.arrow_back_rounded),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(child: Text('Machine Library', style: DesignType.oddlini(20, DesignInk.primary))),
              ],
            ),
          ),
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(48),
            child: _Capped(
              child: TabBar(
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                labelPadding: const EdgeInsets.symmetric(horizontal: 16),
                labelColor: DesignLook.link,
                unselectedLabelColor: DesignInk.subtitle,
                indicatorColor: DesignLook.link,
                dividerColor: DesignLook.hairline,
                labelStyle: DesignType.elms(15, DesignLook.link, FontWeight.w600),
                unselectedLabelStyle: DesignType.elms(15, DesignInk.subtitle, FontWeight.w400),
                tabs: const [
                  Tab(text: 'Models'),
                  Tab(text: 'Brands'),
                  Tab(text: 'Genres'),
                  Tab(text: 'Machine Types'),
                ],
              ),
            ),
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
            return _Capped(
              child: TabBarView(
                children: [
                  _ModelsTab(state: state),
                  _ConfigSection(
                    title: 'Brands',
                    configType: 'brand',
                    items: state.ofType('brand'),
                    hint: 'New brand, e.g. Mindray',
                    detail: (v) => _count(state.modelsFor(brand: v).length),
                  ),
                  _ConfigSection(
                    title: 'Genres',
                    configType: 'genre',
                    items: state.ofType('genre'),
                    hint: 'New genre, e.g. 500mA X-ray',
                    detail: (v) => _count(state.modelsFor(genre: v).length),
                  ),
                  _ConfigSection(
                    title: 'Machine Types',
                    configType: 'machine_type',
                    items: state.ofType('machine_type'),
                    hint: 'New type, e.g. CT Scanner',
                  ),
                ],
              ),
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

/// One line of the library, read like a rating plate: the name, then its
/// rating (or model count) in a column that lines up on every row.
class _LibraryRow extends StatelessWidget {
  const _LibraryRow({required this.name, this.detail, this.onTap, required this.onDelete});
  final String name;
  final String? detail;
  final VoidCallback? onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.only(left: 16, right: 4),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(
              children: [
                Expanded(
                  flex: 5,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(name, style: DesignType.elms(15, DesignInk.primary, FontWeight.w500)),
                  ),
                ),
                if (detail != null) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 4,
                    child: Text(
                      detail!,
                      style: DesignType.elms(14, DesignInk.subtitle, FontWeight.w400)
                          .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                    ),
                  ),
                ],
                IconButton(
                  icon: const Icon(Icons.delete_outlined, size: 20),
                  color: DesignInk.subtitle,
                  tooltip: 'Delete $name',
                  onPressed: onDelete,
                ),
              ],
            ),
          ),
        ),
      );
}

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
                    hintText: 'Search models',
                    prefixIcon: Icon(Icons.search_rounded, size: 20, color: DesignInk.subtitle),
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              ElevatedButton.icon(
                onPressed: () => showModelSheet(context, brand: _brand),
                icon: const Icon(Icons.add_rounded, size: 20),
                label: const Text('Add'),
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
                    showCheckmark: false,
                    backgroundColor: DesignLook.fill,
                    selectedColor: AppColors.accentSurface,
                    side: BorderSide(color: _brand == b ? DesignLook.link : DesignLook.hairline),
                    labelStyle: DesignType.elms(14, DesignInk.primary, _brand == b ? FontWeight.w500 : FontWeight.w400),
                    label: Text.rich(
                      TextSpan(
                        text: '${b ?? 'All'}  ',
                        children: [
                          TextSpan(
                            text: '${b == null ? state.models.length : state.modelsFor(brand: b).length}',
                            style: TextStyle(color: DesignInk.subtitle),
                          ),
                        ],
                      ),
                    ),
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
                  child: Text(
                    state.models.isEmpty ? 'No models in the library yet' : 'No models match',
                    style: DesignType.elms(15, DesignInk.subtitle, FontWeight.w400),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(AppSpacing.md, 0, AppSpacing.md, AppSpacing.xxl),
                  children: [
                    for (final e in groups.entries) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                        child: Text.rich(
                          TextSpan(
                            text: '${e.key}  ',
                            style: DesignType.elms(15, DesignInk.primary, FontWeight.w600),
                            children: [
                              TextSpan(
                                text: '${e.value.length}',
                                style: DesignType.elms(13, DesignInk.subtitle, FontWeight.w400),
                              ),
                            ],
                          ),
                        ),
                      ),
                      DesignRowCard(
                        children: [
                          for (final m in e.value)
                            _LibraryRow(
                              name: m.value,
                              detail: m.genre ?? '',
                              onTap: () => showModelSheet(context, existing: m),
                              onDelete: () => _confirmDelete(context, m, 'Models'),
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      'Tap a model to edit it',
                      textAlign: TextAlign.center,
                      style: DesignType.elms(13, DesignInk.subtitle, FontWeight.w400),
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
    backgroundColor: DesignLook.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (context) => Theme(
      data: _libraryTheme(context),
      child: BlocProvider.value(
        value: bloc,
        child: _ModelSheet(existing: existing, brand: brand),
      ),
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
    final cfg = context.watch<ConfigBloc>().state;
    Widget label(String t) => Padding(
          padding: const EdgeInsets.only(bottom: 8, top: 16),
          child: Text(t, style: DesignType.elms(13, DesignInk.subtitle, FontWeight.w500)),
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
                  style: DesignType.oddlini(20, DesignInk.primary),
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
                      child: DesignOutlineButton(
                        label: 'Cancel',
                        height: 48,
                        onPressed: () => Navigator.pop(context),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: ElevatedButton(
                        onPressed: _save,
                        child: Text(widget.existing == null ? 'Add' : 'Update'),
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
    this.detail,
  });

  final String title;
  final String configType;
  final List<MachineConfig> items;
  final String hint;
  final String Function(String value)? detail;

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
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _ctrl,
                decoration: InputDecoration(hintText: widget.hint),
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _add(),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            ElevatedButton.icon(
              onPressed: _add,
              icon: const Icon(Icons.add_rounded, size: 20),
              label: const Text('Add'),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        if (widget.items.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
            child: Text(
              'Nothing here yet',
              textAlign: TextAlign.center,
              style: DesignType.elms(15, DesignInk.subtitle, FontWeight.w400),
            ),
          )
        else
          DesignRowCard(
            children: [
              for (final item in widget.items)
                _LibraryRow(
                  name: item.value,
                  detail: widget.detail?.call(item.value),
                  onDelete: () => _confirmDelete(context, item, widget.title),
                ),
            ],
          ),
      ],
    );
  }
}
