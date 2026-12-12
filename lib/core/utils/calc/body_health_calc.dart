import 'dart:math' as math;

import 'package:opennutritracker/core/domain/entity/calories_profile_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_bmi_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_gender_entity.dart';
import 'package:opennutritracker/core/utils/calc/bmi_calc.dart';
import 'package:opennutritracker/core/utils/calc/healthy_weight_calc.dart';
import 'package:opennutritracker/core/utils/calc/pal_calc.dart';
import 'package:opennutritracker/core/utils/calc/tdee_calc.dart';
import 'package:opennutritracker/core/utils/calc/workout_compensation_calc.dart';

enum WaistToHeightBand { lean, optimal, elevated, high }

enum WaistToHipBand { lowRisk, moderateRisk, highRisk }

/// Snapshot of body composition, metabolic expenditure, and anthropometric
/// health ratios computed from [UserEntity] and optional body-tracking records.
///
/// Missing optional measurements (`bodyFatPct`, `waistCm`, `hipsCm`) remain
/// `null` rather than being invented; each populated metric carries a human-
/// readable formula substitution string for full calculation transparency.
class BodyHealthSnapshot {
  final double weightKg;
  final double heightCm;
  final int ageYears;
  final double bmi;
  final UserNutritionalStatus bmiStatus;
  final HealthyWeightRange healthyWeightRange;
  final double ponderalIndex;
  final double bmrKcal;
  final double tdeeKcal;
  final double activeExpenditureKcal;
  final double? bodyFatPct;
  final double? fatMassKg;
  final double? measuredLeanMassKg;
  final double boerEstimatedLeanMassKg;
  final double? ffmi;
  final double? normalizedFfmi;
  final double? waistCm;
  final double? hipsCm;
  final double? waistToHeightRatio;
  final WaistToHeightBand? waistToHeightBand;
  final double? waistToHipRatio;
  final WaistToHipBand? waistToHipBand;
  final double workoutCompensationMultiplier;
  final double workoutCompensationPct;
  final double proteinTrainingMinG;
  final double proteinTrainingMaxG;

  const BodyHealthSnapshot({
    required this.weightKg,
    required this.heightCm,
    required this.ageYears,
    required this.bmi,
    required this.bmiStatus,
    required this.healthyWeightRange,
    required this.ponderalIndex,
    required this.bmrKcal,
    required this.tdeeKcal,
    required this.activeExpenditureKcal,
    required this.bodyFatPct,
    required this.fatMassKg,
    required this.measuredLeanMassKg,
    required this.boerEstimatedLeanMassKg,
    required this.ffmi,
    required this.normalizedFfmi,
    required this.waistCm,
    required this.hipsCm,
    required this.waistToHeightRatio,
    required this.waistToHeightBand,
    required this.waistToHipRatio,
    required this.waistToHipBand,
    required this.workoutCompensationMultiplier,
    required this.workoutCompensationPct,
    required this.proteinTrainingMinG,
    required this.proteinTrainingMaxG,
  });

  double get effectiveLeanMassKg =>
      measuredLeanMassKg ?? boerEstimatedLeanMassKg;

  bool get usesMeasuredBodyFat => measuredLeanMassKg != null;
}

class BodyHealthCalc {
  /// Mifflin-St Jeor (1990) resting/basal metabolic rate (kcal/day):
  ///   Male:   10 × weight_kg + 6.25 × height_cm − 5 × age + 5
  ///   Female: 10 × weight_kg + 6.25 × height_cm − 5 × age − 161
  /// Non-binary profiles follow the user's [CaloriesProfileEntity] setting
  /// (or midpoint average of the two reference equations).
  static double bmrMifflinStJeor(UserEntity user) {
    final base = 10.0 * user.weightKG + 6.25 * user.heightCM - 5.0 * user.age;
    final male = base + 5.0;
    final female = base - 161.0;
    return switch (user.gender) {
      UserGenderEntity.male => male,
      UserGenderEntity.female => female,
      UserGenderEntity.nonBinary => switch (user.caloriesProfile ??
          CaloriesProfileEntity.averaged) {
        CaloriesProfileEntity.testosteroneTypical => male,
        CaloriesProfileEntity.estrogenTypical => female,
        CaloriesProfileEntity.averaged => (male + female) / 2.0,
      },
    };
  }

