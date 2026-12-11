import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';

/// A read-only serving projection. The recipe/food snapshot remains the sole
/// nutrition source; household mode only applies the person's gram quantity.
class HouseholdNutrition {
  final double? energyKcal;
  final double? carbohydrates;
  final double? fat;
  final double? proteins;
  final double? sugars;
  final double? saturatedFat;
  final double? fiber;
  final double? monounsaturatedFat;
  final double? polyunsaturatedFat;
  final double? transFat;
  final double? cholesterol;
  final double? sodium;
  final double? potassium;
  final double? magnesium;
  final double? calcium;
  final double? iron;
  final double? zinc;
  final double? phosphorus;
  final double? vitaminA;
  final double? vitaminC;
  final double? vitaminD;
  final double? vitaminB6;
  final double? vitaminB12;
  final double? niacin;

  const HouseholdNutrition({
    this.energyKcal,
    this.carbohydrates,
    this.fat,
    this.proteins,
    this.sugars,
    this.saturatedFat,
    this.fiber,
    this.monounsaturatedFat,
    this.polyunsaturatedFat,
    this.transFat,
    this.cholesterol,
    this.sodium,
    this.potassium,
    this.magnesium,
    this.calcium,
    this.iron,
    this.zinc,
    this.phosphorus,
    this.vitaminA,
    this.vitaminC,
    this.vitaminD,
    this.vitaminB6,
    this.vitaminB12,
    this.niacin,
  });

  factory HouseholdNutrition.forGrams(
    MealNutrimentsEntity nutrients,
    double grams,
  ) {
    double? scale(double? per100) =>
        per100 == null ? null : per100 * grams / 100;
    return HouseholdNutrition(
      energyKcal: scale(nutrients.energyKcal100),
      carbohydrates: scale(nutrients.carbohydrates100),
      fat: scale(nutrients.fat100),
      proteins: scale(nutrients.proteins100),
      sugars: scale(nutrients.sugars100),
      saturatedFat: scale(nutrients.saturatedFat100),
      fiber: scale(nutrients.fiber100),
      monounsaturatedFat: scale(nutrients.monounsaturatedFat100),
      polyunsaturatedFat: scale(nutrients.polyunsaturatedFat100),
      transFat: scale(nutrients.transFat100),
      cholesterol: scale(nutrients.cholesterol100),
      sodium: scale(nutrients.sodium100),
      potassium: scale(nutrients.potassium100),
      magnesium: scale(nutrients.magnesium100),
      calcium: scale(nutrients.calcium100),
      iron: scale(nutrients.iron100),
      zinc: scale(nutrients.zinc100),
      phosphorus: scale(nutrients.phosphorus100),
      vitaminA: scale(nutrients.vitaminA100),
      vitaminC: scale(nutrients.vitaminC100),
      vitaminD: scale(nutrients.vitaminD100),
      vitaminB6: scale(nutrients.vitaminB6100),
      vitaminB12: scale(nutrients.vitaminB12100),
      niacin: scale(nutrients.niacin100),
    );
  }

  /// Computes how many grams of [nutrients] are needed to reach [targetKcal].
  static double? gramsForTargetKcal(
    MealNutrimentsEntity nutrients,
    double targetKcal,
  ) {
    final per100 = nutrients.energyKcal100;
    if (per100 == null ||
        !per100.isFinite ||
        per100 <= 0 ||
        !targetKcal.isFinite ||
        targetKcal <= 0) {
      return null;
    }
    return double.parse((targetKcal * 100 / per100).toStringAsFixed(1));
  }

  /// Computes how many grams of [nutrients] are needed to reach [targetProteinG].
  static double? gramsForTargetProtein(
    MealNutrimentsEntity nutrients,
    double targetProteinG,
  ) {
    final per100 = nutrients.proteins100;
    if (per100 == null ||
        !per100.isFinite ||
        per100 <= 0 ||
        !targetProteinG.isFinite ||
        targetProteinG <= 0) {
      return null;
    }
    return double.parse((targetProteinG * 100 / per100).toStringAsFixed(1));
  }
}
