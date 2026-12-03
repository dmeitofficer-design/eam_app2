// lib/features/config/data/models/machine_config.dart

import 'package:equatable/equatable.dart';

class MachineConfig extends Equatable {
  final String id;
  final String configType; // 'genre' | 'brand' | 'machine_type' | 'model'
  final String value;
  final int sortOrder;
  final bool isActive;

  /// Only set on 'model' rows: the brand and genre this model belongs to.
  final String? brand;
  final String? genre;

  /// Model rows: warranty the challan form fills in (set from the portal).
  final int? defaultWarrantyMonths;

  const MachineConfig({
    required this.id,
    required this.configType,
    required this.value,
    required this.sortOrder,
    required this.isActive,
    this.brand,
    this.genre,
    this.defaultWarrantyMonths,
  });

  factory MachineConfig.fromJson(Map<String, dynamic> json) => MachineConfig(
        id: json['id'] as String,
        configType: json['config_type'] as String,
        value: json['value'] as String,
        sortOrder: json['sort_order'] as int? ?? 0,
        isActive: json['is_active'] as bool? ?? true,
        brand: json['brand'] as String?,
        genre: json['genre'] as String?,
        defaultWarrantyMonths: (json['default_warranty_months'] as num?)?.toInt(),
      );

  Map<String, dynamic> toJson() => {
        'config_type': configType,
        'value': value,
        'sort_order': sortOrder,
        'is_active': isActive,
        'brand': brand,
        'genre': genre,
      };

  @override
  List<Object?> get props => [id, configType, value, brand, genre];
}