  /// Boer (1984) anthropometric Lean Body Mass estimate (kg) from weight &
  /// height when direct body-fat percentage has not been logged yet.
  static double boerLeanBodyMassKg(UserEntity user) {
    final male = (0.407 * user.weightKG + 0.267 * user.heightCM - 19.2).clamp(
      10.0,
      user.weightKG,
    );
    final female = (0.252 * user.weightKG + 0.473 * user.heightCM - 48.3).clamp(
      10.0,
      user.weightKG,
    );
    return switch (user.gender) {
      UserGenderEntity.male => male.toDouble(),
      UserGenderEntity.female => female.toDouble(),
      UserGenderEntity.nonBinary => switch (user.caloriesProfile ??
          CaloriesProfileEntity.averaged) {
        CaloriesProfileEntity.testosteroneTypical => male.toDouble(),
        CaloriesProfileEntity.estrogenTypical => female.toDouble(),
        CaloriesProfileEntity.averaged => (male + female) / 2.0,
      },
    };
  }

  /// Ponderal Index (Rohrer's Corpulence Index): mass_kg / height_m³.
  /// Scales accurately across very short and very tall heights (normal adult
  /// reference span: ~11.0–15.0 kg/m³).
  static double ponderalIndex(double weightKg, double heightCm) {
    if (heightCm <= 0 || weightKg <= 0) return 0;
    final heightM = heightCm / 100.0;
    return weightKg / math.pow(heightM, 3);
  }

  /// Fat-Free Mass Index and height-normalized FFMI (Kouri et al. 1995):
  ///   FFMI = LBM_kg / height_m²
  ///   Normalized FFMI = FFMI + 6.1 × (1.80 − height_m)
  static (double ffmi, double normalizedFfmi) calculateFfmi({
    required double leanBodyMassKg,
    required double heightCm,
  }) {
    if (heightCm <= 0 || leanBodyMassKg <= 0) return (0, 0);
    final heightM = heightCm / 100.0;
    final raw = leanBodyMassKg / (heightM * heightM);
    final normalized = raw + 6.1 * (1.80 - heightM);
    return (raw, normalized);
  }

  static WaistToHeightBand classifyWaistToHeight(double ratio) {
    if (ratio < 0.40) return WaistToHeightBand.lean;
    if (ratio < 0.50) return WaistToHeightBand.optimal;
    if (ratio < 0.60) return WaistToHeightBand.elevated;
    return WaistToHeightBand.high;
  }

  /// WHO central-adiposity thresholds for Waist-to-Hip Ratio.
  static WaistToHipBand classifyWaistToHip(double ratio, UserEntity user) {
    final maleCut = (0.90, 0.95);
    final femaleCut = (0.80, 0.85);
    final (moderate, high) = switch (user.gender) {
      UserGenderEntity.male => maleCut,
      UserGenderEntity.female => femaleCut,
      UserGenderEntity.nonBinary => switch (user.caloriesProfile ??
          CaloriesProfileEntity.averaged) {
        CaloriesProfileEntity.testosteroneTypical => maleCut,
        CaloriesProfileEntity.estrogenTypical => femaleCut,
        CaloriesProfileEntity.averaged => (0.85, 0.90),
      },
    };
    if (ratio < moderate) return WaistToHipBand.lowRisk;
    if (ratio < high) return WaistToHipBand.moderateRisk;
    return WaistToHipBand.highRisk;
  }

