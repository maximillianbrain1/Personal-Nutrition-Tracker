import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/calories_profile_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_gender_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_pal_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_weight_goal_entity.dart';
import 'package:opennutritracker/core/utils/calc/body_health_calc.dart';
import 'package:opennutritracker/features/training/domain/training_analytics.dart';
import 'package:opennutritracker/features/training/domain/training_catalog.dart';
import 'package:opennutritracker/features/training/domain/training_models.dart';

void main() {
  group('BodyHealthCalc', () {
    final user = UserEntity(
      birthday: DateTime(DateTime.now().year - 30, 1, 1),
      heightCM: 180,
      weightKG: 80,
      gender: UserGenderEntity.male,
      goal: UserWeightGoalEntity.maintainWeight,
      pal: UserPALEntity.active,
    );

    test(
      'computes Mifflin-St Jeor BMR, Ponderal Index, FFMI, WHtR and WHR',
      () {
        final snap = BodyHealthCalc.compute(
          user,
          bodyFatPct: 15.0,
          waistCm: 81.0,
          hipsCm: 96.0,
        );

        // Mifflin-St Jeor male: 10*80 + 6.25*180 - 5*age + 5
        final expectedBmr = 800 + 1125 - 5 * user.age + 5;
        expect(snap.bmrKcal, closeTo(expectedBmr, 0.01));
        expect(snap.usesMeasuredBodyFat, isTrue);
        expect(snap.fatMassKg, closeTo(12.0, 0.01));
        expect(snap.measuredLeanMassKg, closeTo(68.0, 0.01));
        // At 1.80m, raw FFMI == normalized FFMI == 68 / 3.24 = 20.9876
        expect(snap.ffmi, closeTo(68.0 / 3.24, 0.01));
        expect(snap.normalizedFfmi, closeTo(68.0 / 3.24, 0.01));
        // Ponderal index: 80 / 1.8^3 = 80 / 5.832 = 13.717
        expect(snap.ponderalIndex, closeTo(80.0 / 5.832, 0.01));
        // WHtR: 81 / 180 = 0.45 -> optimal
        expect(snap.waistToHeightRatio, closeTo(0.45, 0.001));
        expect(snap.waistToHeightBand, WaistToHeightBand.optimal);
        // WHR: 81 / 96 = 0.84375 -> lowRisk for male (<0.90)
        expect(snap.waistToHipRatio, closeTo(0.84375, 0.001));
        expect(snap.waistToHipBand, WaistToHipBand.lowRisk);

        final breakdowns = BodyHealthCalc.formulaBreakdowns(user, snap);
        expect(breakdowns.length, greaterThanOrEqualTo(7));
      },
    );

    test(
      'falls back to Boer LBM and leaves tape ratios null when unlogged',
      () {
        final nonBinary = UserEntity(
          birthday: DateTime(DateTime.now().year - 28, 6, 1),
          heightCM: 170,
          weightKG: 68,
          gender: UserGenderEntity.nonBinary,
          caloriesProfile: CaloriesProfileEntity.averaged,
          goal: UserWeightGoalEntity.maintainWeight,
          pal: UserPALEntity.lowActive,
        );
        final snap = BodyHealthCalc.compute(nonBinary);
        expect(snap.usesMeasuredBodyFat, isFalse);
        expect(snap.waistToHeightRatio, isNull);
        expect(snap.waistToHipRatio, isNull);
        expect(snap.effectiveLeanMassKg, greaterThan(40));
        expect(snap.normalizedFfmi, isNotNull);
      },
    );
  });

  group('TrainingAnalytics expanded metrics', () {
    final now = DateTime.utc(2026, 12, 11, 16);
    final bench = TrainingCatalog.exerciseById('bench-press')!;
    final row = TrainingCatalog.exercises.firstWhere(
      (e) =>
          (e.muscles[MuscleGroup.upperBack] ?? 0) > 0 ||
          (e.muscles[MuscleGroup.lats] ?? 0) > 0,
    );

    test(
      'computes Epley, Brzycki, Lombardi 1RM and analytical recovery ETA',
      () {
        final oneRm = TrainingAnalytics.oneRepMaxEstimates(100, 5)!;
        expect(oneRm.epleyKg, closeTo(116.67, 0.05));
        expect(oneRm.brzyckiKg, closeTo(112.5, 0.05));
        expect(oneRm.lombardiKg, closeTo(117.46, 0.05));

        final load = MuscleLoad(muscle: MuscleGroup.chest, recentLoad: 4.0);
        // 4.0 -> 2.0 takes exactly 1 half-life (48h)
        expect(
          load.estimatedHoursToLowLoad(recoveryHours: 48),
          closeTo(48.0, 0.001),
        );
      },
    );

    test(
      'workloadSummary computes ACWR, density, hard sets, and chain split',
      () {
        TrainingSession buildSession(
          String id,
          DateTime start,
          double loadKg,
        ) => TrainingSession(
          id: id,
          name: 'Upper $id',
          startedAt: start,
          endedAt: start.add(const Duration(minutes: 40)),
          status: TrainingSessionStatus.completed,
          exercises: [
            SessionExercise(
              id: 'ex1-$id',
              exercise: bench,
              sets: [
                TrainingSet(
                  id: 's1-$id',
                  status: TrainingSetStatus.completed,
                  loadKg: loadKg,
                  reps: 8,
                  repsInReserve: 2,
                  completedAt: start.add(const Duration(minutes: 10)),
                ),
              ],
            ),
            SessionExercise(
              id: 'ex2-$id',
              exercise: row,
              sets: [
                TrainingSet(
                  id: 's2-$id',
                  status: TrainingSetStatus.completed,
                  loadKg: loadKg,
                  reps: 10,
                  repsInReserve: 4,
                  completedAt: start.add(const Duration(minutes: 25)),
                ),
              ],
            ),
          ],
        );

        final sessions = [
          buildSession('w1', now.subtract(const Duration(days: 2)), 80),
          buildSession('w2', now.subtract(const Duration(days: 10)), 75),
          buildSession('w3', now.subtract(const Duration(days: 18)), 75),
          buildSession('w4', now.subtract(const Duration(days: 25)), 70),
        ];

        final summary = TrainingAnalytics.workloadSummary(sessions, now: now);
        expect(summary.sessions7d, 1);
        expect(summary.sessions28d, 4);
        expect(summary.workingSets7d, 2);
        expect(summary.hardSets7d, 1); // RIR 2 is hard, RIR 4 is moderate
        expect(summary.tonnage7dKg, closeTo(80 * 8 + 80 * 10, 0.01));
        expect(summary.workDensity7dKgPerMin, closeTo(1440 / 40, 0.01));
        expect(summary.acwr, closeTo(1.0, 0.001));
        expect(summary.pushSets7d, greaterThan(0));
        expect(summary.pullSets7d, greaterThan(0));
        expect(
          summary.recentSessions.first.exercises.first.setPills,
          isNotEmpty,
        );
      },
    );
  });
}
