import 'package:equatable/equatable.dart';

class ScaleContainerPreset extends Equatable {
  final String id;
  final String name;
  final double weightGrams;

  const ScaleContainerPreset({
    required this.id,
    required this.name,
    required this.weightGrams,
  });

  factory ScaleContainerPreset.fromJson(Map<String, dynamic> json) {
    final weight = (json['weightGrams'] as num).toDouble();
    final name = (json['name'] as String? ?? '').trim();
    final id = (json['id'] as String? ?? '').trim();
    if (id.isEmpty || name.isEmpty || !weight.isFinite || weight <= 0) {
      throw const FormatException('Invalid container preset');
    }
    return ScaleContainerPreset(id: id, name: name, weightGrams: weight);
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'weightGrams': weightGrams,
  };

  @override
  List<Object?> get props => [id, name, weightGrams];
}
