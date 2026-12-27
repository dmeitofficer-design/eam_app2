// lib/features/clients/presentation/screens/add_client_page.dart

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/design_type.dart';
import '../../../../core/utils/feedback.dart';
import '../../../config/data/repositories/config_repository.dart';
import '../../../config/presentation/bloc/config_bloc.dart';
import '../../../config/presentation/widgets/library_field.dart';
import '../../../machines/data/repositories/machines_repository.dart';
import '../../../machines/presentation/widgets/machine_form.dart';
import '../../../../shared/widgets/client_tag.dart';
import '../../../../shared/widgets/design_kit.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../../data/bd_districts.dart';
import '../../data/models/hospital_client.dart';
import '../../data/places_search.dart';
import '../../data/repositories/clients_repository.dart';
import '../bloc/clients_bloc.dart';
import '../../../engineers/presentation/bloc/engineers_bloc.dart';
import '../../../engineers/data/repositories/engineers_repository.dart';
import 'machine_config_page.dart';

// ─────────────────────────────────────────────────────────────
// Page entry point
// ─────────────────────────────────────────────────────────────

class AddClientPage extends StatelessWidget {
  const AddClientPage({super.key, this.existingClient});

  /// Pass existing client to enter edit mode
  final HospitalClient? existingClient;

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider(
          create: (context) => ConfigBloc(
            repository: context.read<ConfigRepository>(),
          )..add(ConfigLoadRequested()),
        ),
        BlocProvider(
          create: (context) => EngineersBloc(
            repository: context.read<EngineersRepository>(),
          )..add(const EngineersFetchAll()),
        ),
      ],
      child: _AddClientView(existingClient: existingClient),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// Main form view
// ─────────────────────────────────────────────────────────────

class _AddClientView extends StatefulWidget { 
  const _AddClientView({this.existingClient});
  final HospitalClient? existingClient;

  @override
  State<_AddClientView> createState() => _AddClientViewState();
}

class _AddClientViewState extends State<_AddClientView> {
  final _formKey = GlobalKey<FormState>();
  bool _saving = false;
  bool get _isEdit => widget.existingClient != null;

  // ── Hospital fields ──────────────────────────────────────
  late final _nameCtrl =
      TextEditingController(text: widget.existingClient?.name ?? '');
  late final _addressCtrl =
      TextEditingController(text: widget.existingClient?.address ?? '');
  late final _districtCtrl =
      TextEditingController(text: widget.existingClient?.district ?? '');
  bool _searching = false;
  late String _genre = widget.existingClient?.genre ?? '';
  late DivisionType _division =
      widget.existingClient?.division ?? DivisionType.dhaka;
  late FacilityType _facilityType =
      widget.existingClient?.facilityType ?? FacilityType.hospital;

  // ── Contact fields ───────────────────────────────────────
  late final _contactNameCtrl = TextEditingController(
      text: widget.existingClient?.contactPersonName ?? '',);
  late final _contactDesigCtrl = TextEditingController(
      text: widget.existingClient?.contactPersonDesignation ?? '',);
  late final _contactPhoneCtrl = TextEditingController(
      text: widget.existingClient?.contactPersonPhone ?? '',);
  static const _designationOptions = [
    'Director, Medical',
    'Managing Director',
    'Consultant Radiologist',
    'Head of Radiology',
    'Biomedical Engineer',
    'Chief Medical Officer',
    'Manager, Purchase',
    'Senior Executive, Procurement',
  ];

  // ── First machine (only for a new client) ────────────────
  bool _addMachine = false;
  final _machine = MachineFormData();