  static BodyHealthSnapshot compute(
    UserEntity user, {
    double? bodyFatPct,
    double? waistCm,
    double? hipsCm,
  }) {
    final validBf =
        bodyFatPct != null &&
            bodyFatPct.isFinite &&
            bodyFatPct > 1 &&
            bodyFatPct < 75
        ? bodyFatPct
        : null;
    final validWaist =
        waistCm != null && waistCm.isFinite && waistCm > 25 && waistCm < 300
        ? waistCm
        : null;
    final validHips =
        hipsCm != null && hipsCm.isFinite && hipsCm > 30 && hipsCm < 300
        ? hipsCm
        : null;

    final bmi = BMICalc.getBMI(user);
    final bmiStatus = BMICalc.getNutritionalStatus(bmi);
    final healthyRange = HealthyWeightRange.forHeightCm(user.heightCM);
    final pi = ponderalIndex(user.weightKG, user.heightCM);
    final bmr = bmrMifflinStJeor(user);
    final tdee = TDEECalc.getTDEEKcalIOM2005(user);
    final activeKcal = math.max(0.0, tdee - bmr);

    final fatMass = validBf == null ? null : user.weightKG * (validBf / 100.0);
    final measuredLbm = fatMass == null ? null : user.weightKG - fatMass;
    final boerLbm = boerLeanBodyMassKg(user);

    double? rawFfmi;
    double? normFfmi;
    final lbmForFfmi = measuredLbm ?? boerLbm;
    if (user.heightCM > 0 && lbmForFfmi > 0) {
      final pair = calculateFfmi(
        leanBodyMassKg: lbmForFfmi,
        heightCm: user.heightCM,
      );
      rawFfmi = pair.$1;
      normFfmi = pair.$2;
    }

    final whtr = (validWaist != null && user.heightCM > 0)
        ? validWaist / user.heightCM
        : null;
    final whr = (validWaist != null && validHips != null && validHips > 0)
        ? validWaist / validHips
        : null;

    final compMultiplier = WorkoutCompensationCalc.suggestedMultiplier(
      bodyFatPercent: validBf,
      user: user,
    );
    final compPct = (1.0 - compMultiplier) * 100.0;

    // Morton et al. (2018) resistance-training protein span: 1.6–2.2 g/kg
    // (anchored to LBM when body fat >= 30% so targets stay realistic).
    final proteinBaseKg =
        (validBf != null && validBf >= 30 && measuredLbm != null)
        ? measuredLbm
        : user.weightKG;

    return BodyHealthSnapshot(
      weightKg: user.weightKG,
      heightCm: user.heightCM,
      ageYears: user.age,
      bmi: bmi,
      bmiStatus: bmiStatus,
      healthyWeightRange: healthyRange,
      ponderalIndex: pi,
      bmrKcal: bmr,
      tdeeKcal: tdee,
      activeExpenditureKcal: activeKcal,
      bodyFatPct: validBf,
      fatMassKg: fatMass,
      measuredLeanMassKg: measuredLbm,
      boerEstimatedLeanMassKg: boerLbm,
      ffmi: rawFfmi,
      normalizedFfmi: normFfmi,
      waistCm: validWaist,
      hipsCm: validHips,
      waistToHeightRatio: whtr,
      waistToHeightBand: whtr == null ? null : classifyWaistToHeight(whtr),
      waistToHipRatio: whr,
      waistToHipBand: whr == null ? null : classifyWaistToHip(whr, user),
      workoutCompensationMultiplier: compMultiplier,
      workoutCompensationPct: compPct,
      proteinTrainingMinG: proteinBaseKg * 1.6,
      proteinTrainingMaxG: proteinBaseKg * 2.2,
    );
  }

