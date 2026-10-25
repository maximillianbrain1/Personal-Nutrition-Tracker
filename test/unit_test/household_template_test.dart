import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/features/household_sharing/data/household_draft_store.dart';
import 'package:opennutritracker/features/household_sharing/domain/household_draft.dart';
import 'package:opennutritracker/features/household_sharing/domain/household_template.dart';
import 'package:opennutritracker/features/training/domain/training_models.dart';
import '../fixture/household_template_fixtures.dart';

void main() {
  test(
    'recipe preserves food nutrients/cooked yield, excludes personal metadata',
    () {
      final template = HouseholdTemplate.fromRecipe(householdRecipeFixture());
      final json = jsonEncode(template.toJson());
      expect(json, isNot(contains('private')));
      expect(json, isNot(contains('2020')));
      final recipe = template.toRecipe();
      expect(recipe.id, isNot('private-recipe-id'));
      expect(recipe.totalWeightG, 80);
      expect(recipe.servingsCount, 2);
      expect(recipe.hasValidCookedYield, true);
      expect(recipe.aggregatedNutrimentsPer100.iron100, closeTo(3.125, .001));
      expect(recipe.aggregatedNutrimentsPer100.energyKcal100, 500);
      expect(recipe.imagePath, isNull);
      expect(recipe.description, isNull);
      expect(recipe.cookedYieldMeasuredAt, isNull);
    },
  );

  test(
    'routine includes prescriptions only, never actual training or notes',
    () {
      final template = HouseholdTemplate.fromRoutine(householdRoutineFixture());
      final encoded = jsonEncode(template.toJson());
      for (final forbidden in [
        'private',
        'loadKg',
        'targetLoadKg',
        'rpe',
        'repsInReserve',
        'completedAt',
        'status',
        'notes',
        'progressionIncrementKg',
      ]) {
        expect(encoded, isNot(contains(forbidden)));
      }
      final routine = template.toRoutine();
      final set = routine.exercises.single.sets.single;
      expect(set.status, TrainingSetStatus.pending);
      expect(set.loadKg, isNull);
      expect(set.reps, isNull);
      expect(set.targetLoadKg, isNull);
      expect(set.completedAt, isNull);
      expect(
        (set.targetRepsMin, set.targetRepsMax, set.restSeconds),
        (6, 10, 90),
      );
      expect(routine.exercises.single.groupId, 'template-group-0');
      expect(routine.id, isNot(template.toRoutine().id));
    },
  );

  test('snapshots cannot be changed through returned maps', () {
    final template = HouseholdTemplate.fromRecipe(householdRecipeFixture());
    final json = template.toJson();
    json['title'] = 'Changed';
    (json['content'] as Map)['batchWeightG'] = 1;
    expect(template.toJson()['title'], 'Rice bowl');
    expect(template.toRecipe().totalWeightG, 80);
  });

  test('all levels reject extra private fields', () {
    final recipe = HouseholdTemplate.fromRecipe(householdRecipeFixture());
    final routine = HouseholdTemplate.fromRoutine(householdRoutineFixture());
    for (final field in [
      'profileId',
      'healthLinks',
      'intakes',
      'bodyWeight',
      'loadKg',
      'completedAt',
      'externalId',
    ]) {
      for (final path in [
        'root',
        'content',
        'exercise',
        'set',
        'ingredient',
        'nutrients',
      ]) {
        final value = (path == 'exercise' || path == 'set' ? routine : recipe)
            .toJson();
        final content = value['content'] as Map;
        final target = switch (path) {
          'root' => value,
          'content' => content,
          'exercise' => content['exercises'][0] as Map,
          'set' => content['exercises'][0]['sets'][0] as Map,
          'ingredient' => content['ingredients'][0] as Map,
          _ => content['ingredients'][0]['nutrients'] as Map,
        };
        target[field] = 'private';
        expect(
          () => HouseholdTemplate.fromJson(value),
          throwsFormatException,
          reason: '$path.$field',
        );
      }
    }
  });

  test('invalid prescriptions and future schemas are refused', () {
    for (final value in [-1, 86401, '90', true]) {
      final json = HouseholdTemplate.fromRoutine(
        householdRoutineFixture(),
      ).toJson();
      json['content']['exercises'][0]['sets'][0]['restSeconds'] = value;
      expect(() => HouseholdTemplate.fromJson(json), throwsFormatException);
    }
    final json = HouseholdTemplate.fromRoutine(
      householdRoutineFixture(),
    ).toJson();
    json['content']['exercises'][0]['measurement'] = 'healthWorkout';
    expect(() => HouseholdTemplate.fromJson(json), throwsFormatException);
    json['schemaVersion'] = 99;
    expect(() => HouseholdTemplate.fromJson(json), throwsFormatException);
  });

  test('pending or stale recipe yield cannot become a household template', () {
    final recipe = householdRecipeFixture();
    expect(
      () => HouseholdTemplate.fromRecipe(
        recipe.copyWith(
          ingredients: [recipe.ingredients.first.copyWith(amount: 120)],
        ),
      ),
      throwsFormatException,
    );
    expect(
      () => HouseholdTemplate.fromRecipe(
        recipe.copyWith(
          ingredients: [
            recipe.ingredients.first.copyWith(pendingImportLine: 'rice'),
          ],
        ),
      ),
      throwsFormatException,
    );
  });

  test('v1 draft migration retains identity and equipment', () {
    const id = '3f59edaa-1234-4567-89ab-123456789abc';
    final draft = HouseholdDraft.fromLocalJson({
      'schemaVersion': 1,
      'householdId': id,
      'localOwnerId': id,
      'equipment': ['oven'],
    });
    expect(draft.id, id);
    expect(draft.equipment, {HouseholdEquipment.oven});
    expect(draft.templates, isEmpty);
    expect(draft.toCloudKitDraft()['schemaVersion'], 2);
    expect(draft.toCloudKitDraft(), isNot(contains('localOwnerId')));
  });

  test(
    'owner-scoped library persists, deduplicates and removes independent snapshots',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'household-library-',
      );
      Hive.init(directory.path);
      var box = await Hive.openBox<String>(
        'library',
        encryptionCipher: HiveAesCipher(List.generate(32, (i) => i)),
      );
      try {
        var store = HouseholdDraftStore(box);
        final draft = await store.create();
        final recipe = HouseholdTemplate.fromRecipe(householdRecipeFixture());
        final routine = HouseholdTemplate.fromRoutine(
          householdRoutineFixture(),
        );
        await expectLater(
          store.addTemplate(localOwnerId: 'wrong', template: recipe),
          throwsStateError,
        );
        await store.addTemplate(
          localOwnerId: draft.localOwnerId,
          template: recipe,
        );
        await store.addTemplate(
          localOwnerId: draft.localOwnerId,
          template: recipe,
        );
        await store.addTemplate(
          localOwnerId: draft.localOwnerId,
          template: routine,
        );
        expect(store.read()!.templates.length, 2);
        final conflict = recipe.toJson()..['title'] = 'Conflict';
        await expectLater(
          store.addTemplate(
            localOwnerId: draft.localOwnerId,
            template: HouseholdTemplate.fromJson(conflict),
          ),
          throwsFormatException,
        );
        await box.close();
        box = await Hive.openBox<String>(
          'library',
          encryptionCipher: HiveAesCipher(List.generate(32, (i) => i)),
        );
        store = HouseholdDraftStore(box);
        expect(store.read()!.templates.map((e) => e.id), [
          recipe.id,
          routine.id,
        ]);
        final updated = await store.removeTemplate(
          localOwnerId: draft.localOwnerId,
          id: recipe.id,
        );
        expect(updated.templates.single.id, routine.id);
        expect(
          householdRecipeFixture().ingredients.single.snapshotMeal.name,
          'Rice',
        );
      } finally {
        await box.close();
        await directory.delete(recursive: true);
      }
    },
  );

  test('cross-platform native fixtures use the same versioned contract', () {
    final fixture =
        jsonDecode(
              File('test/fixture/household_templates.json').readAsStringSync(),
            )
            as Map;
    for (final item in fixture['templates'] as List) {
      final parsed = HouseholdTemplate.fromJson(
        Map<String, dynamic>.from(item as Map),
      );
      expect(parsed.toJson(), item);
    }
  });
}
