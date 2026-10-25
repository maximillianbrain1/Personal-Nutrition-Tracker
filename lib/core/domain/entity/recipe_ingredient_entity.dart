import 'package:equatable/equatable.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/recipe_ingredient_dbo.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';

class RecipeIngredientEntity extends Equatable {
  final MealEntity snapshotMeal;
  final double amount;
  final String unit;
  final double convertedAmountG;

  /// Original import text, retained until a food and weight are confirmed.
  final String? pendingImportLine;
  final String? estimatedWeightBasis;
  final String? sourceQuantityLine;
  bool get isEstimated => estimatedWeightBasis != null;
  bool get isPending => pendingImportLine != null;

  const RecipeIngredientEntity({
    required this.snapshotMeal,
    required this.amount,
    required this.unit,
    required this.convertedAmountG,
    this.pendingImportLine,
    this.estimatedWeightBasis,
    this.sourceQuantityLine,
  });

  factory RecipeIngredientEntity.fromDBO(RecipeIngredientDBO dbo) {
    return RecipeIngredientEntity(
      snapshotMeal: MealEntity.fromMealDBO(dbo.snapshotMeal),
      amount: dbo.amount,
      unit: dbo.unit,
      convertedAmountG: dbo.convertedAmountG,
      pendingImportLine: dbo.pendingImportLine,
      estimatedWeightBasis: dbo.estimatedWeightBasis,
      sourceQuantityLine: dbo.sourceQuantityLine,
    );
  }

  RecipeIngredientDBO toDBO() {
    return RecipeIngredientDBO(
      snapshotMeal: MealDBO.fromMealEntity(snapshotMeal),
      amount: amount,
      unit: unit,
      convertedAmountG: convertedAmountG,
      pendingImportLine: pendingImportLine,
      estimatedWeightBasis: estimatedWeightBasis,
      sourceQuantityLine: sourceQuantityLine,
    );
  }

  RecipeIngredientEntity copyWith({
    MealEntity? snapshotMeal,
    double? amount,
    String? unit,
    double? convertedAmountG,
    String? pendingImportLine,
    bool clearPendingImport = false,
    bool clearWeightEstimate = false,
    String? estimatedWeightBasis,
    String? sourceQuantityLine,
  }) {
    return RecipeIngredientEntity(
      snapshotMeal: snapshotMeal ?? this.snapshotMeal,
      amount: amount ?? this.amount,
      unit: unit ?? this.unit,
      sourceQuantityLine: sourceQuantityLine ?? this.sourceQuantityLine,
      estimatedWeightBasis: clearWeightEstimate
          ? null
          : estimatedWeightBasis ?? this.estimatedWeightBasis,
      convertedAmountG: convertedAmountG ?? this.convertedAmountG,
      pendingImportLine: clearPendingImport
          ? null
          : pendingImportLine ?? this.pendingImportLine,
    );
  }

  @override
  List<Object?> get props => [
    snapshotMeal,
    amount,
    unit,
    convertedAmountG,
    pendingImportLine,
    estimatedWeightBasis,
    sourceQuantityLine,
  ];
}
