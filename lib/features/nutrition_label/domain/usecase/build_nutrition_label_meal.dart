import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/nutrition_label/domain/entity/nutrition_label_candidate.dart';

MealEntity buildNutritionLabelMealSeed(NutritionLabelCandidate candidate) {
  final empty = MealEntity.empty();
  final grams = candidate.servingGrams;
  final servingText = candidate.servingDescription == null
      ? (grams == null ? null : '${_format(grams)} g')
      : grams == null
      ? candidate.servingDescription
      : '${candidate.servingDescription} (${_format(grams)} g)';
  return MealEntity(
    code: empty.code,
    name: null,
    url: null,
    mealQuantity: grams?.toString(),
    mealUnit: 'g',
    servingQuantity: grams,
    servingUnit: 'g',
    servingSize: servingText,
    nutriments: MealNutrimentsEntity.empty(),
    source: MealSourceEntity.custom,
  );
}

String _format(double value) => value == value.roundToDouble()
    ? value.toInt().toString()
    : value.toString();
