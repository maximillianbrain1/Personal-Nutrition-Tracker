import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/ai/apple_intelligence_service.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_portion_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/resolve_parsed_meals_usecase.dart';
import 'package:opennutritracker/features/add_meal/util/meal_text_parser.dart';
import 'package:opennutritracker/features/recipes/domain/recipe_assisted_match.dart';
import 'package:opennutritracker/features/recipes/domain/recipe_import_draft.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipe_import_cubit.dart';

class _Apple extends AppleIntelligenceService {
  @override
  Future<bool> isEnabled() async => true;
  @override
  Future<AppleIntelligenceAvailability> availability() async =>
      AppleIntelligenceAvailability.available;
}

const lines = [
  '1 pound of dry spaghetti pasta',
  '5 tablespoons olive oil',
  '2 pounds peeled and deveined 16/20 shrimp',
  '6 thinly sliced garlic cloves',
  '1 peeled small-diced shallot',
  '1 seeded small-diced Fresno pepper, sub 1 to 2 teaspoons of pepper flakes',
  'juice of 1 lemon',
  '1 cup dry white wine',
  '4 tablespoons unsalted butter',
  '1 cup grated Parmigiano Reggiano',
  '¼ cup finely minced fresh parsley',
  'Zest of ½ lemon',
  'coarse salt and freshly cracked pepper to taste',
];
const queries = [
  'spaghetti dry',
  'olive oil',
  'shrimp',
  'garlic',
  'shallot',
  'Fresno pepper',
  'lemon juice',
  'white wine dry',
  'butter unsalted',
  'Parmesan cheese grated',
  'parsley fresh',
  'lemon zest',
  'salt and black pepper',
];

MealEntity _food(String name, {String? measure, double grams = 10}) =>
    MealEntity(
      code: name,
      name: name,
      url: null,
      mealQuantity: '100',
      mealUnit: 'g',
      servingQuantity: null,
      servingUnit: null,
      servingSize: null,
      nutriments: const MealNutrimentsEntity(
        energyKcal100: 100,
        carbohydrates100: null,
        fat100: null,
        proteins100: null,
        sugars100: null,
        saturatedFat100: null,
        fiber100: null,
      ),
      source: MealSourceEntity.fdc,
      portions: measure == null
          ? []
          : [
              MealPortionEntity(
                label: measure,
                gramWeight: grams,
                localized: false,
              ),
            ],
    );

