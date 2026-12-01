// lib/features/config/presentation/bloc/config_bloc.dart

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../data/models/machine_config.dart';
import '../../data/repositories/config_repository.dart';

// ── Events ──────────────────────────────────────────────────
abstract class ConfigEvent extends Equatable {
  const ConfigEvent();
  @override List<Object?> get props => [];
}
class ConfigLoadRequested extends ConfigEvent {}
class ConfigOptionAdded extends ConfigEvent {
  final String configType;
  final String value;
  final String? brand;
  final String? genre;
  const ConfigOptionAdded(this.configType, this.value, {this.brand, this.genre});
  @override List<Object?> get props => [configType, value, brand, genre];
}
class ConfigOptionUpdated extends ConfigEvent {
  final String id;
  final String value;
  final String? brand;
  final String? genre;
  const ConfigOptionUpdated(this.id, this.value, {this.brand, this.genre});
  @override List<Object?> get props => [id, value, brand, genre];
}
class ConfigOptionDeleted extends ConfigEvent {
  final String id;
  const ConfigOptionDeleted(this.id);
  @override List<Object?> get props => [id];
}

// ── State ────────────────────────────────────────────────────
class ConfigState extends Equatable {
  /// Every active option row; the lists below are views of it.
  final List<MachineConfig> items;
  final bool isLoading;
  final String? error;
  final String? successMessage;

  const ConfigState({
    this.items = const [],
    this.isLoading = false,
    this.error,
    this.successMessage,
  });

  ConfigState copyWith({
    List<MachineConfig>? items,
    bool? isLoading,
    String? error,
    String? successMessage,
  }) =>
      ConfigState(
        items: items ?? this.items,
        isLoading: isLoading ?? this.isLoading,
        error: error,
        successMessage: successMessage,
      );

  List<MachineConfig> ofType(String type) =>
      items.where((e) => e.configType == type).toList();
  List<String> _values(String type) => [for (final e in ofType(type)) e.value];

  List<String> get genres => _values('genre');
  List<String> get brands => _values('brand');
  List<String> get machineTypes => _values('machine_type');
  List<MachineConfig> get models => ofType('model');

  bool get isLoaded => items.isNotEmpty;

  /// Models narrowed by whichever of [brand] / [genre] is already chosen.
  List<MachineConfig> modelsFor({String brand = '', String genre = ''}) =>
      models
          .where((m) =>
              (brand.isEmpty || _same(m.brand, brand)) &&
              (genre.isEmpty || _same(m.genre, genre)),)
          .toList();

  /// Genres of [brand]'s models; every genre when no brand or no match.
  List<String> genresFor(String brand) {
    final linked = {for (final m in modelsFor(brand: brand)) m.genre ?? ''}
      ..remove('');
    if (brand.isEmpty || linked.isEmpty) return genres;
    return genres.where((g) => linked.any((l) => _same(l, g))).toList();
  }

  /// Brands that make [genre]; every brand when no genre or no match.
  List<String> brandsFor(String genre) {
    final linked = {for (final m in modelsFor(genre: genre)) m.brand ?? ''}
      ..remove('');
    if (genre.isEmpty || linked.isEmpty) return brands;
    return brands.where((b) => linked.any((l) => _same(l, b))).toList();
  }

  MachineConfig? modelNamed(String model) {
    for (final m in models) {
      if (_same(m.value, model)) return m;
    }
    return null;
  }

  /// The machine type a genre implies: "500mA X-ray" → X-ray, "USG" →
  /// Ultrasonogram. Null when nothing in the machine type list fits.
  String? machineTypeForGenre(String? genre) {
    final g = (genre ?? '').toLowerCase().replaceAll(RegExp(r'[\s-]'), '');
    if (g.isEmpty) return null;
    const aliases = {
      'usg': 'ultrasonogram',
      'ultrasound': 'ultrasonogram',
      'dryimager': 'printer',
      'imager': 'printer',
    };
    String n(String s) => s.toLowerCase().replaceAll(RegExp(r'[\s-]'), '');
    for (final t in machineTypes) {
      final type = n(t);
      if (g == type || g.contains(type) || aliases[g] == type) return t;
    }
    return null;
  }

  static bool _same(String? a, String b) =>
      (a ?? '').trim().toLowerCase() == b.trim().toLowerCase();

  @override
  List<Object?> get props => [items, isLoading, error, successMessage];
}

// ── BLoC ─────────────────────────────────────────────────────
class ConfigBloc extends Bloc<ConfigEvent, ConfigState> {
  ConfigBloc({required ConfigRepository repository})
      : _repo = repository,
        super(const ConfigState()) {
    on<ConfigLoadRequested>(_onLoad);
    on<ConfigOptionAdded>(_onAdded);
    on<ConfigOptionUpdated>(_onUpdated);
    on<ConfigOptionDeleted>(_onDeleted);
  }

  final ConfigRepository _repo;

  Future<void> _onLoad(
    ConfigLoadRequested event,
    Emitter<ConfigState> emit,
  ) async {
    emit(state.copyWith(isLoading: true));
    try {
      // Pages that open often share the copy already loaded.
      emit(state.copyWith(items: await _repo.getAll(refresh: false), isLoading: false));
    } catch (e) {
      emit(state.copyWith(isLoading: false, error: e.toString()));
    }
  }

  /// A model's brand / genre join their own lists if they are new, so the
  /// library never points at a brand or genre that can't be picked.
  Future<void> _addMissingParents(String? brand, String? genre) async {
    bool has(List<String> list, String v) =>
        list.any((e) => e.toLowerCase() == v.toLowerCase());
    if (brand != null && brand.isNotEmpty && !has(state.brands, brand)) {
      await _repo.addOption(configType: 'brand', value: brand);
    }
    if (genre != null && genre.isNotEmpty && !has(state.genres, genre)) {
      await _repo.addOption(configType: 'genre', value: genre);
    }
  }

  Future<void> _onAdded(
    ConfigOptionAdded event,
    Emitter<ConfigState> emit,
  ) async {
    try {
      await _addMissingParents(event.brand, event.genre);
      await _repo.addOption(
        configType: event.configType,
        value: event.value,
        brand: event.brand,
        genre: event.genre,
      );
      emit(state.copyWith(
        items: await _repo.getAll(),
        successMessage: '"${event.value}" added.',
      ),);
    } catch (e) {
      emit(state.copyWith(error: e.toString()));
    }
  }

  Future<void> _onUpdated(
    ConfigOptionUpdated event,
    Emitter<ConfigState> emit,
  ) async {
    try {
      await _addMissingParents(event.brand, event.genre);
      await _repo.updateOption(
        event.id,
        value: event.value,
        brand: event.brand,
        genre: event.genre,
      );
      emit(state.copyWith(
        items: await _repo.getAll(),
        successMessage: '"${event.value}" updated.',
      ),);
    } catch (e) {
      emit(state.copyWith(error: e.toString()));
    }
  }

  Future<void> _onDeleted(
    ConfigOptionDeleted event,
    Emitter<ConfigState> emit,
  ) async {
    try {
      await _repo.deleteOption(event.id);
      emit(state.copyWith(
        items: await _repo.getAll(),
        successMessage: 'Option removed.',
      ),);
    } catch (e) {
      emit(state.copyWith(error: e.toString()));
    }
  }
}