  /// Returns substituted step-by-step equation strings for the transparency
  /// drawer so the user can inspect how every health & body metric is derived.
  static List<(String title, String equation, String note)> formulaBreakdowns(
    UserEntity user,
    BodyHealthSnapshot snap,
  ) {
    final hM = (snap.heightCm / 100.0).toStringAsFixed(2);
    final pal = PalCalc.getPALValueFromActivityCategory(user);
    final rows = <(String, String, String)>[
      (
        'BMR (Mifflin-St Jeor 1990)',
        '10 × ${snap.weightKg.toStringAsFixed(1)} + 6.25 × ${snap.heightCm.toStringAsFixed(0)} − 5 × ${snap.ageYears} + offset\n'
            '= ${snap.bmrKcal.toStringAsFixed(0)} kcal/day',
        'Resting energy burned over 24h at complete rest.',
      ),
      (
        'TDEE (IOM 2005 DRI Equation)',
        'IOM2005(age=${snap.ageYears}, w=${snap.weightKg.toStringAsFixed(1)} kg, h=$hM m, PAL=${pal.toStringAsFixed(2)})\n'
            '= ${snap.tdeeKcal.toStringAsFixed(0)} kcal/day '
            '(Active/NEAT: +${snap.activeExpenditureKcal.toStringAsFixed(0)} kcal)',
        'Total daily maintenance including baseline physical activity category.',
      ),
      (
        'BMI & Ponderal Index (Rohrer)',
        'BMI = ${snap.weightKg.toStringAsFixed(1)} ÷ ($hM)² = ${snap.bmi.toStringAsFixed(1)} kg/m²\n'
            'PI  = ${snap.weightKg.toStringAsFixed(1)} ÷ ($hM)³ = ${snap.ponderalIndex.toStringAsFixed(1)} kg/m³\n'
            'WHO Healthy Mass = ${snap.healthyWeightRange.minKg.toStringAsFixed(1)}–${snap.healthyWeightRange.maxKg.toStringAsFixed(1)} kg',
        'Ponderal Index scales by cubic height (11–15 kg/m³ typical adult band).',
      ),
      (
        snap.usesMeasuredBodyFat
            ? 'Lean Mass & FFMI (from logged ${snap.bodyFatPct!.toStringAsFixed(1)}% BF)'
            : 'Lean Mass & FFMI (Boer 1984 anthropometric estimate)',
        'LBM = ${snap.effectiveLeanMassKg.toStringAsFixed(1)} kg'
            '${snap.fatMassKg != null ? ' · Fat Mass = ${snap.fatMassKg!.toStringAsFixed(1)} kg' : ''}\n'
            'FFMI = ${snap.effectiveLeanMassKg.toStringAsFixed(1)} ÷ ($hM)² = ${(snap.ffmi ?? 0).toStringAsFixed(1)}\n'
            'FFMI_norm = ${(snap.ffmi ?? 0).toStringAsFixed(1)} + 6.1 × (1.80 − $hM) = ${(snap.normalizedFfmi ?? 0).toStringAsFixed(1)}',
        'Normalized FFMI (Kouri 1995) isolates muscle mass independent of body fat (~18–20 avg, 21–24 athletic).',
      ),
    ];

    if (snap.waistToHeightRatio != null) {
      rows.add((
        'Waist-to-Height Ratio (WHtR)',
        'WHtR = ${snap.waistCm!.toStringAsFixed(1)} cm ÷ ${snap.heightCm.toStringAsFixed(1)} cm '
            '= ${snap.waistToHeightRatio!.toStringAsFixed(2)}',
        'NICE / Ashwell cardiometabolic boundary: < 0.50 optimal, 0.50–0.59 elevated, ≥ 0.60 high.',
      ));
    }
    if (snap.waistToHipRatio != null) {
      rows.add((
        'Waist-to-Hip Ratio (WHR)',
        'WHR = ${snap.waistCm!.toStringAsFixed(1)} cm ÷ ${snap.hipsCm!.toStringAsFixed(1)} cm '
            '= ${snap.waistToHipRatio!.toStringAsFixed(2)}',
        'WHO central distribution ratio (< 0.90 male / < 0.85 female low risk).',
      ));
    }

    rows.add((
      'Exercise Energy Compensation (Careau et al. 2021)',
      'Credit multiplier = ${(snap.workoutCompensationMultiplier * 100).toStringAsFixed(0)}% '
          '(Compensation = ${snap.workoutCompensationPct.toStringAsFixed(0)}%)',
      'IAEA Doubly Labeled Water model: humans compensate ~28–46% of exercise burn via lower resting/spontaneous expenditure.',
    ));

    rows.add((
      'Resistance-Training Protein Band (Morton et al. 2018)',
      '1.6–2.2 g/kg → ${snap.proteinTrainingMinG.toStringAsFixed(0)}–${snap.proteinTrainingMaxG.toStringAsFixed(0)} g/day',
      'Meta-analytic daily protein intake maximizing myofibrillar hypertrophy.',
    ));

    return rows;
  }
}
