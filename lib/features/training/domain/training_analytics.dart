import 'dart:math' as math;

import 'training_models.dart';

class MuscleContribution {
  final String sessionId;
  final String sessionName;
  final String exerciseId;
  final String exerciseName;
  final double coefficient;
  final double sets;
  final int reps;
  final double tonnageKg;
  final List<String> setSummaries;
  final DateTime lastTrainedAt;
  const MuscleContribution({
    required this.sessionId,
    required this.exerciseId,
    required this.exerciseName,
    required this.sets,
    required this.reps,
    required this.lastTrainedAt,
    this.sessionName = '',
    this.coefficient = 1.0,
    this.tonnageKg = 0,
    this.setSummaries = const [],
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

  /// Analytical hours until [recentLoad] decays below the low-load threshold
  /// (`2.0`) under exponential half-life `recentLoad × 0.5^(t / recoveryHours)`.
  double estimatedHoursToLowLoad({double recoveryHours = 48}) {
    if (recentLoad <= 2.0 || !recoveryHours.isFinite || recoveryHours <= 0) {
      return 0;
    }
    return recoveryHours * (math.log(recentLoad / 2.0) / math.ln2);
  }
}

class OneRmEstimates {
  final double epleyKg;
  final double? brzyckiKg;
  final double lombardiKg;
  const OneRmEstimates({
    required this.epleyKg,
    required this.brzyckiKg,
    required this.lombardiKg,
  });
}

class ExerciseRecord {
  final String exerciseId;
  final String exerciseName;
  final double? bestLoadKg;
  final int bestReps;
  final double? estimatedOneRepMaxKg;
  final double? brzyckiOneRepMaxKg;
  final double? lombardiOneRepMaxKg;
  final double? bestOneRmSetLoadKg;
  final int? bestOneRmSetReps;
  final double volumeKg;
  final int completedSets;
  final int sessionsCount;
  final DateTime? lastPerformedAt;
  const ExerciseRecord({
    required this.exerciseId,
    required this.exerciseName,
    this.bestLoadKg,
    this.bestReps = 0,
    this.estimatedOneRepMaxKg,
    this.brzyckiOneRepMaxKg,
    this.lombardiOneRepMaxKg,
    this.bestOneRmSetLoadKg,
    this.bestOneRmSetReps,
    this.volumeKg = 0,
    this.completedSets = 0,
    this.sessionsCount = 0,
    this.lastPerformedAt,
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

class PerformedExerciseBreakdown {
  final String exerciseId;
  final String exerciseName;
  final int workingSets;
  final int hardSets;
  final int totalReps;
  final double tonnageKg;
  final List<String> setPills;
  const PerformedExerciseBreakdown({
    required this.exerciseId,
    required this.exerciseName,
    required this.workingSets,
    required this.hardSets,
    required this.totalReps,
    required this.tonnageKg,
    required this.setPills,
  });
}

class PerformedSessionBreakdown {
  final String sessionId;
  final String sessionName;
  final DateTime startedAt;
  final double durationMinutes;
  final int workingSets;
  final int hardSets;
  final double tonnageKg;
  final double? densityKgPerMin;
  final List<PerformedExerciseBreakdown> exercises;
  const PerformedSessionBreakdown({
    required this.sessionId,
    required this.sessionName,
    required this.startedAt,
    required this.durationMinutes,
    required this.workingSets,
    required this.hardSets,
    required this.tonnageKg,
    required this.densityKgPerMin,
    required this.exercises,
  });
}

class TrainingWorkloadSummary {
  final int sessions7d;
  final int sessions28d;
  final int workingSets7d;
  final int hardSets7d;
  final int totalReps7d;
  final double tonnage7dKg;
  final double duration7dMinutes;
  final double? workDensity7dKgPerMin;
  final double acuteLoad7d;
  final double chronicWeeklyLoad28d;
  final double? acwr;
  final double pushSets7d;
  final double pullSets7d;
  final double upperSets7d;
  final double lowerSets7d;
  final double anteriorSets7d;
  final double posteriorSets7d;
  final List<PerformedSessionBreakdown> recentSessions;

  const TrainingWorkloadSummary({
    required this.sessions7d,
    required this.sessions28d,
    required this.workingSets7d,
    required this.hardSets7d,
    required this.totalReps7d,
    required this.tonnage7dKg,
    required this.duration7dMinutes,
    required this.workDensity7dKgPerMin,
    required this.acuteLoad7d,
    required this.chronicWeeklyLoad28d,
    required this.acwr,
    required this.pushSets7d,
    required this.pullSets7d,
    required this.upperSets7d,
    required this.lowerSets7d,
    required this.anteriorSets7d,
    required this.posteriorSets7d,
    required this.recentSessions,
  });
}

/// Model 1: weighted working sets, optionally adjusted by reported effort,
/// decay with a configurable half-life (48 hours by default). This is a
/// planning heuristic, not a physiological fatigue measurement. Reps remain
/// factual counts and do not multiply the fatigue score.
class TrainingAnalytics {
  static const recoveryModelVersion = 1;

  static const Set<MuscleGroup> _pushMuscles = {
    MuscleGroup.chest,
    MuscleGroup.shoulders,
    MuscleGroup.triceps,
    MuscleGroup.quadriceps,
  };

  static const Set<MuscleGroup> _pullMuscles = {
    MuscleGroup.upperBack,
    MuscleGroup.lats,
    MuscleGroup.biceps,
    MuscleGroup.forearms,
    MuscleGroup.hamstrings,
  };

  static const Set<MuscleGroup> _upperMuscles = {
    MuscleGroup.chest,
    MuscleGroup.shoulders,
    MuscleGroup.triceps,
    MuscleGroup.biceps,
    MuscleGroup.forearms,
    MuscleGroup.upperBack,
    MuscleGroup.lats,
    MuscleGroup.neck,
  };

  static const Set<MuscleGroup> _lowerMuscles = {
    MuscleGroup.glutes,
    MuscleGroup.quadriceps,
    MuscleGroup.hamstrings,
    MuscleGroup.calves,
    MuscleGroup.adductors,
  };

  static const Set<MuscleGroup> _anteriorMuscles = {
    MuscleGroup.chest,
    MuscleGroup.shoulders,
    MuscleGroup.biceps,
    MuscleGroup.abs,
    MuscleGroup.quadriceps,
    MuscleGroup.adductors,
  };

  static const Set<MuscleGroup> _posteriorMuscles = {
    MuscleGroup.upperBack,
    MuscleGroup.lats,
    MuscleGroup.lowerBack,
    MuscleGroup.triceps,
    MuscleGroup.glutes,
    MuscleGroup.hamstrings,
    MuscleGroup.calves,
  };

  /// Multi-formula 1-Rep-Max estimation for submaximal sets (1–12 reps):
  /// - Epley (1985):    load × (1 + reps / 30)
  /// - Brzycki (1993):  load × 36 / (37 − reps)
  /// - Lombardi (1989): load × reps^0.10
  static OneRmEstimates? oneRepMaxEstimates(double loadKg, int reps) {
    if (!loadKg.isFinite || loadKg <= 0 || reps <= 0 || reps > 12) return null;
    if (reps == 1) {
      return OneRmEstimates(
        epleyKg: loadKg,
        brzyckiKg: loadKg,
        lombardiKg: loadKg,
      );
    }
    final epley = loadKg * (1 + reps / 30.0);
    final brzycki = reps < 37 ? loadKg * (36.0 / (37.0 - reps)) : null;
    final lombardi = loadKg * math.pow(reps, 0.10).toDouble();
    return OneRmEstimates(
      epleyKg: epley,
      brzyckiKg: brzycki,
      lombardiKg: lombardi,
    );
  }

  static double _effortFactor(TrainingSet set) => set.repsInReserve != null
      ? (1 - set.repsInReserve! * .1).clamp(.5, 1.0)
      : set.rpe != null
      ? (set.rpe! / 10).clamp(.5, 1.0)
      : 1.0;

  static bool isHardSet(TrainingSet set) {
    if (!set.isWorking) return false;
    if (set.type == TrainingSetType.failure ||
        set.type == TrainingSetType.drop) {
      return true;
    }
    if (set.repsInReserve != null) return set.repsInReserve! <= 3;
    if (set.rpe != null) return set.rpe! >= 7;
    return false;
  }

  static double _setTonnageKg(TrainingSet set, TrainingExercise exercise) {
    if (exercise.loadConvention == LoadConvention.assistance) return 0;
    final load = set.loadKg;
    final reps = set.reps;
    if (load == null || reps == null || load <= 0 || reps <= 0) return 0;
    final sideMult =
        exercise.loadConvention == LoadConvention.perDumbbell &&
            set.side == TrainingSide.both
        ? 2.0
        : 1.0;
    return load * reps * sideMult;
  }

  static String formatSetSummary(
    TrainingSet set,
    TrainingExercise exercise, {
    bool useLb = false,
  }) {
    final mult = useLb ? 2.2046226218 : 1.0;
    final unit = useLb ? 'lb' : 'kg';
    String fmt(num n) =>
        n == n.roundToDouble() ? '${n.toInt()}' : n.toStringAsFixed(1);
    final parts = <String>[];
    if (set.loadKg != null) {
      parts.add('${fmt(set.loadKg! * mult)} $unit');
    }
    if (set.reps != null) {
      parts.add(parts.isEmpty ? '${set.reps} reps' : '× ${set.reps}');
    }
    if (set.durationSeconds != null && set.durationSeconds! > 0) {
      parts.add('${fmt(set.durationSeconds!)}s');
    }
    if (set.distanceMeters != null && set.distanceMeters! > 0) {
      parts.add('${fmt(set.distanceMeters!)}m');
    }
    if (set.repsInReserve != null) {
      parts.add('@RIR ${fmt(set.repsInReserve!)}');
    } else if (set.rpe != null) {
      parts.add('@RPE ${fmt(set.rpe!)}');
    }
    return parts.join(' ');
  }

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
        final sets = exercise.sets
            .where(
              (s) => s.isWorking && s.validFor(exercise.exercise.measurement),
            )
            .toList();
        for (final muscle in exercise.exercise.muscles.entries) {
          if (!muscle.value.isFinite || muscle.value <= 0) continue;
          var count = 0.0;
          var repCount = 0;
          var tonnage = 0.0;
          final summaries = <String>[];
          DateTime? lastSet;
          final coefficient = muscle.value.clamp(0.0, 1.0);
          for (final set in sets) {
            final at = set.completedAt ?? session.endedAt ?? session.startedAt;
            if (at.isAfter(now) || at.isBefore(cutoff)) continue;
            count += coefficient;
            repCount += set.reps ?? 0;
            tonnage += _setTonnageKg(set, exercise.exercise) * coefficient;
            final summary = formatSetSummary(set, exercise.exercise);
            if (summary.isNotEmpty) summaries.add(summary);
            if (lastSet == null || at.isAfter(lastSet)) lastSet = at;
            final effort = _effortFactor(set);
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
                  sessionName: session.name,
                  exerciseId: exercise.exercise.id,
                  exerciseName: exercise.exercise.name,
                  coefficient: coefficient,
                  sets: count,
                  reps: repCount,
                  tonnageKg: tonnage,
                  setSummaries: summaries,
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

  /// Computes 7-day & 28-day training volume, Acute:Chronic Workload Ratio
  /// (ACWR), work density (kg/min), hard-set intensity, anatomical movement
  /// balance, and a session-by-session exercise breakdown.
  static TrainingWorkloadSummary workloadSummary(
    Iterable<TrainingSession> sessions, {
    required DateTime now,
    bool useLbForPills = false,
    int maxRecentSessions = 8,
  }) {
    final cutoff7d = now.subtract(const Duration(days: 7));
    final cutoff28d = now.subtract(const Duration(days: 28));

    final completed =
        sessions
            .where(
              (s) =>
                  s.status == TrainingSessionStatus.completed &&
                  !(s.endedAt ?? s.startedAt).isAfter(now),
            )
            .toList()
          ..sort((a, b) => b.startedAt.compareTo(a.startedAt));

    var sessions7d = 0;
    var sessions28d = 0;
    var workingSets7d = 0;
    var hardSets7d = 0;
    var totalReps7d = 0;
    var tonnage7dKg = 0.0;
    var duration7dMin = 0.0;
    var acuteLoad7d = 0.0;
    var totalLoad28d = 0.0;

    var pushSets = 0.0;
    var pullSets = 0.0;
    var upperSets = 0.0;
    var lowerSets = 0.0;
    var anteriorSets = 0.0;
    var posteriorSets = 0.0;

    final recentBreakdowns = <PerformedSessionBreakdown>[];

    for (final session in completed) {
      final sessionTime = session.endedAt ?? session.startedAt;
      final in28d = !sessionTime.isBefore(cutoff28d);
      final in7d = !sessionTime.isBefore(cutoff7d);

      if (in28d) sessions28d++;
      if (in7d) {
        sessions7d++;
        duration7dMin += session.durationAt(sessionTime) / 60.0;
      }

      var sessionWorkingSets = 0;
      var sessionHardSets = 0;
      var sessionTonnageKg = 0.0;
      final exerciseBreakdowns = <PerformedExerciseBreakdown>[];

      for (final ex in session.exercises) {
        final def = ex.exercise;
        final validWorking = ex.sets
            .where((s) => s.isWorking && s.validFor(def.measurement))
            .toList();
        if (validWorking.isEmpty) continue;

        var exWorking = 0;
        var exHard = 0;
        var exReps = 0;
        var exTonnage = 0.0;
        final pills = <String>[];

        for (final set in validWorking) {
          exWorking++;
          final hard = isHardSet(set);
          if (hard) exHard++;
          exReps += set.reps ?? 0;
          final setTon = _setTonnageKg(set, def);
          exTonnage += setTon;
          final effort = _effortFactor(set);

          if (in28d) totalLoad28d += effort;
          if (in7d) {
            acuteLoad7d += effort;
            workingSets7d++;
            if (hard) hardSets7d++;
            totalReps7d += set.reps ?? 0;
            tonnage7dKg += setTon;

            for (final m in def.muscles.entries) {
              if (!m.value.isFinite || m.value <= 0) continue;
              final c = m.value.clamp(0.0, 1.0);
              if (_pushMuscles.contains(m.key)) pushSets += c;
              if (_pullMuscles.contains(m.key)) pullSets += c;
              if (_upperMuscles.contains(m.key)) upperSets += c;
              if (_lowerMuscles.contains(m.key)) lowerSets += c;
              if (_anteriorMuscles.contains(m.key)) anteriorSets += c;
              if (_posteriorMuscles.contains(m.key)) posteriorSets += c;
            }
          }

          final summary = formatSetSummary(set, def, useLb: useLbForPills);
          if (summary.isNotEmpty) pills.add(summary);
        }

        sessionWorkingSets += exWorking;
        sessionHardSets += exHard;
        sessionTonnageKg += exTonnage;
        exerciseBreakdowns.add(
          PerformedExerciseBreakdown(
            exerciseId: def.id,
            exerciseName: def.name,
            workingSets: exWorking,
            hardSets: exHard,
            totalReps: exReps,
            tonnageKg: exTonnage,
            setPills: pills,
          ),
        );
      }

      if (recentBreakdowns.length < maxRecentSessions &&
          exerciseBreakdowns.isNotEmpty) {
        final durMin = session.durationAt(sessionTime) / 60.0;
        recentBreakdowns.add(
          PerformedSessionBreakdown(
            sessionId: session.id,
            sessionName: session.name,
            startedAt: session.startedAt,
            durationMinutes: durMin,
            workingSets: sessionWorkingSets,
            hardSets: sessionHardSets,
            tonnageKg: sessionTonnageKg,
            densityKgPerMin: durMin >= 1 && sessionTonnageKg > 0
                ? sessionTonnageKg / durMin
                : null,
            exercises: exerciseBreakdowns,
          ),
        );
      }
    }

    final chronicWeekly = totalLoad28d / 4.0;
    final acwr = chronicWeekly > 0 ? acuteLoad7d / chronicWeekly : null;
    final density7d = duration7dMin >= 1 && tonnage7dKg > 0
        ? tonnage7dKg / duration7dMin
        : null;

    return TrainingWorkloadSummary(
      sessions7d: sessions7d,
      sessions28d: sessions28d,
      workingSets7d: workingSets7d,
      hardSets7d: hardSets7d,
      totalReps7d: totalReps7d,
      tonnage7dKg: tonnage7dKg,
      duration7dMinutes: duration7dMin,
      workDensity7dKgPerMin: density7d,
      acuteLoad7d: acuteLoad7d,
      chronicWeeklyLoad28d: chronicWeekly,
      acwr: acwr,
      pushSets7d: pushSets,
      pullSets7d: pullSets,
      upperSets7d: upperSets,
      lowerSets7d: lowerSets,
      anteriorSets7d: anteriorSets,
      posteriorSets7d: posteriorSets,
      recentSessions: recentBreakdowns,
    );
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
        double? bestBrzycki = before?.brzyckiOneRepMaxKg;
        double? bestLombardi = before?.lombardiOneRepMaxKg;
        double? bestSetLoad = before?.bestOneRmSetLoadKg;
        int? bestSetReps = before?.bestOneRmSetReps;
        var volume = before?.volumeKg ?? 0;
        var count = before?.completedSets ?? 0;
        var sessionsCount = before?.sessionsCount ?? 0;
        DateTime? lastAt = before?.lastPerformedAt;
        var hadValidSetInSession = false;

        for (final set in exercise.sets.where(
          (s) => s.isWorking && s.validFor(definition.measurement),
        )) {
          hadValidSetInSession = true;
          count++;
          final at = set.completedAt ?? session.endedAt ?? session.startedAt;
          if (lastAt == null || at.isAfter(lastAt)) lastAt = at;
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
                final estimates = oneRepMaxEstimates(load, set.reps!);
                if (estimates != null &&
                    (bestMax == null || estimates.epleyKg > bestMax)) {
                  bestMax = estimates.epleyKg;
                  bestBrzycki = estimates.brzyckiKg;
                  bestLombardi = estimates.lombardiKg;
                  bestSetLoad = load;
                  bestSetReps = set.reps!;
                }
              }
            }
          }
        }
        if (hadValidSetInSession) sessionsCount++;
        if (count > 0) {
          result[definition.id] = ExerciseRecord(
            exerciseId: definition.id,
            exerciseName: definition.name,
            bestLoadKg: bestLoad,
            bestReps: bestReps,
            estimatedOneRepMaxKg: bestMax,
            brzyckiOneRepMaxKg: bestBrzycki,
            lombardiOneRepMaxKg: bestLombardi,
            bestOneRmSetLoadKg: bestSetLoad,
            bestOneRmSetReps: bestSetReps,
            volumeKg: volume,
            completedSets: count,
            sessionsCount: sessionsCount,
            lastPerformedAt: lastAt,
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