  /// Looks up the typed facility name online and fills name/address/district.
  Future<void> _searchOnline() async {
    final q = _nameCtrl.text.trim();
    if (q.isEmpty) {
      AppFeedback.info(context, 'Type a facility name first');
      return;
    }
    setState(() => _searching = true);
    final List<PlaceResult> results;
    try {
      results = await searchPlaces(q);
    } catch (e) {
      if (mounted) AppFeedback.error(context, e.toString());
      return;
    } finally {
      if (mounted) setState(() => _searching = false);
    }
    if (!mounted) return;
    if (results.isEmpty) {
      AppFeedback.info(context, 'No matches found online');
      return;
    }
    final pick = await showModalBottomSheet<PlaceResult>(
      context: context,
      backgroundColor: DesignLook.surface,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final p in results)
              ListTile(
                leading: const Icon(Icons.place_outlined),
                title: Text(p.name),
                subtitle: Text(p.address),
                onTap: () => Navigator.pop(ctx, p),
              ),
          ],
        ),
      ),
    );
    if (pick == null || !mounted) return;
    final district = pick.components
        .map(matchDistrict)
        .firstWhere((d) => d != null, orElse: () => null);
    setState(() {
      _nameCtrl.text = pick.name;
      _addressCtrl.text = pick.address;
      if (district != null) {
        _districtCtrl.text = district;
        _division = bdDistricts[district]!;
      }
    });
  }

  bool get _isAdmin {
    final auth = context.read<AuthBloc>().state;
    return auth is AuthAuthenticated && auth.profile.isAdmin;
  }

  /// Managers add clients only; the database refuses their machines.
  bool get _canAddMachine {
    final auth = context.read<AuthBloc>().state;
    return !_isEdit && auth is AuthAuthenticated && auth.profile.canSubmit;
  }

  void _openModelEditor() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => BlocProvider.value(
          value: context.read<ConfigBloc>(),
          child: const MachineConfigPage(),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _addressCtrl.dispose();
    _districtCtrl.dispose();
    _contactNameCtrl.dispose();
    _contactDesigCtrl.dispose();
    _contactPhoneCtrl.dispose();
    _machine.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!FormPage.check(_formKey)) return;
    setState(() => _saving = true);

    try {
      final clientsRepo = context.read<ClientsRepository>();
      final machinesRepo = context.read<MachinesRepository>();

      final draft = HospitalClient(
        id: widget.existingClient?.id ?? '',
        name: _nameCtrl.text.trim(),
        address: _addressCtrl.text.trim(),
        district: matchDistrict(_districtCtrl.text) ?? _districtCtrl.text.trim(),
        genre: _genre.trim(),
        division: _division,
        facilityType: _facilityType,
        contactPersonName: _contactNameCtrl.text.trim(),
        contactPersonDesignation: _contactDesigCtrl.text.trim(),
        contactPersonPhone: _contactPhoneCtrl.text.trim(),
        createdAt: widget.existingClient?.createdAt ?? DateTime.now(),
      );

      final HospitalClient saved;
      if (_isEdit) {
        saved = await clientsRepo.updateClient(draft);
      } else {
        saved = await clientsRepo.createClient(draft);
      }

      if (_addMachine && !_isEdit) {
        await _machine.save(machinesRepo, saved.id);
      }

      if (mounted) {
        context.read<ClientsBloc>().add(const ClientsFetchRequested(forceRefresh: true));
        final auth = context.read<AuthBloc>().state;
        final needsApproval = auth is AuthAuthenticated && auth.profile.needsApproval;
        AppFeedback.success(
          context,
          _isEdit
              ? 'Client updated.'
              : needsApproval
                  ? 'Submitted for admin approval.'
                  : 'Client created successfully.',
        );
        context.go('/clients/${saved.id}');
      }
    } catch (e) {
      if (mounted) {
        AppFeedback.error(context, e.toString());
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final code = widget.existingClient?.clientCode ?? '';
    return FormPage(
      title: !_isEdit
          ? const Text('Add client')
          : Wrap(
              spacing: AppSpacing.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [const Text('Edit client'), if (code.isNotEmpty) ClientTag(code)],
            ),
      actions: [
        // Config options can only be changed by admins.
        if (!_isEdit && _isAdmin) TextButton(onPressed: _openModelEditor, child: const Text('Model editor')),
      ],
      form: _formKey,
      saveLabel: _isEdit ? 'Save changes' : 'Add client',
      saving: _saving,
      onSave: _submit,
      sections: [
        FormSection(
          'Facility',
          children: [
            TextFormField(
              controller: _nameCtrl,
              decoration: InputDecoration(
                labelText: 'Name',
                hintText: 'e.g. Dhaka Medical College Hospital',
                suffixIcon: _searching
                    ? Padding(
                        padding: const EdgeInsets.all(14),
                        child: SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2, color: DesignLook.link),
                        ),
                      )
                    : IconButton(
                        tooltip: 'Fill in from an online search',
                        icon: const Icon(Icons.travel_explore_rounded, size: 20),
                        color: DesignLook.link,
                        onPressed: _searchOnline,
                      ),
              ),
              validator: _required,
            ),
            TextFormField(
              controller: _addressCtrl,
              minLines: 1,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'Address'),
              validator: _required,
            ),
            FieldPair(
              _SuggestField(
                controller: _districtCtrl,
                label: 'District',
                options: bdDistricts.keys,
                note: (d) => bdDistricts[d]!.label,
                onSelected: (d) => setState(() => _division = bdDistricts[d]!),
                validator: (v) => matchDistrict(v ?? '') == null ? 'Pick a district from the list' : null,
              ),
              _pick('Division', _division, DivisionType.values, (d) => d.label, (v) => _division = v),
            ),
            FieldPair(
              _pick('Facility type', _facilityType, FacilityType.values, (f) => f.title, (v) => _facilityType = v),
              BlocBuilder<ConfigBloc, ConfigState>(
                // Typing "500mA" also offers matching models;
                // picking one fills the machine below.
                builder: (context, cfg) => LibraryField(
                  label: 'Genre',
                  value: _genre,
                  hint: 'e.g. 500mA X-ray',
                  options: (q) => cfg.genreOptions(q, brand: _addMachine ? _machine.brand : ''),
                  onChanged: (v) => setState(() => _genre = v),
                  onPicked: (o) => setState(() {
                    _machine.type = cfg.machineTypeForGenre(o.genre) ?? _machine.type;
                    if (!o.isModel) return;
                    _machine.brand = o.brand ?? _machine.brand;
                    _machine.model.text = o.model!;
                    if (_canAddMachine) _addMachine = true;
                  }),
                  validator: _required,
                ),
              ),
            ),
          ],
        ),
        FormSection(
          'Contact person',
          children: [
            FieldPair(
              TextFormField(
                controller: _contactNameCtrl,
                decoration: const InputDecoration(labelText: 'Name', hintText: 'e.g. Dr. Kamal Hossain'),
                validator: _required,
              ),
              _SuggestField(
                controller: _contactDesigCtrl,
                label: 'Designation',
                options: _designationOptions,
                validator: _required,
              ),
            ),
            TextFormField(
              controller: _contactPhoneCtrl,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'Phone', hintText: 'e.g. 01711-000000'),
              validator: _required,
            ),
          ],
        ),
        if (_canAddMachine)
          MachineFormSections(
            data: _machine,
            onChanged: () => setState(() {}),
            genre: _genre,
            onGenre: (g) => _genre = g,
            on: _addMachine,
            onToggle: (v) => setState(() => _addMachine = v),
            network: false,
          ),
      ],
    );
  }

  Widget _pick<T>(String label, T value, List<T> values, String Function(T) name, ValueChanged<T> onPicked) =>
      Builder(
        builder: (context) => DropdownButtonFormField<T>(
          // Keyed so a district or an online search result updates it.
          key: ValueKey(value),
          initialValue: value,
          isExpanded: true,
          style: Theme.of(context).textTheme.bodyLarge,
          dropdownColor: DesignLook.surface,
          decoration: InputDecoration(labelText: label),
          items: [for (final v in values) DropdownMenuItem(value: v, child: Text(name(v)))],
          onChanged: (v) => setState(() => onPicked(v as T)),
        ),
      );

  String? _required(String? v) => (v == null || v.trim().isEmpty) ? 'Fill this in' : null;
}

