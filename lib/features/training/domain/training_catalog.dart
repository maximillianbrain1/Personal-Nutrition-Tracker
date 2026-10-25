import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'training_models.dart';

/// Original exercise metadata. Contribution coefficients are transparent
/// heuristics for organizing training, not measured muscle activation.
class TrainingCatalog {
  static const version = 1;
  static List<TrainingExercise> bundledExercises = const [];
  static Map<String, dynamic> _records = {};
  static Map<String, dynamic> _equipment = {};
  static Future<void>? _loading;
  static Future<void> loadBundled() => _loading ??= _load();
  static Future<void> _load() async {
    LicenseRegistry.addLicense(() async* {
      for (final file in [
        'NOTICE.md',
        'ATTRIBUTION.md',
        'CC-BY-SA-3.0.txt',
        'CC-BY-SA-4.0.txt',
        'CC0-1.0.txt',
      ]) {
        yield LicenseEntryWithLineBreaks([
          'OpenExerciseDB / wger exercise data',
        ], await rootBundle.loadString('assets/training/$file'));
      }
    });
    final raw =
        jsonDecode(
              await rootBundle.loadString('assets/training/exercises.json'),
            )
            as Map<String, dynamic>;
    _records = {
      for (final row in raw['exercises'] as List) row['id'] as String: row,
    };
    _equipment =
        jsonDecode(
              await rootBundle.loadString('assets/training/equipment.json'),
            )
            as Map<String, dynamic>;
    bundledExercises = List.unmodifiable(
      _records.values.map((raw) {
        final translations = raw['translations'] as Map;
        final en = translations['en'] as Map;
        return TrainingExercise(
          id: raw['id'],
          name: en['name'],
          equipment: raw['equipment'],
          measurement: ExerciseMeasurement.values.byName(raw['measurement']),
          loadConvention: LoadConvention.values.byName(raw['loadConvention']),
          instructions: en['instructions'],
          muscles: trainingJsonMap(raw['muscles']).map(
            (k, v) =>
                MapEntry(MuscleGroup.values.byName(k), (v as num).toDouble()),
          ),
          attribution: TrainingAttribution.fromJson(
            trainingJsonMap(raw['attribution']),
          ),
        );
      }),
    );
  }

  static TrainingExercise localized(TrainingExercise exercise, String locale) {
    final record = _records[exercise.id] as Map?;
    final translation = (record?['translations'] as Map?)?[locale] as Map?;
    if (translation == null) return exercise;
    final a = exercise.attribution!;
    return exercise.copyWith(
      name: translation['name'],
      instructions: translation['instructions'],
      attribution: TrainingAttribution(
        sourceUrl: a.sourceUrl,
        license: a.license,
        author: a.author,
        translationLicense: translation['license'],
        translationAuthor: translation['author'],
      ),
    );
  }

  static String equipmentLabel(String value, String locale) =>
      (_equipment[locale] as Map?)?[value] as String? ??
      (_equipment['en'] as Map?)?[value] as String? ??
      value.replaceAll('_', ' ');

