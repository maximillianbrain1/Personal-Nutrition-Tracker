import 'package:opennutritracker/core/ai/apple_intelligence_service.dart';
import 'package:opennutritracker/features/recipes/domain/recipe_import_draft.dart';
import 'dart:convert';
import 'package:opennutritracker/core/data/dbo/recipe_dbo.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/core/domain/usecase/compute_recipe_nutrition_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/save_recipe_usecase.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_portion_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/resolve_parsed_meals_usecase.dart';
import 'package:opennutritracker/features/add_meal/util/meal_text_parser.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipe_builder_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/recipe_builder_screen.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/recipe_import_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

class _EnabledApple extends AppleIntelligenceService {
  @override
  Future<bool> isEnabled() async => true;
  @override
  Future<AppleIntelligenceAvailability> availability() async =>
      AppleIntelligenceAvailability.available;
  @override
  Future<void> prewarm() async {}
}

class _MemoryRecipes implements RecipeRepository {
  RecipeEntity? saved;
  @override
  Future<void> saveRecipe(RecipeEntity recipe) async {
    saved = recipe;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

MealEntity _food(String query, {bool alternate = false}) {
  final portionLabel = query.contains('chilis') ? '1 pepper' : '1 tbsp';
  final portionGrams = query.contains('chilis')
      ? 12.0
      : query == 'adobo sauce'
      ? 16.0
      : alternate
      ? 15.0
      : 13.5;
  final hasPortion =
      query.contains('oil') ||
      query.contains('chilis') ||
      query == 'adobo sauce';
  return MealEntity(
    code: '$query-$alternate',
    name: alternate ? '$query alternative' : query,
    url: null,
    mealQuantity: '100',
    mealUnit: 'g',
    servingQuantity: null,
    servingUnit: null,
    servingSize: null,
    source: MealSourceEntity.fdc,
    portions: hasPortion
        ? [
            MealPortionEntity(
              label: portionLabel,
              gramWeight: portionGrams,
              localized: false,
            ),
          ]
        : const [],
    nutriments: const MealNutrimentsEntity(
      energyKcal100: 100,
      carbohydrates100: 10,
      fat100: 2,
      proteins100: 15,
      sugars100: null,
      saturatedFat100: null,
      fiber100: null,
    ),
  );
}

class _Resolver implements ResolveParsedMealsUseCase {
  @override
  Future<List<ResolvedMealItem>> resolve(List<ParsedMealItem> items) async => [
    for (final item in items)
      ResolvedMealItem(
        parsed: item,
        selectedIndex: 0,
        confidence: .9,
        candidates: [
          _food(item.query),
          if (item.query.contains('oil')) _food(item.query, alternate: true),
        ],
      ),
  ];
}

Finder identified(String id) => find.byWidgetPredicate(
  (w) => w is Semantics && w.properties.identifier == id,
);
Finder field(String id) =>
    find.descendant(of: identified(id), matching: find.byType(TextField));

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<_MemoryRecipes> _openImport(WidgetTester tester, String input) async {
  final repository = _MemoryRecipes();
  locator.registerFactory<ResolveParsedMealsUseCase>(() => _Resolver());
  locator.registerFactory<RecipeBuilderBloc>(
    () => RecipeBuilderBloc(
      ComputeRecipeNutritionUseCase(),
      SaveRecipeUseCase(repository, ComputeRecipeNutritionUseCase()),
    ),
  );
  await tester.pumpWidget(
    MaterialApp(
      builder: (_, child) => ChangeNotifierProvider(
        create: (_) => EnergyUnitProvider(),
        child: child!,
      ),
      localizationsDelegates: const [
        S.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: S.supportedLocales,
      locale: const Locale('en'),
      routes: {
        NavigationOptions.recipeBuilderRoute: (_) =>
            const RecipeBuilderScreen(),
      },
      home: Builder(
        builder: (ctx) => Scaffold(
          body: Center(
            child: FilledButton(
              onPressed: () => Navigator.of(ctx).push(
                MaterialPageRoute(builder: (_) => const RecipeImportScreen()),
              ),
              child: const Text('Open import'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await _tapVisible(tester, find.text('Open import'));
  await tester.pumpAndSettle();
  await tester.enterText(field('recipe-import-input'), input);
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.scrollUntilVisible(
    identified('recipe-import-review'),
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
  await _tapVisible(tester, identified('recipe-import-review'));
  await tester.pumpAndSettle();
  return repository;
}

void main() {
  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(AppleIntelligenceService.channel, null);
    await locator.reset();
  });

  testWidgets(
    'assisted rows continue and save without opening each ingredient',
    (tester) async {
      locator.registerSingleton<AppleIntelligenceService>(_EnabledApple());
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(AppleIntelligenceService.channel, (
            call,
          ) async {
            final args = call.arguments as Map;
            if (args['task'] == 'recipeImport') {
              final draft = RecipeImportDraft.fromText(args['input'] as String);
              return {
                'name': draft.name,
                'ingredients': draft.ingredients,
                'instructions': draft.instructions,
                'servings': draft.servings,
              };
            }
            final input = jsonDecode(args['input'] as String) as Map;
            final rows = input['ingredients'] as List;
            if (args['task'] == 'recipeQueries') return {'queries': []};
            return {
              'matches': [
                for (final row in rows)
                  {
                    'ingredientIndex': row['ingredientIndex'],
                    'candidateIndex': (row['source'] as String).contains('oil')
                        ? 1
                        : 0,
                    'portionIndex': 0,
                  },
              ],
            };
          });
      final repository = await _openImport(
        tester,
        'Pasta\nServes 2\nIngredients\n100 g pasta\n5 tablespoons olive oil',
      );
      await tester.scrollUntilVisible(
        identified('recipe-import-edit'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await _tapVisible(tester, identified('recipe-import-edit'));
      expect(find.byType(RecipeBuilderScreen), findsOneWidget);
      expect(repository.saved, isNull);
      await _tapVisible(tester, identified('recipe-builder-save'));
      expect(repository.saved!.ingredients, hasLength(2));
      expect(repository.saved!.ingredients.any((i) => i.isPending), isFalse);
      expect(repository.saved!.totalWeightG, 175);
      expect(
        repository.saved!.ingredients.last.snapshotMeal.name,
        'olive oil alternative',
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'paste, review, confirm weights, edit and save without diary writes',
    (tester) async {
      final repository = await _openImport(
        tester,
        'Chicken bowl\nServes 2\nIngredients\n300 g chicken\n1 cup cooked rice\nInstructions\nCook and serve.',
      );
      expect(repository.saved, isNull);
      expect(find.text('Chicken bowl'), findsOneWidget);
      await _tapVisible(tester, find.text('Check or edit').first);
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(field('recipe-import-grams')).controller!.text,
        '300.00',
      );
      await _tapVisible(tester, identified('recipe-import-confirm-ingredient'));
      await tester.pumpAndSettle();
      await _tapVisible(tester, find.text('Check or edit').last);
      await tester.pumpAndSettle();
      // A cup cannot silently become 1 g or a guessed gram weight.
      expect(
        tester.widget<TextField>(field('recipe-import-grams')).controller!.text,
        isEmpty,
      );
      await tester.enterText(field('recipe-import-grams'), '180');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await _tapVisible(tester, identified('recipe-import-confirm-ingredient'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        identified('recipe-import-edit'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await _tapVisible(tester, identified('recipe-import-edit'));
      await tester.pumpAndSettle();
      expect(find.byType(RecipeBuilderScreen), findsOneWidget);
      expect(repository.saved, isNull);
      await _tapVisible(tester, identified('recipe-builder-save'));
      await tester.pumpAndSettle();
      expect(repository.saved!.name, 'Chicken bowl');
      expect(repository.saved!.ingredients, hasLength(2));
      expect(repository.saved!.totalWeightG, 480);
      expect(repository.saved!.servingsCount, 2);
      expect(repository.saved!.description, 'Cook and serve.');
      expect(repository.saved!.aggregatedNutrimentsPer100.energyKcal100, 100);
      expect(find.text('Open import'), findsOneWidget);
      expect(tester.takeException(), isNull);
      // No diary services are registered: saving must use only recipe storage.
    },
  );
  testWidgets(
    'tablespoons, peppers and separate sauce use measured food portions',
    (tester) async {
      final repository = await _openImport(
        tester,
        'Chipotle sauce\nServes 2\nIngredients\n2 table spoons olive oil\n3 chipotle chilis in adobo sauce plus 1.5 tablespoon adobo sauce\nInstructions\nMix.',
      );
      expect(find.text('Check or edit'), findsNWidgets(3));
      await _tapVisible(tester, find.text('Check or edit').first);
      await tester.pumpAndSettle();
      expect(field('recipe-import-grams'), findsNothing);
      expect(
        tester
            .widget<TextField>(field('recipe-import-quantity'))
            .controller!
            .text,
        '2.0',
      );
      expect(find.textContaining('27.0000 g total'), findsOneWidget);
      // Changing the food match recalculates using its own portion weight.
      await _tapVisible(tester, identified('recipe-import-food-match'));
      await tester.pumpAndSettle();
      await _tapVisible(tester, find.text('olive oil alternative').last);
      await tester.pumpAndSettle();
      expect(find.textContaining('30.0000 g total'), findsOneWidget);
      await tester.ensureVisible(
        identified('recipe-import-confirm-ingredient'),
      );
      await _tapVisible(tester, identified('recipe-import-confirm-ingredient'));
      await tester.pumpAndSettle();
      for (final index in [1, 2]) {
        await tester.ensureVisible(find.text('Check or edit').at(index));
        await tester.pumpAndSettle();
        await _tapVisible(tester, find.text('Check or edit').at(index));
        await tester.pumpAndSettle();
        expect(field('recipe-import-grams'), findsNothing);
        expect(
          find.textContaining(
            index == 1 ? '36.0000 g total' : '24.0000 g total',
          ),
          findsOneWidget,
        );
        await tester.ensureVisible(
          identified('recipe-import-confirm-ingredient'),
        );
        await _tapVisible(
          tester,
          identified('recipe-import-confirm-ingredient'),
        );
        await tester.pumpAndSettle();
      }
      await tester.scrollUntilVisible(
        identified('recipe-import-edit'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await _tapVisible(tester, identified('recipe-import-edit'));
      await tester.pumpAndSettle();
      await _tapVisible(tester, identified('recipe-builder-save'));
      await tester.pumpAndSettle();
      expect(repository.saved!.ingredients.map((i) => i.convertedAmountG), [
        30,
        36,
        24,
      ]);
      expect(repository.saved!.totalWeightG, 90);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('unfinished ingredients can be saved, reopened and completed', (
    tester,
  ) async {
    final repository = await _openImport(
      tester,
      'Draft bowl\nServes 2\nIngredients\n150 g chicken\n1 cup cooked rice\nInstructions\nCook and serve.',
    );
    await tester.scrollUntilVisible(
      identified('recipe-import-edit'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await _tapVisible(tester, identified('recipe-import-edit'));
    await tester.pumpAndSettle();
    await _tapVisible(tester, identified('recipe-builder-save'));
    await tester.pumpAndSettle();
    final draft = repository.saved!;
    expect(draft.hasPendingIngredients, isTrue);
    expect(draft.ingredients, hasLength(2));
    expect(draft.ingredients.map((i) => i.pendingImportLine), [
      '150 g chicken',
      '1 cup cooked rice',
    ]);
    expect(draft.totalWeightG, 0);
    expect(draft.aggregatedNutrimentsPer100.energyKcal100, isNull);
    expect(() => draft.toMealEntity(), throwsStateError);
    // Round trip through the same JSON data shape used for recipe backups.
    final reopened = RecipeEntity.fromDBO(
      RecipeDBO.fromJson(jsonDecode(jsonEncode(draft.toDBO().toJson()))),
    );
    final navigator = tester.state<NavigatorState>(
      find.byType(Navigator).first,
    );
    final editing = navigator.pushNamed(
      NavigationOptions.recipeBuilderRoute,
      arguments: RecipeBuilderArguments(existing: reopened),
    );
    await tester.pumpAndSettle();
    for (final entry in {
      '150 g chicken': '150.00',
      '1 cup cooked rice': '',
    }.entries) {
      final pending = find.text('Needs details · ${entry.key}');
      await tester.scrollUntilVisible(
        pending,
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await _tapVisible(tester, pending);
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(field('recipe-import-grams')).controller!.text,
        entry.value,
      );
      if (entry.value.isEmpty) {
        await tester.enterText(field('recipe-import-grams'), '180');
      }
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        identified('recipe-import-confirm-ingredient'),
      );
      await _tapVisible(tester, identified('recipe-import-confirm-ingredient'));
      await tester.pumpAndSettle();
    }
    await _tapVisible(tester, identified('recipe-builder-save'));
    await tester.pumpAndSettle();
    await editing;
    expect(repository.saved!.id, draft.id);
    expect(repository.saved!.hasPendingIngredients, isFalse);
    expect(repository.saved!.totalWeightG, 330);
    expect(repository.saved!.aggregatedNutrimentsPer100.energyKcal100, 100);
    expect(repository.saved!.toMealEntity().name, 'Draft bowl');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'saving partially confirmed import preserves every remaining ingredient',
    (tester) async {
      final repository = await _openImport(
        tester,
        'Partial bowl\nIngredients\n100 g chicken\n1 cup cooked rice',
      );
      await _tapVisible(tester, find.text('Check or edit').first);
      await tester.pumpAndSettle();
      await _tapVisible(tester, identified('recipe-import-confirm-ingredient'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        identified('recipe-import-edit'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await _tapVisible(tester, identified('recipe-import-edit'));
      await tester.pumpAndSettle();
      await _tapVisible(tester, identified('recipe-builder-save'));
      await tester.pumpAndSettle();
      expect(repository.saved!.ingredients.first.isPending, isFalse);
      expect(
        repository.saved!.ingredients.last.pendingImportLine,
        '1 cup cooked rice',
      );
      expect(repository.saved!.totalWeightG, 100);
      expect(repository.saved!.aggregatedNutrimentsPer100.proteins100, isNull);
      expect(tester.takeException(), isNull);
    },
  );
}
