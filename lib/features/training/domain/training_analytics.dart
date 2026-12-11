import 'dart:math' as math;

import 'training_models.dart';

class MuscleContribution {
  final String sessionId;
  final String exerciseId;
  final String exerciseName;
  final double sets;
  final int reps;
  final DateTime lastTrainedAt;
  const MuscleContribution({
    required this.sessionId,
    required this.exerciseId,
    required this.exerciseName,
    required this.sets,
    required this.reps,
    required this.lastTrainedAt,
  });
}

class MuscleLoad {
  final MuscleGroup muscle;
  final double workingSets;
  final int reps;
  final double recentLoad;
  final DateTime? lastTrainedAt;
  final List<MuscleContribution> contributions;
  final bool limitedInputs;
  MuscleLoad({
    required this.muscle,
    this.workingSets = 0,
    this.reps = 0,
    this.recentLoad = 0,
    this.lastTrainedAt,
    List<MuscleContribution> contributions = const [],
    this.limitedInputs = false,
  }) : contributions = List.unmodifiable(contributions);
  int get level => recentLoad < 2 ? 0 : (recentLoad < 6 ? 1 : 2);
}

class ExerciseRecord {
  final String exerciseId;
  final String exerciseName;
  final double? bestLoadKg;
  final int bestReps;
  final double? estimatedOneRepMaxKg;
  final double volumeKg;
  final int completedSets;
  const ExerciseRecord({
    required this.exerciseId,
    required this.exerciseName,
    this.bestLoadKg,
    this.bestReps = 0,
    this.estimatedOneRepMaxKg,
    this.volumeKg = 0,
    this.completedSets = 0,
  });
}

class ProgressionSuggestion {
  final double? loadKg;
  final bool increase;
  final String reason;
  const ProgressionSuggestion({
    this.loadKg,
    required this.increase,
    required this.reason,
  });
}

/// Model 1: weighted working sets, optionally adjusted by reported effort,
/// decay with a configurable half-life (48 hours by default). This is a
/// planning heuristic, not a physiological fatigue measurement. Reps remain
/// factual counts and do not multiply the fatigue score.
class TrainingAnalytics {
  static const recoveryModelVersion = 1;

  static Map<MuscleGroup, MuscleLoad> muscleLoads(
    Iterable<TrainingSession> sessions, {
    required DateTime now,
    Duration window = const Duration(days: 7),
    double recoveryHours = 48,
  }) {
    if (!recoveryHours.isFinite || recoveryHours <= 0) {
      throw ArgumentError.value(recoveryHours, 'recoveryHours');
    }
    final contributions = <MuscleGroup, List<MuscleContribution>>{};
    final totals = <MuscleGroup, double>{};
    final recent = <MuscleGroup, double>{};
    final reps = <MuscleGroup, int>{};
    final last = <MuscleGroup, DateTime>{};
    final limited = <MuscleGroup>{};
    final cutoff = now.subtract(window);
    for (final session in sessions) {
      if (session.status == TrainingSessionStatus.cancelled) continue;
      for (final exercise in session.exercises) {
        final sets = exercise.sets.where(
          (s) => s.isWorking && s.validFor(exercise.exercise.measurement),
        );
        for (final muscle in exercise.exercise.muscles.entries) {
          if (!muscle.value.isFinite || muscle.value <= 0) continue;
          var count = 0.0;
          var repCount = 0;
          DateTime? lastSet;
          for (final set in sets) {
            final at = set.completedAt ?? session.endedAt ?? session.startedAt;
            if (at.isAfter(now) || at.isBefore(cutoff)) continue;
            final coefficient = muscle.value.clamp(0.0, 1.0);
            count += coefficient;
            repCount += set.reps ?? 0;
            if (lastSet == null || at.isAfter(lastSet)) lastSet = at;
            final effort = set.repsInReserve != null
                ? (1 - set.repsInReserve! * .1).clamp(.5, 1.0)
                : set.rpe != null
                ? (set.rpe! / 10).clamp(.5, 1.0)
                : 1.0;
            if (set.repsInReserve == null && set.rpe == null) {
              limited.add(muscle.key);
            }
            final ageHours = now.difference(at).inMilliseconds / 3600000;
            recent.update(
              muscle.key,
              (v) =>
                  v +
                  coefficient * effort * math.pow(.5, ageHours / recoveryHours),
              ifAbsent: () =>
                  coefficient * effort * math.pow(.5, ageHours / recoveryHours),
            );
          }
          if (lastSet == null) continue;
          totals.update(muscle.key, (v) => v + count, ifAbsent: () => count);
          reps.update(
            muscle.key,
            (v) => v + repCount,
            ifAbsent: () => repCount,
          );
          if (last[muscle.key] == null || lastSet.isAfter(last[muscle.key]!)) {
            last[muscle.key] = lastSet;
          }
          contributions
              .putIfAbsent(muscle.key, () => [])
              .add(
                MuscleContribution(
                  sessionId: session.id,
                  exerciseId: exercise.exercise.id,
                  exerciseName: exercise.exercise.name,
                  sets: count,
                  reps: repCount,
                  lastTrainedAt: lastSet,
                ),
              );
        }
      }
    }
    return Map.unmodifiable({
      for (final muscle in MuscleGroup.values)
        muscle: MuscleLoad(
          muscle: muscle,
          workingSets: totals[muscle] ?? 0,
          reps: reps[muscle] ?? 0,
          recentLoad: recent[muscle] ?? 0,
          lastTrainedAt: last[muscle],
          contributions: contributions[muscle] ?? [],
          limitedInputs: limited.contains(muscle),
        ),
    });
  }

