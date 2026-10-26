import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/utils/calc/macro_calc.dart';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_weight_log_usecase.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/calc/calorie_goal_calc.dart';
import 'adaptive_estimator.dart';

/// Metadata shares the encrypted TrackingBox under a reserved key, excluded
/// from measurement records. Every read resolves the current profile's box.
class AdaptiveRepository extends ChangeNotifier {
  final HiveDBProvider db;
  final ConfigRepository config;
  final GetWeightLogUsecase weights;
  AdaptiveRepository(this.db, this.config, this.weights) {
    db.addListener(notifyListeners);
  }
  Map<String, dynamic> get state => Map<String, dynamic>.from(
    jsonDecode(db.trackingBox.get('@adaptive', defaultValue: '{}')!) as Map,
  );
  String key(DateTime d) => '${d.year}-${d.month}-${d.day}';
  Future<void> _save(Map<String, dynamic> data) async {
    final box = db.trackingBox;
    await box.put('@adaptive', jsonEncode(data));
    notifyListeners();
  }

  Future<List<IntakeEntity>> _foods(DateTime day) async {
    final c = await config.getConfig();
    final offset = DayBoundaryCalc.totalMinutesOf(
      c.dayStartOffsetHours,
      c.dayStartOffsetMinutes,
    );
    return db.intakeBox.values
        .map(IntakeEntity.fromIntakeDBO)
        .where(
          (e) =>
              key(DayBoundaryCalc.logicalDayOfMinutes(e.dateTime, offset)) ==
              key(day),
        )
        .toList();
  }

  String fingerprint(List<IntakeEntity> foods) {
    final items = foods.toList()..sort((a, b) => a.id.compareTo(b.id));
    return sha256
        .convert(
          utf8.encode(
            jsonEncode(
              items
                  .map(
                    (e) => [
                      e.id,
                      e.dateTime.toIso8601String(),
                      e.amount,
                      e.meal.nutriments.energyPerUnit,
                    ],
                  )
                  .toList(),
            ),
          ),
        )
        .toString();
  }

  Future<bool> isComplete(DateTime day) async =>
      (state['complete'] as Map? ?? {})[key(day)] ==
      fingerprint(await _foods(day));
  Future<void> confirm(DateTime day, bool complete) async {
    final profile = db.activeProfileId;
    final box = db.trackingBox;
    final foods = await _foods(day);
    if (profile != db.activeProfileId || !box.isOpen) return;
    final data = state;
    final days = Map<String, dynamic>.from(data['complete'] as Map? ?? {});
    if (complete) {
      if (foods.isEmpty ||
          foods.any(
            (e) =>
                e.meal.nutriments.energyPerUnit == null ||
                !e.totalKcal.isFinite ||
                e.totalKcal < 0,
          )) {
        throw const FormatException('Incomplete nutrition');
      }
      days[key(day)] = fingerprint(foods);
    } else {
      days.remove(key(day));
    }
    data['complete'] = days;
    await _save(data);
  }

  static String goalSignature(UserEntity user, double? manual) => jsonEncode([
    user.goal.name,
    user.weeklyWeightGoalKg,
    user.targetWeightKg,
    user.caloriesTaperEnabled,
    manual,
  ]);
  double? activeTarget(UserEntity user, double? manual, {DateTime? now}) {
    final s = state;
    final at = DateTime.tryParse(s['appliedAt'] as String? ?? '');
    final target = s['target'];
    final time = now ?? DateTime.now();
    if (s['enabled'] != true ||
        at == null ||
        time.isBefore(at) ||
        time.difference(at) > const Duration(days: 14) ||
        s['goal'] != goalSignature(user, manual) ||
        target is! num ||
        !target.isFinite ||
        target < 1000 ||
        target > 6000) {
      return null;
    }
    return target.toDouble();
  }

