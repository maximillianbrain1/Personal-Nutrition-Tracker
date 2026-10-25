import 'package:opennutritracker/features/household_sharing/domain/household_template.dart';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/dbo/recipe_ingredient_dbo.dart';
import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/core/domain/entity/recipe_ingredient_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_portion_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/resolve_parsed_meals_usecase.dart';
import 'package:opennutritracker/features/add_meal/util/meal_text_parser.dart';
import 'package:opennutritracker/features/recipes/domain/estimated_recipe_portion.dart';
import 'package:opennutritracker/features/recipes/domain/recipe_assisted_match.dart';
import 'package:opennutritracker/features/recipes/domain/recipe_import_draft.dart';
import 'package:opennutritracker/features/recipes/domain/entity/shared_recipe_payload.dart';

MealEntity food(
  String name, {
  String unit = 'g',
  List<MealPortionEntity> portions = const [],
}) => MealEntity(
  code: name,
  name: name,
  url: null,
  mealQuantity: '100',
  mealUnit: unit,
  servingQuantity: null,
  servingUnit: null,
  servingSize: null,
  source: MealSourceEntity.fdc,
  portions: portions,
  nutriments: const MealNutrimentsEntity(
    energyKcal100: 200,
    carbohydrates100: 10,
    fat100: 20,
    proteins100: 5,
    sugars100: null,
    saturatedFat100: null,
    fiber100: null,
    sodium100: 2,
    vitaminD100: 1,
  ),
);
RecipeAssistedMatch match(MealEntity meal) => RecipeAssistedMatch(
  ResolvedMealItem(
    parsed: ParsedMealItem(query: meal.name!),
    candidates: [meal],
    selectedIndex: 0,
    confidence: .2,
  ),
  selectedByModel: true,
);
void main() {
  test('handfuls, hand full, loose singular and fractional cups parse', () {
    for (final text in [
      'a handful of parsley',
      'hand full of parsley',
      '1 handful parsley',
    ]) {
      final line = ImportedIngredientLine.parse(text);
      expect(line.unit, 'handful');
      expect(line.amount, 1);
      expect(match(food('parsley')).suggestion(text)!.convertedAmountG, 10);
    }
    expect(
      match(food('parsley')).suggestion('2 handfuls parsley')!.convertedAmountG,
      20,
    );
    expect(
      match(
        food('parsley'),
      ).suggestion('¼ cup minced fresh parsley')!.convertedAmountG,
      15,
    );
  });
  test('wine and oil household measures fill automatically and are marked', () {
    final wine = match(food('dry white wine')).suggestion('1 cup of wine')!;
    final oil = match(
      food('olive oil'),
    ).suggestion('4 tablespoons of olive oil')!;
    expect(wine.convertedAmountG, 240);
    expect(oil.convertedAmountG, 54);
    expect(wine.isEstimated, isTrue);
    expect(oil.estimatedWeightBasis, contains('13.5 g/tbsp'));
    expect(oil.sourceQuantityLine, '4 tablespoons of olive oil');
  });
  test('documented portions take precedence over defaults', () {
    final meal = food(
      'olive oil',
      portions: const [
        MealPortionEntity(label: '1 tbsp', gramWeight: 14, localized: false),
      ],
    );
    final ingredient = match(meal).suggestion('4 tablespoons olive oil')!;
    expect(ingredient.convertedAmountG, 56);
    expect(ingredient.isEstimated, isFalse);
  });
  test('per-100-ml records normalize all nutrients before using grams', () {
    final ingredient = match(
      food('olive oil', unit: 'ml'),
    ).suggestion('4 tablespoons olive oil')!;
    expect(ingredient.convertedAmountG, 54);
    expect(ingredient.snapshotMeal.mealUnit, 'g');
    final n = ingredient.snapshotMeal.nutriments;
    expect(n.energyKcal100! * 54 / 100, closeTo(120, .001));
    expect(n.fat100! * 54 / 100, closeTo(12, .001));
    expect(n.sodium100! * 54 / 100, closeTo(1.2, .001));
    expect(n.vitaminD100! * 54 / 100, closeTo(.6, .001));
    expect(n.sugars100, isNull);
    expect(ingredient.isEstimated, isTrue);
  });
  test(
    'unknown liquids, vague amounts, dried herbs and substitutions stay unresolved',
    () {
      expect(
        match(
          food('unknown liquid', unit: 'ml'),
        ).suggestion('1 cup unknown liquid'),
        isNull,
      );
      expect(match(food('parsley')).suggestion('some parsley'), isNull);
      expect(
        EstimatedRecipePortion.estimate(
          '1 handful dried parsley',
          'dried parsley',
          categoryHint: 'freshHerbs',
        ),
        isNull,
      );
      final choice = RecipeAssistedMatch(
        match(food('olive oil')).item,
        selectedByModel: true,
        requiresChoice: true,
      );
      expect(choice.suggestion('4 tbsp olive oil or butter'), isNull);
    },
  );
  test(
    'saved manual corrections are remembered for the same food and measure',
    () {
      final original = match(food('parsley')).suggestion('1 handful parsley')!;
      final corrected = original.copyWith(
        amount: 18,
        convertedAmountG: 18,
        clearWeightEstimate: true,
      );
      final now = DateTime.now();
      final recipe = RecipeEntity(
        id: 'r',
        name: 'Herbs',
        servingsCount: null,
        description: '',
        ingredients: [corrected],
        totalWeightG: 18,
        aggregatedNutrimentsPer100: food('parsley').nutriments,
        createdAt: now,
        updatedAt: now,
      );
      final next = match(food('parsley'))
          .remembering('2 handfuls parsley', [recipe])
          .suggestion('2 handfuls parsley')!;
      expect(next.convertedAmountG, 36);
      expect(next.isEstimated, isTrue);
      expect(
        match(food('parsley'))
            .remembering('1 cup parsley', [recipe])
            .suggestion('1 cup parsley')!
            .convertedAmountG,
        60,
      );
    },
  );
  test(
    'estimate provenance survives JSON backups, DBOs and QR ingredient payloads',
    () {
      final original = match(food('olive oil')).suggestion('4 tbsp olive oil')!;
      final json =
          jsonDecode(jsonEncode(original.toDBO().toJson()))
              as Map<String, dynamic>;
      final restored = RecipeIngredientEntity.fromDBO(
        RecipeIngredientDBO.fromJson(json),
      );
      expect(restored.isEstimated, isTrue);
      expect(restored.estimatedWeightBasis, original.estimatedWeightBasis);
      expect(restored.sourceQuantityLine, original.sourceQuantityLine);
      final shared = SharedRecipeIngredient.fromArray(
        SharedRecipeIngredient.fromIngredient(original).toArray(),
      ).toIngredient();
      expect(shared.isEstimated, isTrue);
      expect(shared.sourceQuantityLine, original.sourceQuantityLine);
      final now = DateTime.now();
      final recipe = RecipeEntity(
        id: 'r',
        name: 'Oil',
        description: '',
        servingsCount: 1,
        ingredients: [original],
        totalWeightG: original.convertedAmountG,
        aggregatedNutrimentsPer100: original.snapshotMeal.nutriments,
        createdAt: now,
        updatedAt: now,
      );
      final household = HouseholdTemplate.fromRecipe(recipe).toRecipe();
      expect(household.ingredients.single.isEstimated, isTrue);
      expect(
        household.ingredients.single.sourceQuantityLine,
        original.sourceQuantityLine,
      );
      json.remove('estimatedWeightBasis');
      json.remove('sourceQuantityLine');
      expect(
        RecipeIngredientEntity.fromDBO(
          RecipeIngredientDBO.fromJson(json),
        ).isEstimated,
        isFalse,
      );
    },
  );
}
