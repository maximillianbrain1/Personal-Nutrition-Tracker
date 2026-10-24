import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:opennutritracker/hive_registrar.g.dart';
import 'package:opennutritracker/core/data/dbo/recipe_dbo.dart';
import 'package:opennutritracker/core/data/dbo/recipe_ingredient_dbo.dart';
import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/core/domain/entity/recipe_ingredient_entity.dart';
import 'package:opennutritracker/core/domain/usecase/compute_recipe_nutrition_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/recipes/domain/entity/shared_recipe_payload.dart';

RecipeIngredientEntity ingredient({bool pending = false}) =>
    RecipeIngredientEntity(
      snapshotMeal: MealEntity(
        code: 'rice',
        name: 'Cooked rice',
        url: null,
        mealQuantity: '100',
        mealUnit: 'g',
        servingQuantity: null,
        servingUnit: null,
        servingSize: null,
        source: MealSourceEntity.custom,
        nutriments: const MealNutrimentsEntity(
          energyKcal100: 100,
          carbohydrates100: 20,
          fat100: 1,
          proteins100: 5,
          sugars100: null,
          saturatedFat100: null,
          fiber100: null,
        ),
      ),
      amount: pending ? 1 : 100,
      unit: pending ? 'cup' : 'g',
      convertedAmountG: pending ? 0 : 100,
      pendingImportLine: pending ? '1 cup cooked rice' : null,
    );
RecipeEntity recipe(List<RecipeIngredientEntity> ingredients) {
  final computed = ComputeRecipeNutritionUseCase().compute(ingredients);
  return RecipeEntity(
    id: 'draft',
    name: 'Rice bowl',
    description: 'Cook and serve.',
    ingredients: ingredients,
    totalWeightG: computed.totalWeightG,
    aggregatedNutrimentsPer100: computed.perHundredG,
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
    servingsCount: 2,
  );
}

void main() {
  test(
    'partial nutrition stays unknown until unfinished ingredients are resolved',
    () {
      final draft = recipe([ingredient(), ingredient(pending: true)]);
      expect(draft.totalWeightG, 100);
      expect(draft.aggregatedNutrimentsPer100.energyKcal100, isNull);
      expect(draft.aggregatedNutrimentsPer100.proteins100, isNull);
      expect(() => draft.toMealEntity(), throwsStateError);
      expect(() => SharedRecipePayload.fromRecipe(draft), throwsStateError);
    },
  );
  test(
    'JSON preserves original quantities and accepts older completed ingredients',
    () {
      final pending = ingredient(pending: true);
      final roundTrip = RecipeIngredientEntity.fromDBO(
        RecipeIngredientDBO.fromJson(
          jsonDecode(jsonEncode(pending.toDBO().toJson())),
        ),
      );
      expect(roundTrip, pending);
      final oldJson =
          jsonDecode(jsonEncode(ingredient().toDBO().toJson()))
              as Map<String, dynamic>;
      oldJson.remove('pendingImportLine');
      expect(
        RecipeIngredientEntity.fromDBO(
          RecipeIngredientDBO.fromJson(oldJson),
        ).isPending,
        isFalse,
      );
    },
  );
  test('completing the last ingredient restores nutrition and logging', () {
    final resolved = ingredient(pending: true).copyWith(
      amount: 180,
      unit: 'g',
      convertedAmountG: 180,
      clearPendingImport: true,
    );
    final completed = recipe([ingredient(), resolved]);
    expect(completed.hasPendingIngredients, isFalse);
    expect(completed.totalWeightG, 280);
    expect(completed.toMealEntity().nutriments.energyKcal100, 100);
  });
  test('draft survives closing and reopening the actual Hive box', () async {
    final directory = await Directory.systemTemp.createTemp('recipe-drafts-');
    Hive.init(directory.path);
    Hive.registerAdapters();
    try {
      var box = await Hive.openBox<RecipeDBO>('recipes');
      await box.put(
        'draft',
        recipe([ingredient(), ingredient(pending: true)]).toDBO(),
      );
      await box.close();
      box = await Hive.openBox<RecipeDBO>('recipes');
      final reopened = RecipeEntity.fromDBO(box.get('draft')!);
      expect(reopened.hasPendingIngredients, isTrue);
      expect(reopened.ingredients.last.pendingImportLine, '1 cup cooked rice');
      expect(reopened.ingredients.last.amount, 1);
      expect(reopened.ingredients.last.unit, 'cup');
      expect(reopened.aggregatedNutrimentsPer100.energyKcal100, isNull);
    } finally {
      await Hive.close();
      await directory.delete(recursive: true);
    }
  });
}
