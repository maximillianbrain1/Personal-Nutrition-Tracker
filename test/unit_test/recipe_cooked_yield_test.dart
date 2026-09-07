import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/core/domain/entity/recipe_ingredient_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';

MealEntity _meal() => MealEntity(
  code: 'beef',
  name: 'Beef',
  url: null,
  mealQuantity: '100',
  mealUnit: 'g',
  servingQuantity: null,
  servingUnit: null,
  servingSize: null,
  nutriments: MealNutrimentsEntity.empty(),
  source: MealSourceEntity.custom,
);

void main() {
  final ingredient = RecipeIngredientEntity(
    snapshotMeal: _meal(),
    amount: 500,
    unit: 'g',
    convertedAmountG: 500,
  );

  test('cooked yield metadata round trips through the recipe DBO', () {
    final fingerprint = RecipeEntity.ingredientFingerprint([ingredient]);
    final recipe = RecipeEntity(
      id: 'batch',
      name: 'Batch',
      description: null,
      ingredients: [ingredient],
      totalWeightG: 420.5,
      aggregatedNutrimentsPer100: MealNutrimentsEntity.empty(),
      createdAt: DateTime(2026, 9, 7),
      updatedAt: DateTime(2026, 9, 7),
      servingsCount: null,
      cookedYieldIngredientFingerprint: fingerprint,
      cookedYieldMeasuredAt: DateTime(2026, 9, 7, 12),
      cookedYieldSource: 'manual',
    );

    final restored = RecipeEntity.fromDBO(recipe.toDBO());
    expect(restored.hasValidCookedYield, isTrue);
    expect(restored.totalWeightG, 420.5);
    expect(restored.cookedYieldSource, 'manual');
  });

  test('changing an ingredient makes the old fingerprint invalid', () {
    final fingerprint = RecipeEntity.ingredientFingerprint([ingredient]);
    final changed = ingredient.copyWith(amount: 600, convertedAmountG: 600);
    final recipe = RecipeEntity(
      id: 'batch',
      name: 'Batch',
      description: null,
      ingredients: [changed],
      totalWeightG: 420.5,
      aggregatedNutrimentsPer100: MealNutrimentsEntity.empty(),
      createdAt: DateTime(2026, 9, 7),
      updatedAt: DateTime(2026, 9, 7),
      servingsCount: null,
      cookedYieldIngredientFingerprint: fingerprint,
    );

    expect(recipe.hasValidCookedYield, isFalse);
  });

  test('legacy weight overrides remain usable until the next save', () {
    final recipe = RecipeEntity(
      id: 'legacy-batch',
      name: 'Legacy batch',
      description: null,
      ingredients: [ingredient],
      totalWeightG: 420,
      aggregatedNutrimentsPer100: MealNutrimentsEntity.empty(),
      createdAt: DateTime(2025),
      updatedAt: DateTime(2025),
      servingsCount: null,
    );

    expect(recipe.hasValidCookedYield, isFalse);
    expect(recipe.hasLegacyWeightOverride, isTrue);
    expect(recipe.hasUsableCookedYield, isTrue);
  });
}