/// A text field that offers [options] as you type.
class _SuggestField extends StatefulWidget {
  const _SuggestField({
    required this.controller,
    required this.label,
    required this.options,
    this.note,
    this.onSelected,
    this.validator,
  });
  final TextEditingController controller;
  final String label;
  final Iterable<String> options;

  /// Small text under an option.
  final String Function(String)? note;
  final ValueChanged<String>? onSelected;
  final FormFieldValidator<String>? validator;

  @override
  State<_SuggestField> createState() => _SuggestFieldState();
}

class _SuggestFieldState extends State<_SuggestField> {
  final _focus = FocusNode();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) => RawAutocomplete<String>(
          textEditingController: widget.controller,
          focusNode: _focus,
          optionsBuilder: (v) => widget.options.where((o) => o.toLowerCase().contains(v.text.toLowerCase())),
          onSelected: widget.onSelected,
          fieldViewBuilder: (context, ctrl, focus, _) => TextFormField(
            controller: ctrl,
            focusNode: focus,
            decoration: InputDecoration(
              labelText: widget.label,
              hintText: 'Type or pick',
              suffixIcon: Icon(Icons.arrow_drop_down_rounded, size: 24, color: DesignInk.subtitle),
            ),
            validator: widget.validator,
          ),
          optionsViewBuilder: (context, onSelected, options) => Align(
            alignment: Alignment.topLeft,
            child: Material(
              elevation: 4,
              borderRadius: AppRadius.card,
              color: DesignLook.surface,
              clipBehavior: Clip.antiAlias,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: 240, maxWidth: box.maxWidth),
                child: ListView(
                  padding: EdgeInsets.zero,
                  shrinkWrap: true,
                  children: [
                    for (final o in options)
                      ListTile(
                        dense: true,
                        title: Text(o),
                        subtitle: widget.note == null ? null : Text(widget.note!(o)),
                        onTap: () => onSelected(o),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
}
