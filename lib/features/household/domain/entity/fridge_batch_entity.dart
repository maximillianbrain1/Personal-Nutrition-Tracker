import 'package:equatable/equatable.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';

class FridgeBatchEntity extends Equatable {
  final String id;
  final String name;
  final MealEntity meal;
  final double initialGrams;
  final double remainingGrams;
  final DateTime savedAt;

  const FridgeBatchEntity({
    required this.id,
    required this.name,
    required this.meal,
    required this.initialGrams,
    required this.remainingGrams,
    required this.savedAt,
  });

  FridgeBatchEntity copyWith({double? remainingGrams}) => FridgeBatchEntity(
    id: id,
    name: name,
    meal: meal,
    initialGrams: initialGrams,
    remainingGrams: remainingGrams ?? this.remainingGrams,
    savedAt: savedAt,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'meal': MealDBO.fromMealEntity(meal).toJson(),
    'initialGrams': initialGrams,
    'remainingGrams': remainingGrams,
    'savedAt': savedAt.toUtc().toIso8601String(),
  };

  factory FridgeBatchEntity.fromJson(Map<String, dynamic> json) {
    final mealMap = Map<String, dynamic>.from(json['meal'] as Map);
    final meal = MealEntity.fromMealDBO(MealDBO.fromJson(mealMap));
    final initial = (json['initialGrams'] as num).toDouble();
    final remaining = (json['remainingGrams'] as num).toDouble();
    if (!initial.isFinite ||
        !remaining.isFinite ||
        initial <= 0 ||
        remaining <= 0) {
      throw const FormatException('Invalid fridge batch weight');
    }
    return FridgeBatchEntity(
      id: json['id'] as String,
      name: (json['name'] as String? ?? meal.name ?? 'Batch').trim(),
      meal: meal,
      initialGrams: initial,
      remainingGrams: remaining,
      savedAt: DateTime.parse(json['savedAt'] as String).toLocal(),
    );
  }

  @override
  List<Object?> get props => [
    id,
    name,
    meal,
    initialGrams,
    remainingGrams,
    savedAt,
  ];
}