  static Map<String, SessionExercise> previousExercises(
    Iterable<TrainingSession> sessions, {
    String? excludingSessionId,
  }) {
    final sorted =
        sessions
            .where(
              (s) =>
                  s.status == TrainingSessionStatus.completed &&
                  s.id != excludingSessionId,
            )
            .toList()
          ..sort((a, b) => b.startedAt.compareTo(a.startedAt));
    final result = <String, SessionExercise>{};
    for (final session in sorted) {
      for (final exercise in session.exercises.reversed) {
        if (result.containsKey(exercise.exercise.id)) continue;
        if (exercise.sets.any(
          (s) => s.isWorking && s.validFor(exercise.exercise.measurement),
        )) {
          result[exercise.exercise.id] = exercise;
        }
      }
    }
    return result;
  }

  static SessionExercise? previousExercise(
    Iterable<TrainingSession> sessions,
    String exerciseId, {
    String? excludingSessionId,
  }) {
    final sorted =
        sessions
            .where(
              (s) =>
                  s.status == TrainingSessionStatus.completed &&
                  s.id != excludingSessionId,
            )
            .toList()
          ..sort((a, b) => b.startedAt.compareTo(a.startedAt));
    for (final session in sorted) {
      for (final exercise in session.exercises.reversed) {
        if (exercise.exercise.id == exerciseId &&
            exercise.sets.any(
              (s) => s.isWorking && s.validFor(exercise.exercise.measurement),
            )) {
          return exercise;
        }
      }
    }
    return null;
  }

  static Map<String, ExerciseRecord> records(
    Iterable<TrainingSession> sessions,
  ) {
    final result = <String, ExerciseRecord>{};
    for (final session in sessions) {
      if (session.status != TrainingSessionStatus.completed) continue;
      for (final exercise in session.exercises) {
        final definition = exercise.exercise;
        final before = result[definition.id];
        double? bestLoad = before?.bestLoadKg;
        var bestReps = before?.bestReps ?? 0;
        double? bestMax = before?.estimatedOneRepMaxKg;
        var volume = before?.volumeKg ?? 0;
        var count = before?.completedSets ?? 0;
        for (final set in exercise.sets.where(
          (s) => s.isWorking && s.validFor(definition.measurement),
        )) {
          count++;
          bestReps = math.max(bestReps, set.reps ?? 0);
          final load = set.loadKg;
          final weighted =
              definition.measurement == ExerciseMeasurement.weightReps;
          if (load != null) {
            final assisted =
                definition.loadConvention == LoadConvention.assistance;
            bestLoad = bestLoad == null
                ? load
                : assisted
                ? math.min(bestLoad, load)
                : math.max(bestLoad, load);
            if (weighted && (set.reps ?? 0) > 0) {
              final multiplier =
                  definition.loadConvention == LoadConvention.perDumbbell
                  ? 2
                  : 1;
              volume += load * set.reps! * multiplier;
              if (set.reps! <= 10 &&
                  load > 0 &&
                  definition.loadConvention == LoadConvention.total) {
                final estimate = load * (1 + set.reps! / 30);
                bestMax = bestMax == null
                    ? estimate
                    : math.max(bestMax, estimate);
              }
            }
          }
        }
        if (count > 0) {
          result[definition.id] = ExerciseRecord(
            exerciseId: definition.id,
            exerciseName: definition.name,
            bestLoadKg: bestLoad,
            bestReps: bestReps,
            estimatedOneRepMaxKg: bestMax,
            volumeKg: volume,
            completedSets: count,
          );
        }
      }
    }
    return Map.unmodifiable(result);
  }

  static ProgressionSuggestion suggestNextLoad(
    SessionExercise exercise, {
    double incrementKg = 2.5,
  }) {
    if (!incrementKg.isFinite || incrementKg <= 0) {
      throw ArgumentError.value(incrementKg, 'incrementKg');
    }
    final working = exercise.sets
        .where((s) => s.type != TrainingSetType.warmup)
        .toList();
    if (working.isEmpty ||
        exercise.exercise.measurement != ExerciseMeasurement.weightReps &&
            exercise.exercise.measurement != ExerciseMeasurement.assistedReps) {
      return const ProgressionSuggestion(
        increase: false,
        reason: 'No supported load prescription',
      );
    }
    final load = working.first.loadKg;
    final ready =
        load != null &&
        working.every(
          (s) =>
              s.status == TrainingSetStatus.completed &&
              s.validFor(exercise.exercise.measurement) &&
              s.loadKg == load &&
              s.targetRepsMax != null &&
              (s.reps ?? -1) >= s.targetRepsMax!,
        );
    if (!ready) {
      return ProgressionSuggestion(
        loadKg: load,
        increase: false,
        reason: 'Complete every working set at the top of its target range',
      );
    }
    final assistance =
        exercise.exercise.loadConvention == LoadConvention.assistance;
    return ProgressionSuggestion(
      loadKg: assistance
          ? math.max(0.0, load - incrementKg)
          : load + incrementKg,
      increase: true,
      reason: assistance
          ? 'Reduce assistance by the configured increment'
          : 'Increase load by the configured increment',
    );
  }
}
