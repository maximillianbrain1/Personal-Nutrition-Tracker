import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/training/domain/training_catalog.dart';
import 'package:opennutritracker/features/training/domain/training_models.dart';
import 'package:opennutritracker/features/household_sharing/domain/household_template.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(TrainingCatalog.loadBundled);
  test(
    'pinned offline source contains 868 active, unique, attributed exercises',
    () {
      expect(TrainingCatalog.bundledExercises.length, 868);
      expect(
        TrainingCatalog.bundledExercises.map((e) => e.id).toSet().length,
        868,
      );
      for (final exercise in TrainingCatalog.bundledExercises) {
        expect(exercise.name.trim(), isNotEmpty);
        expect(exercise.attribution, isNotNull);
        expect(
          exercise.attribution!.license,
          isIn(['CC-BY-SA-3.0', 'CC-BY-SA-4.0', 'CC0-1.0']),
        );
        expect(
          TrainingExercise.fromJson(exercise.toJson()).toJson(),
          exercise.toJson(),
        );
      }
    },
  );
  test(
    'source includes common gym equipment and translated exercise definitions',
    () {
      expect(
        TrainingCatalog.bundledExercises.any(
          (e) => e.name.toLowerCase().contains('bench press'),
        ),
        true,
      );
      expect(
        TrainingCatalog.bundledExercises.any(
          (e) => e.name.toLowerCase().contains('squat'),
        ),
        true,
      );
      final sample = TrainingCatalog.bundledExercises.first;
      final german = TrainingCatalog.localized(sample, 'de');
      expect(german.id, sample.id);
      expect(german.name, isNot(sample.name));
      expect(german.attribution!.translationLicense, isNotEmpty);
      expect(TrainingCatalog.localized(sample, 'sk').name, sample.name);
    },
  );
  test(
    'catalog classification covers timed loads and distance with duration',
    () {
      expect(
        TrainingCatalog.bundledExercises.any(
          (e) => e.measurement == ExerciseMeasurement.weightedDuration,
        ),
        true,
      );
      expect(
        TrainingCatalog.bundledExercises.any(
          (e) => e.measurement == ExerciseMeasurement.distanceDuration,
        ),
        true,
      );
      expect(
        TrainingSet(
          id: 'a',
          durationSeconds: 30,
        ).validFor(ExerciseMeasurement.weightedDuration),
        false,
      );
      expect(
        TrainingSet(
          id: 'a',
          durationSeconds: 30,
          loadKg: 5,
        ).validFor(ExerciseMeasurement.weightedDuration),
        true,
      );
      expect(
        TrainingSet(
          id: 'a',
          distanceMeters: 100,
        ).validFor(ExerciseMeasurement.distanceDuration),
        false,
      );
      expect(
        TrainingSet(
          id: 'a',
          distanceMeters: 100,
          durationSeconds: 60,
        ).validFor(ExerciseMeasurement.distanceDuration),
        true,
      );
    },
  );
  test(
    'public attribution survives household routine copies; personal results do not',
    () {
      final exercise = TrainingCatalog.bundledExercises.first;
      final routine = TrainingRoutine(
        id: 'private',
        name: 'Routine',
        exercises: [
          RoutineExercise(
            id: 'private-entry',
            exercise: exercise,
            sets: [
              TrainingSet(
                id: 'private-set',
                loadKg: 90,
                reps: 8,
                repsInReserve: 2,
                targetRepsMin: 8,
                targetRepsMax: 12,
                restSeconds: 90,
              ),
            ],
          ),
        ],
      );
      final item = HouseholdTemplate.fromRoutine(routine);
      expect(item.toJson()['schemaVersion'], 2);
      final copy = item.toRoutine().exercises.single;
      expect(
        copy.exercise.attribution!.toJson(),
        exercise.attribution!.toJson(),
      );
      expect(copy.sets.single.loadKg, isNull);
      expect(jsonEncode(item.toJson()), isNot(contains('private')));
      final invalid = item.toJson();
      invalid['content']['exercises'][0]['attribution']['healthLinks'] = [];
      expect(() => HouseholdTemplate.fromJson(invalid), throwsFormatException);
    },
  );
}
