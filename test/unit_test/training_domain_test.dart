import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/training/domain/training_analytics.dart';
import 'package:opennutritracker/features/training/domain/training_catalog.dart';
import 'package:opennutritracker/features/training/domain/training_models.dart';

void main() {
  final now = DateTime.utc(2026, 10, 24, 12);
  final bench = TrainingCatalog.exerciseById('bench-press')!;
  TrainingSet set(
    String id, {
    double load = 50,
    int reps = 10,
    TrainingSetType type = TrainingSetType.working,
    TrainingSetStatus status = TrainingSetStatus.completed,
    DateTime? at,
    double? rir,
  }) => TrainingSet(
    id: id,
    loadKg: load,
    reps: reps,
    targetRepsMin: 8,
    targetRepsMax: 10,
    status: status,
    type: type,
    completedAt: at ?? now,
    repsInReserve: rir,
  );
  TrainingSession session(
    List<TrainingSet> sets, {
    TrainingExercise? exercise,
    String id = 'session',
    TrainingSessionStatus status = TrainingSessionStatus.completed,
  }) => TrainingSession(
    id: id,
    startedAt: now.subtract(const Duration(hours: 1)),
    endedAt: now,
    status: status,
    exercises: [
      SessionExercise(id: 'performed', exercise: exercise ?? bench, sets: sets),
    ],
  );

  test('session JSON round trip preserves zero, null, snapshots and links', () {
    final original = session([set('zero', reps: 0), TrainingSet(id: 'pending')])
        .copyWith(
          logicalDay: DateTime.utc(2026, 10, 24),
          timezoneOffsetMinutes: -240,
          healthLinks: [
            HealthWorkoutLink(
              platform: 'apple',
              externalId: 'health-1',
              reportedKcal: 200,
            ),
          ],
          reportedKcal: 200,
          creditedKcal: 0,
        );
    final decoded = TrainingSession.fromJson(
      trainingJsonMap(jsonDecode(jsonEncode(original.toJson()))),
    );
    expect(decoded.toJson(), original.toJson());
    expect(decoded.exercises.first.sets.first.reps, 0);
    expect(decoded.exercises.first.sets.last.reps, isNull);
    expect(decoded.healthLinks.single.externalId, 'health-1');
    expect(
      () => decoded.exercises.add(decoded.exercises.first),
      throwsUnsupportedError,
    );
    expect(
      () => decoded.exercises.first.exercise.muscles.clear(),
      throwsUnsupportedError,
    );
  });

  test('future document versions are rejected', () {
    expect(
      () => TrainingSession.fromJson({
        ...session([]).toJson(),
        'schemaVersion': 2,
      }),
      throwsFormatException,
    );
  });

  test('all document types round trip', () {
    final routine = TrainingCatalog.routines.first;
    expect(
      TrainingRoutine.fromJson(routine.toJson()).toJson(),
      routine.toJson(),
    );
    final program = TrainingProgram(
      id: 'p',
      name: 'Upper lower',
      days: [ProgramDay(id: 'd', name: 'Upper', routineId: routine.id)],
    );
    expect(
      TrainingProgram.fromJson(program.toJson()).toJson(),
      program.toJson(),
    );
    final scheduled = ScheduledWorkout(
      id: 'schedule',
      date: now,
      routineId: routine.id,
    );
    expect(
      ScheduledWorkout.fromJson(scheduled.toJson()).toJson(),
      scheduled.toJson(),
    );
    final preferences = TrainingPreferences(weightUnit: TrainingWeightUnit.lb);
    expect(
      TrainingPreferences.fromJson(preferences.toJson()).toJson(),
      preferences.toJson(),
    );
  });

  test('routine snapshots start with fresh pending IDs and retain targets', () {
    var index = 0;
    final routine = TrainingRoutine(
      id: 'routine',
      name: 'Bench',
      exercises: [
        RoutineExercise(id: 're', exercise: bench, sets: [set('old')]),
      ],
    );
    final started = TrainingSession.fromRoutine(
      id: 'new',
      routine: routine,
      startedAt: now,
      newId: () => 'id-${index++}',
    );
    expect(
      started.exercises.single.sets.single.status,
      TrainingSetStatus.pending,
    );
    expect(started.exercises.single.sets.single.loadKg, isNull);
    expect(started.exercises.single.sets.single.targetLoadKg, 50);
    expect(started.exercises.single.sets.single.targetRepsMax, 10);
    expect(started.exercises.single.sets.single.completedAt, isNull);
    expect(started.routineRevision, 1);
    expect(identical(started.exercises.single.exercise, bench), isFalse);
  });

  test('pause time and ongoing pause are excluded from duration', () {
    final paused = TrainingSession(
      id: 'paused',
      startedAt: now,
      status: TrainingSessionStatus.paused,
      pausedAt: now.add(const Duration(minutes: 10)),
      pausedSeconds: 60,
    );
    expect(paused.durationAt(now.add(const Duration(hours: 1))), 540);
    final resumed = paused.copyWith(
      clearPausedAt: true,
      status: TrainingSessionStatus.inProgress,
      pausedSeconds: 120,
    );
    expect(resumed.durationAt(now.add(const Duration(minutes: 12))), 600);
  });

  test('muscle load excludes warmups, skipped, cancelled and future sets', () {
    final loads = TrainingAnalytics.muscleLoads([
      session([
        set('working'),
        set('warmup', type: TrainingSetType.warmup),
        set('skip', status: TrainingSetStatus.skipped),
        set('future', at: now.add(const Duration(hours: 1))),
      ]),
      session(
        [set('cancelled')],
        id: 'cancelled',
        status: TrainingSessionStatus.cancelled,
      ),
    ], now: now);
    expect(loads[MuscleGroup.chest]!.workingSets, 1);
    expect(loads[MuscleGroup.chest]!.reps, 10);
    expect(loads[MuscleGroup.triceps]!.workingSets, .5);
    expect(loads[MuscleGroup.chest]!.limitedInputs, isTrue);
    expect(loads[MuscleGroup.calves]!.recentLoad, 0);
  });

  test(
    'recovery halves after configured half life without changing volume',
    () {
      final workout = session([set('set')]);
      final before = TrainingAnalytics.muscleLoads([workout], now: now);
      final after = TrainingAnalytics.muscleLoads([
        workout,
      ], now: now.add(const Duration(hours: 48)));
      expect(
        after[MuscleGroup.chest]!.recentLoad,
        closeTo(before[MuscleGroup.chest]!.recentLoad / 2, .00001),
      );
      expect(after[MuscleGroup.chest]!.workingSets, 1);
    },
  );

  test('effort adjusts estimate without altering factual sets or reps', () {
    final high = TrainingAnalytics.muscleLoads([
      session([set('a', rir: 0)]),
    ], now: now);
    final low = TrainingAnalytics.muscleLoads([
      session([set('a', rir: 5)]),
    ], now: now);
    expect(
      low[MuscleGroup.chest]!.recentLoad,
      high[MuscleGroup.chest]!.recentLoad / 2,
    );
    expect(
      low[MuscleGroup.chest]!.workingSets,
      high[MuscleGroup.chest]!.workingSets,
    );
    expect(low[MuscleGroup.chest]!.limitedInputs, isFalse);
  });

  test(
    'invalid effort, invalid load and missing measurements are rejected',
    () {
      expect(
        set(
          'bad',
        ).copyWith(loadKg: double.nan).validFor(ExerciseMeasurement.weightReps),
        isFalse,
      );
      expect(
        set('bad').copyWith(rpe: 11).validFor(ExerciseMeasurement.weightReps),
        isFalse,
      );
      expect(
        TrainingSet(id: 'empty').validFor(ExerciseMeasurement.weightReps),
        isFalse,
      );
      expect(
        set('zero', reps: 0).validFor(ExerciseMeasurement.weightReps),
        isTrue,
      );
      expect(
        () => TrainingAnalytics.muscleLoads([], now: now, recoveryHours: 0),
        throwsArgumentError,
      );
    },
  );

  test(
    'records exclude assisted estimates, warmups and uncompleted sessions',
    () {
      final records = TrainingAnalytics.records([
        session([
          set('a'),
          set('warm', load: 100, type: TrainingSetType.warmup),
        ]),
        session(
          [set('a', load: 200)],
          id: 'active',
          status: TrainingSessionStatus.inProgress,
        ),
        session(
          [set('assisted', load: 20)],
          id: 'assist',
          exercise: TrainingCatalog.exerciseById('assisted-pull-up'),
        ),
      ]);
      expect(records[bench.id]!.bestLoadKg, 50);
      expect(records[bench.id]!.volumeKg, 500);
      expect(records[bench.id]!.estimatedOneRepMaxKg, closeTo(66.6667, .001));
      expect(records['assisted-pull-up']!.estimatedOneRepMaxKg, isNull);
      expect(records['assisted-pull-up']!.volumeKg, 0);
    },
  );

  test('per dumbbell volume counts both weights and avoids barbell 1RM', () {
    final records = TrainingAnalytics.records([
      session([
        set('a', load: 20),
      ], exercise: TrainingCatalog.exerciseById('dumbbell-press')),
    ]);
    expect(records['dumbbell-press']!.volumeKg, 400);
    expect(records['dumbbell-press']!.estimatedOneRepMaxKg, isNull);
  });

  test('progression requires every working target and reverses assistance', () {
    final complete = session([set('a'), set('b')]).exercises.single;
    expect(TrainingAnalytics.suggestNextLoad(complete).loadKg, 52.5);
    final missed = complete.copyWith(sets: [set('a'), set('b', reps: 8)]);
    expect(TrainingAnalytics.suggestNextLoad(missed).increase, isFalse);
    final skipped = complete.copyWith(
      sets: [
        set('a'),
        set('b', status: TrainingSetStatus.skipped),
      ],
    );
    expect(TrainingAnalytics.suggestNextLoad(skipped).increase, isFalse);
    final assisted = complete.copyWith(
      exercise: TrainingCatalog.exerciseById('assisted-pull-up'),
    );
    expect(TrainingAnalytics.suggestNextLoad(assisted).loadKg, 47.5);
  });

  test('previous exercise ignores unfinished sessions and exclusion', () {
    final finished = session([set('a')]);
    final active = session(
      [set('b')],
      id: 'active',
      status: TrainingSessionStatus.inProgress,
    );
    expect(
      TrainingAnalytics.previousExercise([
        finished,
        active,
      ], bench.id)!.sets.single.id,
      'a',
    );
    expect(
      TrainingAnalytics.previousExercise(
        [finished],
        bench.id,
        excludingSessionId: finished.id,
      ),
      isNull,
    );
  });
}
