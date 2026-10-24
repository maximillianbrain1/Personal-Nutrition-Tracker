// Opt-in live QA: real websites, production food lookups, real encrypted Hive.
// Run only on a simulator. A temporary QA profile is removed after the run.
import 'dart:io';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:provider/provider.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/usecase/create_profile_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_profile_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/switch_profile_usecase.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/recipes/data/recipe_website_reader.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/recipe_builder_screen.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/recipe_import_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

Finder identified(String id) => find.byWidgetPredicate(
  (w) => w is Semantics && w.properties.identifier == id,
);
Finder field(String id) =>
    find.descendant(of: identified(id), matching: find.byType(TextField));
Future<void> waitFor(
  WidgetTester tester,
  Finder finder, {
  int seconds = 420,
}) async {
  final end = DateTime.now().add(Duration(seconds: seconds));
  while (finder.evaluate().isEmpty && DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 250));
  }
  expect(finder, findsWidgets);
}

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  if (!const bool.fromEnvironment('RUN_LIVE_RECIPE_QA')) {
    testWidgets('live website QA requires explicit opt-in', (_) async {
      markTestSkipped(
        'Use --dart-define=RUN_LIVE_RECIPE_QA=true on a simulator.',
      );
    });
    return;
  }
  ProfileEntity? original;
  ProfileEntity? qa;
  setUpAll(() async {
    await initLocator();
    final profiles = locator<GetProfilesUsecase>();
    final stale = profiles
        .getProfiles()
        .where((p) => p.name == 'Temporary recipe website QA')
        .toList();
    final safe = profiles
        .getProfiles()
        .where((p) => p.name != 'Temporary recipe website QA')
        .first;
    await locator<SwitchProfileUsecase>().switchProfile(safe);
    for (final profile in stale) {
      await locator<DeleteProfileUsecase>().deleteProfile(profile);
    }
    original = profiles.getActiveProfile();
    qa = await locator<CreateProfileUsecase>().createProfile(
      name: 'Temporary recipe website QA',
    );
    await locator<SwitchProfileUsecase>().switchProfile(qa!);
  });
  tearDownAll(() async {
    if (original != null) {
      await locator<SwitchProfileUsecase>().switchProfile(original!);
    }
    if (qa != null) await locator<DeleteProfileUsecase>().deleteProfile(qa!);
  });
  const urls = [
    'https://www.myforkinglife.com/chipotle-chicken/',
    'https://www.budgetbytes.com/smoky-black-bean-soup/',
    'https://www.kingarthurbaking.com/recipes/banana-bread-recipe',
    'https://www.bbcgoodfood.com/recipes/kadala-curry',
    'https://www.cspi.org/recipe/simple-lentil-soup',
  ];
  for (var index = 0; index < urls.length; index++) {
    final url = urls[index];
    testWidgets(
      'live import and persistent draft: $url',
      (tester) async {
        final extracted = (await RecipeWebsiteReader().read(url)).first;
        final repository = locator<RecipeRepository>();
        final before = repository.getAllRecipes().map((r) => r.id).toSet();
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
                    child: const Text('Open live import'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tap(tester, find.text('Open live import'));
        await tester.enterText(field('recipe-import-input'), url);
        await tap(tester, identified('recipe-import-review'));
        await waitFor(tester, field('recipe-import-name'));
        await tester.pumpAndSettle();
        expect(find.text(extracted.name), findsOneWidget);
        expect(
          find.text('Check or edit'),
          findsNWidgets(extracted.ingredients.length),
        );
        await tester.scrollUntilVisible(
          identified('recipe-import-edit'),
          250,
          scrollable: find.byType(Scrollable).first,
        );
        await tap(tester, identified('recipe-import-edit'));
        expect(find.byType(RecipeBuilderScreen), findsOneWidget);
        // Every ingredient is intentionally unconfirmed: missing weights must not
        // prevent saving and no source ingredient may disappear.
        await tap(tester, identified('recipe-builder-save'));
        await waitFor(tester, find.text('Open live import'));
        final saved = repository
            .getAllRecipes()
            .where((r) => !before.contains(r.id))
            .single;
        expect(saved.hasPendingIngredients, isTrue);
        expect(
          saved.ingredients.map((i) => i.pendingImportLine),
          extracted.ingredients,
        );
        expect(saved.description, contains(url));
        expect(saved.aggregatedNutrimentsPer100.energyKcal100, isNull);
        await File(
          '${Directory.systemTemp.path}/brickscale-live-matches-$index.json',
        ).writeAsString(
          jsonEncode([
            for (final ingredient in saved.ingredients)
              {
                'original': ingredient.pendingImportLine,
                'matchedFood': ingredient.snapshotMeal.name,
                'source': ingredient.snapshotMeal.source.name,
                'caloriesPer100':
                    ingredient.snapshotMeal.nutriments.energyKcal100,
              },
          ]),
        );
        final matched = saved.ingredients
            .where((i) => i.snapshotMeal.nutriments.energyKcal100 != null)
            .length;
        await locator<SwitchProfileUsecase>().switchProfile(original!);
        await locator<SwitchProfileUsecase>().switchProfile(qa!);
        final reopened = repository.getRecipeById(saved.id)!;
        expect(
          reopened.ingredients.map((i) => i.pendingImportLine),
          extracted.ingredients,
        );
        final editing = tester
            .state<NavigatorState>(find.byType(Navigator).first)
            .pushNamed(
              NavigationOptions.recipeBuilderRoute,
              arguments: RecipeBuilderArguments(existing: reopened),
            );
        await tester.pumpAndSettle();
        expect(find.text(reopened.name), findsOneWidget);
        final shot = await binding.takeScreenshot('live-recipe-$index');
        final path =
            '${Directory.systemTemp.path}/brickscale-live-recipe-$index.png';
        await File(path).writeAsBytes(shot);
        await tap(tester, identified('recipe-builder-save'));
        await editing;
        debugPrint(
          'LIVE_RECIPE_QA: url=$url ingredients=${saved.ingredients.length} foodMatches=$matched persisted=true screenshot=$path',
        );
        expect(tester.takeException(), isNull);
      },
      timeout: const Timeout(Duration(minutes: 12)),
    );
  }
}