class _Resolver implements ResolveParsedMealsUseCase {
  final seen = <String>[];
  @override
  Future<List<ResolvedMealItem>> resolve(List<ParsedMealItem> items) async {
    seen.addAll(items.map((i) => i.query));
    return items.map((item) {
      final index = queries.indexOf(item.query);
      final measure = switch (index) {
        1 || 8 => '1 tbsp',
        3 => '1 clove',
        4 || 5 => '1 piece',
        6 => '1 lemon yields',
        7 || 9 || 10 => '1 cup',
        11 => '1 tsp',
        _ => null,
      };
      return ResolvedMealItem(
        parsed: item,
        candidates: [
          _food('unrelated dish'),
          _food(item.query, measure: measure),
        ],
        selectedIndex: 0,
        confidence: 0.2,
      );
    }).toList();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(
    () => messenger.setMockMethodCallHandler(
      AppleIntelligenceService.channel,
      null,
    ),
  );

  test(
    'all thirteen rows are searched and matched, with no three-row cap',
    () async {
      var queryRows = 0, matchRows = 0;
      messenger.setMockMethodCallHandler(AppleIntelligenceService.channel, (
        call,
      ) async {
        if (call.method != 'generate') return null;
        final args = call.arguments as Map;
        final input = jsonDecode(args['input'] as String) as Map;
        final rows = input['ingredients'] as List;
        if (args['task'] == 'recipeQueries') {
          queryRows += rows.length;
          return {
            'queries': [
              for (final row in rows)
                {
                  'ingredientIndex': row['ingredientIndex'],
                  'query': queries[lines.indexOf(row['source'] as String)],
                  'requiresChoice': (row['source'] as String).contains('sub '),
                },
            ],
          };
        }
        matchRows += rows.length;
        return {
          'matches': [
            for (final row in rows)
              {
                'ingredientIndex': row['ingredientIndex'],
                'candidateIndex': 1,
                'portionIndex': 0,
              },
          ],
        };
      });
      final resolver = _Resolver();
      final cubit = RecipeImportCubit(resolver, apple: _Apple());
      await cubit.resolve(
        const RecipeImportDraft(name: 'Shrimp pasta', ingredients: lines),
      );
      expect(queryRows, 13);
      expect(matchRows, 13);
      expect(resolver.seen, queries);
      expect(cubit.state.items, hasLength(13));
      expect(
        cubit.state.assistedMatches.every((m) => m.selectedByModel),
        isTrue,
      );
      expect(cubit.state.items[2].selected!.name, 'shrimp');
      expect(
        cubit.state.assistedMatches[0].suggestion(lines[0])!.convertedAmountG,
        closeTo(453.59237, .001),
      );
      expect(
        cubit.state.assistedMatches[2].suggestion(lines[2])!.convertedAmountG,
        closeTo(907.18474, .001),
      );
      expect(
        cubit.state.assistedMatches[3].suggestion(lines[3])!.convertedAmountG,
        60,
      );
      expect(
        cubit.state.assistedMatches[5].suggestion(lines[5]),
        isNull,
      ); // Alternative.
      expect(
        cubit.state.assistedMatches[6].suggestion(lines[6])!.convertedAmountG,
        10,
      ); // Source portion, no estimate.
      expect(
        cubit.state.assistedMatches[11].suggestion(lines[11])!.isEstimated,
        isTrue,
      ); // Missing portion uses a marked estimate.
      expect(
        cubit.state.assistedMatches[12].suggestion(lines[12]),
        isNull,
      ); // To taste.
      expect(
        cubit.state.assistedMatches.asMap().entries.where(
          (e) => e.value.suggestion(lines[e.key]) != null,
        ),
        hasLength(11),
      );
      await cubit.close();
    },
  );

  test(
    'out-of-range or duplicate model indices never become suggestions',
    () async {
      messenger.setMockMethodCallHandler(AppleIntelligenceService.channel, (
        call,
      ) async {
        final args = call.arguments as Map;
        if (args['task'] == 'recipeQueries') return {'queries': []};
        return {
          'matches': [
            {'ingredientIndex': 0, 'candidateIndex': 99, 'portionIndex': 0},
            {'ingredientIndex': 1, 'candidateIndex': 1, 'portionIndex': 0},
            {'ingredientIndex': 1, 'candidateIndex': 0, 'portionIndex': 0},
          ],
        };
      });
      final cubit = RecipeImportCubit(_Resolver(), apple: _Apple());
      await cubit.resolve(
        const RecipeImportDraft(
          name: 'Pasta',
          ingredients: ['100 g pasta', '100 g butter'],
        ),
      );
      expect(
        cubit.state.assistedMatches.any((m) => m.selectedByModel),
        isFalse,
      );
      expect(
        cubit.state.assistedMatches.first.suggestion('100 g pasta'),
        isNull,
      );
      await cubit.close();
    },
  );

  test(
    'missing household portions use a marked food-specific estimate',
    () {
      final row = ResolvedMealItem(
        parsed: const ParsedMealItem(query: 'olive oil'),
        candidates: [_food('olive oil')],
        selectedIndex: 0,
        confidence: .2,
      );
      final match = RecipeAssistedMatch(
        row,
        selectedByModel: true,
        portionIndex: 99,
      );
      expect(match.suggestion('5 tablespoons olive oil')!.convertedAmountG, 67.5);
      expect(match.suggestion('5 tablespoons olive oil')!.isEstimated, isTrue);
    },
  );

  test(
    'lemon juice and zest retain counts without using a whole lemon weight',
    () {
      final juice = ImportedIngredientLine.parse('juice of 1 lemon');
      final zest = ImportedIngredientLine.parse('Zest of ½ lemon');
      expect(juice.amount, 1);
      expect(juice.query, 'lemon juice');
      expect(zest.amount, .5);
      expect(zest.query, 'lemon zest');
      expect(juice.grams, isNull);
    },
  );
}
