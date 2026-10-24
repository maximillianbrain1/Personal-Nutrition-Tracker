import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_portion_entity.dart';
import 'package:opennutritracker/features/recipes/domain/ingredient_portion_conversion.dart';
import 'package:opennutritracker/features/recipes/domain/recipe_import_draft.dart';

MealEntity food({
  List<MealPortionEntity> portions = const [],
  String? serving,
}) => MealEntity(
  code: 'fixture',
  name: 'Fixture food',
  url: null,
  mealQuantity: '100',
  mealUnit: 'g',
  servingQuantity: null,
  servingUnit: null,
  servingSize: serving,
  source: MealSourceEntity.fdc,
  nutriments: MealNutrimentsEntity.empty(),
  portions: portions,
);
MealPortionEntity portion(String label, double grams) =>
    MealPortionEntity(label: label, gramWeight: grams, localized: false);

void main() {
  test('tablespoon variants retain the quantity and clean the food search', () {
    for (final spelling in [
      'tbsp',
      'tablespoons',
      'table spoons',
      'table spoon',
      'Tbsp.',
    ]) {
      final line = ImportedIngredientLine.parse('2 $spelling olive oil');
      expect(line.amount, 2);
      expect(line.unit, 'tbsp');
      expect(line.query, 'olive oil');
      final options = IngredientPortionConversion.forFood(
        food(portions: [portion('1 tbsp', 13.5)]),
      );
      expect(
        IngredientPortionConversion.suggest(line, options)!.gramsPerUnit *
            line.amount!,
        27,
      );
    }
  });
  test(
    'combined peppers and measured adobo sauce become two independent rows',
    () {
      for (final connector in ['plus', 'plu', '+', 'and']) {
        final draft = RecipeImportDraft.fromText(
          'Sauce\nIngredients\n3 chipotle chilis in adobo sauce $connector 1.5 tablespoon adobo sauce\nInstructions\nMix.',
        );
        expect(draft.ingredients, hasLength(2));
        final peppers = ImportedIngredientLine.parse(draft.ingredients.first);
        final sauce = ImportedIngredientLine.parse(draft.ingredients.last);
        expect(peppers.amount, 3);
        expect(peppers.unit, 'piece');
        expect(peppers.query, 'chipotle chilis in adobo sauce');
        expect(sauce.amount, 1.5);
        expect(sauce.unit, 'tbsp');
        expect(sauce.query, 'adobo sauce');
        final pepperOptions = IngredientPortionConversion.forFood(
          food(portions: [portion('1 pepper', 12)]),
        );
        final sauceOptions = IngredientPortionConversion.forFood(
          food(portions: [portion('1 tbsp', 16)]),
        );
        expect(
          IngredientPortionConversion.suggest(
                peppers,
                pepperOptions,
              )!.gramsPerUnit *
              peppers.amount!,
          36,
        );
        expect(
          IngredientPortionConversion.suggest(
                sauce,
                sauceOptions,
              )!.gramsPerUnit *
              sauce.amount!,
          24,
        );
      }
    },
  );
  test('splitting also applies to structured website recipes', () {
    final draft = RecipeImportDraft.fromHtml(
      '<script type="application/ld+json">{"@type":"Recipe","name":"Sauce","recipeIngredient":["3 chipotle chiles plus 1.5 tbsp adobo sauce"]}</script>',
      'https://example.org',
    ).single;
    expect(draft.ingredients, hasLength(2));
    expect(splitIngredientLine('salt and pepper'), ['salt and pepper']);
    expect(splitIngredientLine('1 tbsp olive oil plus extra for serving'), [
      '1 tbsp olive oil plus extra for serving',
    ]);
  });
  test(
    'gram equivalent on a product label respects the serving multiplier',
    () {
      final options = IngredientPortionConversion.forFood(
        food(serving: '2 Tbsp (30 g)'),
      );
      expect(options.single.gramsPerUnit, 15);
      expect(
        IngredientPortionConversion.suggest(
              ImportedIngredientLine.parse('1.5 tbsp sauce'),
              options,
            )!.gramsPerUnit *
            1.5,
        22.5,
      );
      expect(
        IngredientPortionConversion.forFood(food(serving: '1 tbsp (15 ml)')),
        isEmpty,
      );
    },
  );
  test('fractional portion amounts are normalized per unit', () {
    final options = IngredientPortionConversion.forFood(
      food(portions: [portion('1/2 cup', 80)]),
    );
    expect(options.single.gramsPerUnit, 160);
  });
  test('count sizes with different weights require an explicit choice', () {
    final options = IngredientPortionConversion.forFood(
      food(
        portions: [
          portion('1 small pepper', 10),
          portion('1 large pepper', 25),
        ],
      ),
    );
    expect(
      IngredientPortionConversion.suggest(
        ImportedIngredientLine.parse('3 peppers'),
        options,
      ),
      isNull,
    );
    expect(
      IngredientPortionConversion.suggest(
        ImportedIngredientLine.parse('3 peppers'),
        IngredientPortionConversion.forFood(
          food(portions: [portion('1 tbsp', 10)]),
        ),
      ),
      isNull,
    );
  });
  test('missing or invalid food-specific data never invents a density', () {
    expect(IngredientPortionConversion.forFood(food()), isEmpty);
    final options = IngredientPortionConversion.forFood(
      food(
        portions: [
          portion('1 tbsp', double.nan),
          portion('1 tbsp', -2),
          portion('1 serving', 100),
        ],
      ),
    );
    expect(options, isEmpty);
  });
}