  Future<AdaptiveReview?> review(UserEntity user, {DateTime? now}) async {
    final profile = db.activeProfileId;
    final box = db.trackingBox;
    final c = await config.getConfig();
    final today = DayBoundaryCalc.logicalDayOfMinutes(
      now ?? DateTime.now(),
      DayBoundaryCalc.totalMinutesOf(
        c.dayStartOffsetHours,
        c.dayStartOffsetMinutes,
      ),
    );
    final logs = await weights.getAllEntries();
    final observations = <NutritionObservation>[];
    final evidence = <String>[];
    for (var i = 14; i >= 1; i--) {
      final day = DateTime(today.year, today.month, today.day - i);
      final foods = await _foods(day);
      final hash = fingerprint(foods);
      evidence.add('${key(day)}:$hash');
      final weight = logs
          .where((e) => key(e.date) == key(day))
          .firstOrNull
          ?.weightKg;
      evidence.add('weight:$weight');
      observations.add(
        NutritionObservation(
          day,
          calories:
              foods.isEmpty ||
                  foods.any((e) => e.meal.nutriments.energyPerUnit == null)
              ? null
              : foods.fold<double>(0, (sum, e) => sum + e.totalKcal),
          weightKg: weight,
          complete: (state['complete'] as Map? ?? {})[key(day)] == hash,
        ),
      );
    }
    if (profile != db.activeProfileId || !box.isOpen) return null;
    final prior = CalorieGoalCalc.getTdee(user);
    final estimate = AdaptiveEstimator.estimate(
      observations,
      formulaPrior: prior,
    );
    if (estimate == null) return null;
    final signature = goalSignature(user, c.userKcalAdjustment);
    final current =
        activeTarget(user, c.userKcalAdjustment, now: now) ??
        CalorieGoalCalc.getTotalKcalGoal(
          user,
          0,
          kcalUserAdjustment: c.userKcalAdjustment,
          caloriesTaperEnabled: user.caloriesTaperEnabled,
        );
    final adjustment =
        CalorieGoalCalc.applyTargetWeightTaper(
          baseAdjustment: CalorieGoalCalc.getKcalGoalAdjustment(
            user.goal,
            weeklyWeightGoalKg: user.weeklyWeightGoalKg,
          ),
          currentWeightKg: user.weightKG,
          targetWeightKg: user.targetWeightKg,
          goal: user.goal,
          taperEnabled: user.caloriesTaperEnabled,
        ) +
        (c.userKcalAdjustment ?? 0);
    final floor = CalorieGoalCalc.recommendedDailyKcalFloor(
      gender: user.gender,
      caloriesProfile: user.caloriesProfile,
    );
    if (current < floor || current > 6000) return null;
    final proposed = estimate.target(
      current: current,
      adjustment: adjustment,
      minimum: CalorieGoalCalc.recommendedDailyKcalFloor(
        gender: user.gender,
        caloriesProfile: user.caloriesProfile,
      ),
    );
    return AdaptiveReview(
      profile,
      signature,
      sha256.convert(utf8.encode(evidence.join('|'))).toString(),
      estimate,
      current,
      proposed,
      today,
    );
  }

  bool get reviewDue {
    final last = DateTime.tryParse(state['appliedAt'] as String? ?? '');
    return last == null ||
        DateTime.now().difference(last) >= const Duration(days: 7);
  }

  /// Past accepted targets remain stable when an old workout is edited.
  Future<double?> fixedTargetForDay(DateTime day) async {
    final c = await config.getConfig();
    final today = DayBoundaryCalc.currentLogicalDayMinutes(
      c.dayStartOffsetTotalMinutes,
    );
    final normalized = DateTime(day.year, day.month, day.day);
    if (normalized.isBefore(today)) {
      final value = (state['fixedDays'] as Map? ?? {})[key(day)];
      return value is num && value.isFinite && value >= 1000 && value <= 6000
          ? value.toDouble()
          : null;
    }
    if (!normalized.isAtSameMomentAs(today)) return null;
    final user = db.userBox.get('UserKey');
    return user == null
        ? null
        : activeTarget(UserEntity.fromUserDBO(user), c.userKcalAdjustment);
  }

