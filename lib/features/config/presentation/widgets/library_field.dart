// lib/features/config/presentation/widgets/library_field.dart
//
// Type-ahead fields backed by the brand → model → genre library. Each field
// narrows its suggestions by what the others already hold, and picking a
// model suggestion fills brand, model and genre together.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/design_type.dart';
import '../../data/models/machine_config.dart';
import '../bloc/config_bloc.dart';

class LibraryOption {
  const LibraryOption({
    required this.fill,
    required this.label,
    this.sub,
    this.brand,
    this.model,
    this.genre,
    this.icon = Icons.label_outline_rounded,
  });

  /// Text this field takes when the option is picked.
  final String fill;
  final String label;
  final String? sub;
  final String? brand;
  final String? model;
  final String? genre;
  final IconData icon;

  bool get isModel => model != null;
}

/// "500 ma" matches "500mA X-ray".
String _norm(String s) => s.toLowerCase().replaceAll(RegExp(r'\s+'), '');
bool _hit(String? text, String q) => q.isEmpty || _norm(text ?? '').contains(q);

LibraryOption _modelOption(MachineConfig m, {required String fill}) => LibraryOption(
      fill: fill,
      label: '${m.brand ?? ''} ${m.value}'.trim(),
      sub: m.genre,
      brand: m.brand,
      model: m.value,
      genre: m.genre,
      icon: Icons.precision_manufacturing_outlined,
    );

extension LibraryOptions on ConfigState {
  List<LibraryOption> brandOptions(String query, {String genre = ''}) {
    final q = _norm(query);
    return [
      for (final b in brandsFor(genre))
        if (_hit(b, q))
          LibraryOption(
            fill: b,
            label: b,
            sub: '${modelsFor(brand: b).length} models',
            brand: b,
            icon: Icons.business_rounded,
          ),
    ];
  }

  /// Genres first, then (once typing) the models whose genre / name match,
  /// e.g. "500mA" → DRGEM GXR-E40S.
  List<LibraryOption> genreOptions(String query, {String brand = ''}) {
    final q = _norm(query);
    return [
      for (final g in genresFor(brand))
        if (_hit(g, q))
          LibraryOption(fill: g, label: g, genre: g, icon: Icons.category_outlined),
      if (q.isNotEmpty)
        for (final m in modelsFor(brand: brand))
          if (_hit(m.genre, q) || _hit(m.value, q))
            _modelOption(m, fill: m.genre ?? ''),
    ];
  }

  List<LibraryOption> modelOptions(String query,
      {String brand = '', String genre = '',}) {
    final q = _norm(query);
    return [
      for (final m in modelsFor(brand: brand, genre: genre))
        if (_hit(m.value, q) || _hit(m.brand, q) || _hit(m.genre, q))
          _modelOption(m, fill: m.value),
    ];
  }
}

class LibraryField extends StatefulWidget {
  const LibraryField({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
    this.onPicked,
    this.label,
    this.hint,
    this.validator,
    this.prefixIcon,
  });

  final String value;
  final List<LibraryOption> Function(String query) options;

  /// Every edit, typed or picked.
  final ValueChanged<String> onChanged;

  /// A suggestion was picked (after [onChanged]).
  final ValueChanged<LibraryOption>? onPicked;
  final String? label;
  final String? hint;
  final FormFieldValidator<String>? validator;
  final IconData? prefixIcon;

  @override
  State<LibraryField> createState() => _LibraryFieldState();
}

class _LibraryFieldState extends State<LibraryField> {
  late final _ctrl = TextEditingController(text: widget.value);
  final _focus = FocusNode();

  @override
  void didUpdateWidget(LibraryField old) {
    super.didUpdateWidget(old);
    // Another field's pick filled this one.
    if (widget.value != _ctrl.text) _ctrl.text = widget.value;
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, box) => RawAutocomplete<LibraryOption>(
        textEditingController: _ctrl,
        focusNode: _focus,
        displayStringForOption: (o) => o.fill,
        optionsBuilder: (v) => widget.options(v.text).take(40),
        onSelected: (o) {
          HapticFeedback.selectionClick();
          widget.onChanged(o.fill);
          widget.onPicked?.call(o);
        },
        fieldViewBuilder: (context, ctrl, focus, _) => TextFormField(
          controller: ctrl,
          focusNode: focus,
          onChanged: widget.onChanged,
          validator: widget.validator,
          decoration: InputDecoration(
            labelText: widget.label,
            hintText: widget.hint,
            prefixIcon: widget.prefixIcon == null
                ? null
                : Icon(widget.prefixIcon, size: 18, color: AppColors.textTertiary),
            suffixIcon: ValueListenableBuilder(
              valueListenable: ctrl,
              builder: (_, v, __) => v.text.isEmpty
                  ? Icon(Icons.arrow_drop_down_rounded,
                      size: 24, color: DesignInk.subtitle,)
                  : IconButton(
                      tooltip: 'Clear',
                      icon: const Icon(Icons.close_rounded, size: 18),
                      color: DesignInk.subtitle,
                      onPressed: () {
                        ctrl.clear();
                        widget.onChanged('');
                      },
                    ),
            ),
          ),
        ),
        optionsViewBuilder: (context, onSelected, options) => Align(
          alignment: Alignment.topLeft,
          child: Material(
            elevation: 4,
            borderRadius: AppRadius.card,
            color: AppColors.surface2,
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: 280, maxWidth: box.maxWidth),
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
                shrinkWrap: true,
                children: [
                  for (final o in options)
                    ListTile(
                      dense: true,
                      leading: Icon(o.icon,
                          size: 18,
                          color: o.isModel ? AppColors.accent : AppColors.textTertiary,),
                      title: Text(
                        o.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: o.sub == null
                          ? null
                          : Text(o.sub!, maxLines: 1, overflow: TextOverflow.ellipsis),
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
}