  static final List<TrainingExercise> exercises = List.unmodifiable([
    _exercise(
      'bench-press',
      'Bench press',
      'barbell',
      {
        MuscleGroup.chest: 1,
        MuscleGroup.triceps: .5,
        MuscleGroup.shoulders: .5,
      },
      'Total weight includes the bar. Lower under control and press.',
    ),
    _exercise(
      'dumbbell-press',
      'Dumbbell press',
      'dumbbell',
      {
        MuscleGroup.chest: 1,
        MuscleGroup.triceps: .5,
        MuscleGroup.shoulders: .5,
      },
      'Enter the weight of one dumbbell.',
      convention: LoadConvention.perDumbbell,
    ),
    _exercise(
      'overhead-press',
      'Overhead press',
      'barbell',
      {MuscleGroup.shoulders: 1, MuscleGroup.triceps: .5},
      'Enter total weight including the bar.',
    ),
    _exercise(
      'lateral-raise',
      'Lateral raise',
      'dumbbell',
      {MuscleGroup.shoulders: 1},
      'Enter the weight of one dumbbell.',
      convention: LoadConvention.perDumbbell,
    ),
    _exercise(
      'barbell-row',
      'Barbell row',
      'barbell',
      {
        MuscleGroup.upperBack: 1,
        MuscleGroup.lats: .75,
        MuscleGroup.biceps: .5,
        MuscleGroup.lowerBack: .25,
      },
      'Enter total weight including the bar.',
    ),
    _exercise(
      'cable-row',
      'Seated cable row',
      'cable',
      {MuscleGroup.upperBack: 1, MuscleGroup.lats: .75, MuscleGroup.biceps: .5},
      'Use the same machine when comparing loads.',
    ),
    _exercise(
      'lat-pulldown',
      'Lat pulldown',
      'cable',
      {MuscleGroup.lats: 1, MuscleGroup.biceps: .5, MuscleGroup.upperBack: .5},
      'Record the machine stack setting consistently.',
    ),
    _exercise(
      'pull-up',
      'Pull-up',
      'pullup-bar',
      {MuscleGroup.lats: 1, MuscleGroup.biceps: .5, MuscleGroup.upperBack: .5},
      'Load is optional added weight, not your body weight.',
      measurement: ExerciseMeasurement.bodyweightReps,
      convention: LoadConvention.addedBodyweight,
    ),
    _exercise(
      'assisted-pull-up',
      'Assisted pull-up',
      'machine',
      {MuscleGroup.lats: 1, MuscleGroup.biceps: .5},
      'Enter assistance. Less assistance means more resistance.',
      measurement: ExerciseMeasurement.assistedReps,
      convention: LoadConvention.assistance,
    ),
    _exercise('squat', 'Back squat', 'barbell', {
      MuscleGroup.quadriceps: 1,
      MuscleGroup.glutes: .75,
      MuscleGroup.lowerBack: .25,
    }, 'Enter total weight including the bar.'),
    _exercise('deadlift', 'Deadlift', 'barbell', {
      MuscleGroup.glutes: 1,
      MuscleGroup.hamstrings: .75,
      MuscleGroup.lowerBack: .75,
      MuscleGroup.upperBack: .25,
      MuscleGroup.forearms: .25,
    }, 'Enter total weight including the bar.'),
    _exercise(
      'romanian-deadlift',
      'Romanian deadlift',
      'barbell',
      {
        MuscleGroup.hamstrings: 1,
        MuscleGroup.glutes: .75,
        MuscleGroup.lowerBack: .5,
      },
      'Enter total weight including the bar.',
    ),
    _exercise(
      'leg-press',
      'Leg press',
      'machine',
      {MuscleGroup.quadriceps: 1, MuscleGroup.glutes: .5},
      'Record plate or stack load using the same machine convention.',
    ),
    _exercise('leg-curl', 'Leg curl', 'machine', {
      MuscleGroup.hamstrings: 1,
    }, 'Compare loads on the same machine.'),
    _exercise(
      'leg-extension',
      'Leg extension',
      'machine',
      {MuscleGroup.quadriceps: 1},
      'Compare loads on the same machine.',
    ),
    _exercise('calf-raise', 'Calf raise', 'machine', {
      MuscleGroup.calves: 1,
    }, 'Record machine load consistently.'),
    _exercise(
      'biceps-curl',
      'Biceps curl',
      'dumbbell',
      {MuscleGroup.biceps: 1, MuscleGroup.forearms: .25},
      'Enter the weight of one dumbbell.',
      convention: LoadConvention.perDumbbell,
    ),
    _exercise(
      'triceps-pushdown',
      'Triceps pushdown',
      'cable',
      {MuscleGroup.triceps: 1},
      'Compare loads using the same cable setup.',
    ),
    _exercise(
      'push-up',
      'Push-up',
      'bodyweight',
      {
        MuscleGroup.chest: 1,
        MuscleGroup.triceps: .5,
        MuscleGroup.shoulders: .5,
      },
      'Record completed repetitions.',
      measurement: ExerciseMeasurement.bodyweightReps,
      convention: LoadConvention.addedBodyweight,
    ),
    _exercise(
      'plank',
      'Plank',
      'bodyweight',
      {MuscleGroup.abs: 1},
      'Record hold duration in seconds.',
      measurement: ExerciseMeasurement.duration,
      convention: LoadConvention.none,
    ),
    _exercise('hip-thrust', 'Hip thrust', 'barbell', {
      MuscleGroup.glutes: 1,
      MuscleGroup.hamstrings: .25,
    }, 'Enter total weight including the bar.'),
    _exercise(
      'farmers-carry',
      'Farmer carry',
      'dumbbell',
      {
        MuscleGroup.forearms: 1,
        MuscleGroup.upperBack: .5,
        MuscleGroup.abs: .25,
      },
      'Record distance and the weight of one implement.',
      measurement: ExerciseMeasurement.distance,
      convention: LoadConvention.perDumbbell,
    ),
  ]);

  static TrainingExercise _exercise(
    String id,
    String name,
    String equipment,
    Map<MuscleGroup, double> muscles,
    String instructions, {
    ExerciseMeasurement measurement = ExerciseMeasurement.weightReps,
    LoadConvention convention = LoadConvention.total,
  }) => TrainingExercise(
    id: id,
    name: name,
    equipment: equipment,
    muscles: muscles,
    instructions: instructions,
    measurement: measurement,
    loadConvention: convention,
  );

  static TrainingExercise? exerciseById(String id) {
    for (final exercise in [...exercises, ...bundledExercises]) {
      if (exercise.id == id) return exercise;
    }
    return null;
  }

  static RoutineExercise _entry(String id) => RoutineExercise(
    id: 'starter-$id',
    exercise: exerciseById(id)!,
    sets: List.generate(
      3,
      (i) => TrainingSet(id: '$id-$i', targetRepsMin: 8, targetRepsMax: 12),
    ),
  );

  static final List<TrainingRoutine> routines = List.unmodifiable([
    TrainingRoutine(
      id: 'starter-upper',
      name: 'Upper body',
      exercises: [
        _entry('bench-press'),
        _entry('barbell-row'),
        _entry('overhead-press'),
        _entry('lat-pulldown'),
      ],
    ),
    TrainingRoutine(
      id: 'starter-lower',
      name: 'Lower body',
      exercises: [
        _entry('squat'),
        _entry('romanian-deadlift'),
        _entry('leg-curl'),
        _entry('calf-raise'),
      ],
    ),
    TrainingRoutine(
      id: 'starter-full',
      name: 'Full body',
      exercises: [
        _entry('squat'),
        _entry('bench-press'),
        _entry('barbell-row'),
      ],
    ),
  ]);
}