  Future<TrackedDayDBO> overlayDay(TrackedDayDBO input) async {
    var fixed = await fixedTargetForDay(input.day);
    final c = await config.getConfig();
    final today = DayBoundaryCalc.currentLogicalDayMinutes(
      c.dayStartOffsetTotalMinutes,
    );
    if (fixed == null &&
        state.containsKey('appliedAt') &&
        key(input.day) == key(today)) {
      final storedUser = db.userBox.get('UserKey');
      if (storedUser != null) {
        final user = UserEntity.fromUserDBO(storedUser);
        final activity = db.userActivityBox.values
            .where(
              (a) =>
                  key(
                    DayBoundaryCalc.logicalDayOfMinutes(
                      a.date,
                      c.dayStartOffsetTotalMinutes,
                    ),
                  ) ==
                  key(today),
            )
            .fold<double>(0, (sum, a) => sum + a.burnedKcal);
        fixed = CalorieGoalCalc.getTotalKcalGoal(
          user,
          activity,
          kcalUserAdjustment: c.userKcalAdjustment,
          caloriesTaperEnabled: user.caloriesTaperEnabled,
        );
      }
    }
    if (fixed == null) return input;
    final day = TrackedDayDBO.fromJson(input.toJson());
    day.calorieGoal = fixed;
    day.carbsGoal = MacroCalc.getTotalCarbsGoal(
      fixed,
      userCarbsGoal: c.userCarbGoalPct,
    );
    day.fatGoal = MacroCalc.getTotalFatsGoal(
      fixed,
      userFatsGoal: c.userFatGoalPct,
    );
    day.proteinGoal = MacroCalc.getTotalProteinsGoal(
      fixed,
      userProteinsGoal: c.userProteinGoalPct,
    );
    return day;
  }

  Future<bool> apply(AdaptiveReview review, UserEntity user) async {
    if (!reviewDue || review.profile != db.activeProfileId) return false;
    final current = await this.review(user);
    if (current == null ||
        current.evidence != review.evidence ||
        current.signature != review.signature ||
        current.target != review.target ||
        current.profile != db.activeProfileId) {
      return false;
    }
    final data = state;
    final fixed = Map<String, dynamic>.from(data['fixedDays'] as Map? ?? {});
    for (var i = 0; i < 14; i++) {
      fixed[key(
            DateTime(review.day.year, review.day.month, review.day.day + i),
          )] =
          review.target;
    }
    data['fixedDays'] = fixed;
    data.addAll({
      'enabled': true,
      'target': review.target,
      'appliedAt': DateTime.now().toIso8601String(),
      'goal': review.signature,
    });
    await _save(data);
    return true;
  }

  Future<void> useFormula() async {
    final profile = db.activeProfileId;
    final box = db.trackingBox;
    final data = state;
    data['enabled'] = false;
    final c = await config.getConfig();
    if (profile != db.activeProfileId || !box.isOpen || box != db.trackingBox) {
      return;
    }
    final today = DayBoundaryCalc.currentLogicalDayMinutes(
      c.dayStartOffsetTotalMinutes,
    );
    final fixed = Map<String, dynamic>.from(data['fixedDays'] as Map? ?? {});
    fixed.removeWhere((k, v) {
      final parts = k.split('-').map(int.tryParse).toList();
      return parts.length != 3 ||
          parts.any((v) => v == null) ||
          !DateTime(parts[0]!, parts[1]!, parts[2]!).isBefore(today);
    });
    data['fixedDays'] = fixed;
    await _save(data);
  }

  @override
  void dispose() {
    db.removeListener(notifyListeners);
    super.dispose();
  }
}

class AdaptiveReview {
  final String profile, signature, evidence;
  final AdaptiveEstimate estimate;
  final double current, target;
  final DateTime day;
  const AdaptiveReview(
    this.profile,
    this.signature,
    this.evidence,
    this.estimate,
    this.current,
    this.target,
    this.day,
  );
}
