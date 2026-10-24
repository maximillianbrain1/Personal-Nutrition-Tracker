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
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/resolve_parsed_meals_usecase.dart';
import 'package:opennutritracker/features/add_meal/util/meal_text_parser.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipe_builder_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/recipe_builder_screen.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/recipe_import_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

class _MemoryRecipes implements RecipeRepository {
  RecipeEntity? saved;
  @override
  Future<void> saveRecipe(RecipeEntity recipe) async {
    saved = recipe;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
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
          MealEntity(
            code: item.query,
            name: item.query,
            url: null,
            mealQuantity: '100',
            mealUnit: 'g',
            servingQuantity: null,
            servingUnit: null,
            servingSize: null,
            source: MealSourceEntity.fdc,
            nutriments: const MealNutrimentsEntity(
              energyKcal100: 100,
              carbohydrates100: 10,
              fat100: 2,
              proteins100: 15,
              sugars100: null,
              saturatedFat100: null,
              fiber100: null,
            ),
          ),
        ],
      ),
  ];
}

Finder identified(String id) => find.byWidgetPredicate(
  (w) => w is Semantics && w.properties.identifier == id,
);
Finder field(String id) =>
    find.descendant(of: identified(id), matching: find.byType(TextField));

void main() {
  tearDown(() async {
    await locator.reset();
  });

  testWidgets(
    'paste, review, confirm weights, edit and save without diary writes',
    (tester) async {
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
                    MaterialPageRoute(
                      builder: (_) => const RecipeImportScreen(),
                    ),
                  ),
                  child: const Text('Open import'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open import'));
      await tester.pumpAndSettle();
      await tester.enterText(
        field('recipe-import-input'),
        'Chicken bowl\nServes 2\nIngredients\n300 g chicken\n1 cup cooked rice\nInstructions\nCook and serve.',
      );
      await tester.ensureVisible(identified('recipe-import-review'));
      await tester.tap(identified('recipe-import-review'));
      await tester.pumpAndSettle();
      expect(repository.saved, isNull);
      expect(find.text('Chicken bowl'), findsOneWidget);
      await tester.tap(find.text('Check or edit').first);
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(field('recipe-import-grams')).controller!.text,
        '300.00',
      );
      await tester.tap(identified('recipe-import-confirm-ingredient'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Check or edit').last);
      await tester.pumpAndSettle();
      // A cup cannot silently become 1 g or a guessed gram weight.
      expect(
        tester.widget<TextField>(field('recipe-import-grams')).controller!.text,
        isEmpty,
      );
      await tester.enterText(field('recipe-import-grams'), '180');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.tap(identified('recipe-import-confirm-ingredient'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        identified('recipe-import-edit'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(identified('recipe-import-edit'));
      await tester.pumpAndSettle();
      expect(find.byType(RecipeBuilderScreen), findsOneWidget);
      expect(repository.saved, isNull);
      await tester.tap(identified('recipe-builder-save'));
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
}
