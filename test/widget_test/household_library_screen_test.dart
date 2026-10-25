import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/features/household_sharing/data/household_draft_store.dart';
import 'package:opennutritracker/features/household_sharing/domain/household_template.dart';
import 'package:opennutritracker/features/household_sharing/domain/household_draft.dart';
import 'package:opennutritracker/features/household_sharing/presentation/household_library_screen.dart';
import 'package:opennutritracker/features/training/data/training_repository.dart';
import 'package:opennutritracker/features/training/domain/training_models.dart';
import 'package:opennutritracker/generated/l10n.dart';
import '../fixture/household_template_fixtures.dart';

// Filesystem persistence is covered separately with encrypted real Hive boxes.
class _UnusedBox extends Fake implements Box<String> {}

class _Store extends HouseholdDraftStore {
  _Store() : super(_UnusedBox());
  HouseholdDraft? value;
  @override
  HouseholdDraft? read() => value;
  @override
  Future<HouseholdDraft> create() async => value ??= HouseholdDraft(
    id: '3f59edaa-1234-4567-89ab-123456789abc',
    localOwnerId: '4f59edaa-1234-4567-89ab-123456789abc',
  );
  @override
  Future<HouseholdDraft> addTemplate({
    required String localOwnerId,
    required HouseholdTemplate template,
  }) async => value = value!.withTemplates([...value!.templates, template]);
  @override
  Future<HouseholdDraft> removeTemplate({
    required String localOwnerId,
    required String id,
  }) async => value = value!.withTemplates(
    value!.templates.where((e) => e.id != id).toList(),
  );
}

class _Recipes extends Fake implements RecipeRepository {
  RecipeEntity? saved;
  @override
  List<RecipeEntity> getAllRecipes() => [householdRecipeFixture()];
  @override
  Future<void> saveRecipe(RecipeEntity recipe) async {
    saved = recipe;
  }
}

class _Training extends TrainingRepository {
  _Training() : super(HiveDBProvider());
  TrainingRoutine? saved;
  @override
  Future<void> load() async {}
  @override
  List<TrainingRoutine> get routines => [householdRoutineFixture()];
  @override
  Future<void> saveRoutine(TrainingRoutine routine) async {
    saved = routine;
  }
}

void main() {
  late _Store store;
  late _Recipes recipes;
  late _Training training;
  setUp(() async {
    store = _Store();
    recipes = _Recipes();
    training = _Training();
  });
  tearDown(() async {
    training.dispose();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });
  Future<S> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(750, 1900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          S.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en')],
        home: HouseholdLibraryScreen(
          store: store,
          recipes: recipes,
          training: training,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return S.of(tester.element(find.byType(HouseholdLibraryScreen)));
  }

  testWidgets(
    'explicit recipe review adds snapshot and uses independent copy',
    (tester) async {
      final s = await pump(tester);
      expect(find.text(s.householdLibraryOffline), findsOneWidget);
      expect(store.read(), isNull);
      await tester.tap(
        find.bySemanticsIdentifier('household-library-add-recipe'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rice bowl'));
      await tester.pumpAndSettle();
      expect(store.read(), isNull); // Review is not a save or upload.
      expect(find.text('Rice'), findsOneWidget);
      await tester.tap(find.bySemanticsIdentifier('household-library-confirm'));
      await tester.pumpAndSettle();
      final item = store.read()!.templates.single;
      await tester.tap(find.text('Rice bowl'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(s.householdLibraryUseCopy));
      await tester.pumpAndSettle();
      expect(recipes.saved!.id, isNot(item.id));
      expect(recipes.saved!.hasValidCookedYield, true);
      expect(recipes.saved!.aggregatedNutrimentsPer100.energyKcal100, 500);
      expect(store.read()!.templates.single.id, item.id);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'manual import reviews, saves and copies only sanitized routine',
    (tester) async {
      String? clipboard;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'Clipboard.setData') {
              clipboard = (call.arguments as Map)['text'] as String;
            }
            return null;
          });
      final template = HouseholdTemplate.fromRoutine(householdRoutineFixture());
      final s = await pump(tester);
      await tester.tap(find.bySemanticsIdentifier('household-library-import'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextField),
        jsonEncode(template.toJson()),
      );
      await tester.tap(find.text(s.importAction));
      await tester.pumpAndSettle();
      expect(store.read(), isNull);
      await tester.tap(find.bySemanticsIdentifier('household-library-confirm'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bench routine'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(s.householdCopyTemplate));
      await tester.pumpAndSettle();
      expect(
        HouseholdTemplate.fromJson(
          jsonDecode(clipboard!) as Map<String, dynamic>,
        ).id,
        template.id,
      );
      expect(clipboard, isNot(contains('private')));
      await tester.tap(find.text('Bench routine'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(s.householdLibraryUseCopy));
      await tester.pumpAndSettle();
      expect(training.saved!.exercises.single.sets.single.loadKg, isNull);
      expect(
        training.saved!.exercises.single.sets.single.status,
        TrainingSetStatus.pending,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
