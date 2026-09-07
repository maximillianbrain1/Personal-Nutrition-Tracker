import 'package:equatable/equatable.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';

enum HouseholdServingSessionStatus { draft, ready, committed }

enum HouseholdQuantitySource { manual, scale }

class HouseholdServing {
  final ProfileEntity profile;
  final double grams;
  final HouseholdQuantitySource source;

  const HouseholdServing({
    required this.profile,
    required this.grams,
    required this.source,
  });
}

/// In-memory kitchen workflow. Nothing is persisted until the explicit
/// household log action, so weighing one person cannot create a half-finished
/// diary operation.
class HouseholdServingSession extends Equatable {
  final String id;
  final MealEntity meal;
  final IntakeTypeEntity mealType;
  final DateTime dateTime;
  final double? batchWeightGrams;
  final List<HouseholdServing> servings;
  final HouseholdServingSessionStatus status;

  const HouseholdServingSession({
    required this.id,
    required this.meal,
    required this.mealType,
    required this.dateTime,
    required this.servings,
    this.batchWeightGrams,
    this.status = HouseholdServingSessionStatus.draft,
  });

  double get totalPortionedGrams =>
      servings.fold(0, (sum, serving) => sum + serving.grams);

  double? get remainingGrams =>
      batchWeightGrams == null ? null : batchWeightGrams! - totalPortionedGrams;

  HouseholdServingSession copyWith({
    List<HouseholdServing>? servings,
    HouseholdServingSessionStatus? status,
  }) => HouseholdServingSession(
    id: id,
    meal: meal,
    mealType: mealType,
    dateTime: dateTime,
    batchWeightGrams: batchWeightGrams,
    servings: servings ?? this.servings,
    status: status ?? this.status,
  );

  @override
  List<Object?> get props => [
    id,
    meal,
    mealType,
    dateTime,
    batchWeightGrams,
    servings,
    status,
  ];
}
