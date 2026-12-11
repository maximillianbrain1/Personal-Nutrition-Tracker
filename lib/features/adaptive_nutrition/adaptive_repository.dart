import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_weight_log_usecase.dart';
import 'package:opennutritracker/core/utils/calc/calorie_goal_calc.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/calc/macro_calc.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'adaptive_estimator.dart';

class AdaptiveDayStatus {
  final DateTime day;
  final double? calories;
  final double? weightKg;
  final bool confirmed;
  final bool editedSinceConfirm;
  final bool canConfirm;

  const AdaptiveDayStatus({
    required this.day,
    required this.calories,
    required this.weightKg,
    required this.confirmed,
    required this.editedSinceConfirm,
    required this.canConfirm,
  });
}

class AdaptiveReadiness {
  final List<AdaptiveDayStatus> days;
  final int confirmedFoodDays;
  final int confirmableUnconfirmedDays;
  final int weightDays;
  final bool autoIncludeLoggedDays;

  const AdaptiveReadiness({
    required this.days,
    required this.confirmedFoodDays,
    required this.confirmableUnconfirmedDays,
    required this.weightDays,
    required this.autoIncludeLoggedDays,
  });

  int get requiredFoodDays => AdaptiveEstimator.minCompleteDays;
  int get requiredWeightDays => AdaptiveEstimator.minWeightDays;
}

/// Metadata shares the encrypted TrackingBox under a reserved key, excluded
/// from measurement records. Every read resolves the current profile's box.
class AdaptiveRepository extends ChangeNotifier {
  static const double autoIncludeMinKcal = 600.0;

  final HiveDBProvider db;
  final ConfigRepository config;
  final GetWeightLogUsecase weights;
  AdaptiveRepository(this.db, this.config, this.weights) {
    db.addListener(notifyListeners);
  }

  Map<String, dynamic> get state => Map<String, dynamic>.from(
    jsonDecode(db.trackingBox.get('@adaptive', defaultValue: '{}')!) as Map,
  );

  bool get autoIncludeLoggedDays => state['autoInclude'] == true;

  String key(DateTime d) => '${d.year}-${d.month}-${d.day}';

  Future<void> _save(Map<String, dynamic> data) async {
    final box = db.trackingBox;
    await box.put('@adaptive', jsonEncode(data));
    notifyListeners();
  }

  Future<void> setAutoIncludeLoggedDays(bool enabled) async {
    final profile = db.activeProfileId;
    final box = db.trackingBox;
    if (profile != db.activeProfileId || !box.isOpen) return;
    final data = state;
    data['autoInclude'] = enabled;
    await _save(data);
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

  bool _hasValidFoods(List<IntakeEntity> foods) =>
      foods.isNotEmpty &&
      !foods.any(
        (e) =>
            e.meal.nutriments.energyPerUnit == null ||
            !e.totalKcal.isFinite ||
            e.totalKcal < 0,
      );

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

  Future<bool> isComplete(DateTime day) async {
    final s = state;
    final k = key(day);
    final skipped = (s['skipped'] as Map? ?? {})[k] == true;
    if (skipped) return false;
    final foods = await _foods(day);
    final storedHash = (s['complete'] as Map? ?? {})[k];
    if (storedHash == fingerprint(foods)) return true;
    if (s['autoInclude'] == true &&
        storedHash == null &&
        _hasValidFoods(foods)) {
      final kcal = foods.fold<double>(0, (sum, e) => sum + e.totalKcal);
      return kcal >= autoIncludeMinKcal;
    }
    return false;
  }

  Future<bool> wasEditedSinceConfirmation(DateTime day) async {
    final s = state;
    final storedHash = (s['complete'] as Map? ?? {})[key(day)];
    if (storedHash == null) return false;
    final foods = await _foods(day);
    return foods.isNotEmpty && storedHash != fingerprint(foods);
  }

  Future<void> confirm(DateTime day, bool complete) async {
    final profile = db.activeProfileId;
    final box = db.trackingBox;
    final foods = await _foods(day);
    if (profile != db.activeProfileId || !box.isOpen) return;
    final data = state;
    final days = Map<String, dynamic>.from(data['complete'] as Map? ?? {});
    final skipped = Map<String, dynamic>.from(data['skipped'] as Map? ?? {});
    final k = key(day);
    if (complete) {
      if (!_hasValidFoods(foods)) {
        throw const FormatException('Incomplete nutrition');
      }
      days[k] = fingerprint(foods);
      skipped.remove(k);
    } else {
      days.remove(k);
      if (data['autoInclude'] == true) {
        skipped[k] = true;
      } else {
        skipped.remove(k);
      }
    }
    data['complete'] = days;
    data['skipped'] = skipped;
    await _save(data);
  }

  /// Confirms all valid logged days in the last 14 days in a single tap.
  Future<int> confirmAllValidRecentDays({DateTime? now}) async {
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
    if (profile != db.activeProfileId || !box.isOpen) return 0;
    final data = state;
    final days = Map<String, dynamic>.from(data['complete'] as Map? ?? {});
    final skipped = Map<String, dynamic>.from(data['skipped'] as Map? ?? {});
    var added = 0;
    for (var i = 14; i >= 1; i--) {
      final day = DateTime(today.year, today.month, today.day - i);
      final k = key(day);
      if (skipped[k] == true) continue;
      final foods = await _foods(day);
      if (_hasValidFoods(foods)) {
        final totalKcal = foods.fold<double>(0, (sum, e) => sum + e.totalKcal);
        if (totalKcal > 0) {
          final hash = fingerprint(foods);
          if (days[k] != hash) {
            days[k] = hash;
            added++;
          }
        }
      }
    }
    if (added > 0) {
      data['complete'] = days;
      await _save(data);
    }
    return added;
  }

  Future<AdaptiveReadiness> readiness({DateTime? now}) async {
    final c = await config.getConfig();
    final today = DayBoundaryCalc.logicalDayOfMinutes(
      now ?? DateTime.now(),
      DayBoundaryCalc.totalMinutesOf(
        c.dayStartOffsetHours,
        c.dayStartOffsetMinutes,
      ),
    );
    final logs = await weights.getAllEntries();
    final s = state;
    final completeMap = s['complete'] as Map? ?? {};
    final skippedMap = s['skipped'] as Map? ?? {};
    final autoInc = s['autoInclude'] == true;
    final statuses = <AdaptiveDayStatus>[];
    var confirmedCount = 0;
    var confirmableUnconfirmed = 0;
    var weightCount = 0;

    for (var i = 14; i >= 1; i--) {
      final day = DateTime(today.year, today.month, today.day - i);
      final k = key(day);
      final foods = await _foods(day);
      final valid = _hasValidFoods(foods);
      final kcal = valid
          ? foods.fold<double>(0, (sum, e) => sum + e.totalKcal)
          : null;
      final hash = fingerprint(foods);
      final storedHash = completeMap[k];
      final isSkipped = skippedMap[k] == true;
      final isConfirmed =
          !isSkipped &&
          (storedHash == hash ||
              (autoInc &&
                  storedHash == null &&
                  kcal != null &&
                  kcal >= autoIncludeMinKcal));
      final edited = storedHash != null && valid && storedHash != hash;
      final canConfirm = !isConfirmed && valid && (kcal ?? 0) > 0;
      final weight = logs
          .where((e) => key(e.date) == k)
          .firstOrNull
          ?.weightKg;

      if (isConfirmed) confirmedCount++;
      if (canConfirm) confirmableUnconfirmed++;
      if (weight != null) weightCount++;

      statuses.add(
        AdaptiveDayStatus(
          day: day,
          calories: kcal,
          weightKg: weight,
          confirmed: isConfirmed,
          editedSinceConfirm: edited,
          canConfirm: canConfirm,
        ),
      );
    }

    return AdaptiveReadiness(
      days: statuses,
      confirmedFoodDays: confirmedCount,
      confirmableUnconfirmedDays: confirmableUnconfirmed,
      weightDays: weightCount,
      autoIncludeLoggedDays: autoInc,
    );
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
    final s = state;
    final completeMap = s['complete'] as Map? ?? {};
    final skippedMap = s['skipped'] as Map? ?? {};
    final autoInc = s['autoInclude'] == true;
    final observations = <NutritionObservation>[];
    final evidence = <String>[];
    for (var i = 14; i >= 1; i--) {
      final day = DateTime(today.year, today.month, today.day - i);
      final k = key(day);
      final foods = await _foods(day);
      final hash = fingerprint(foods);
      evidence.add('$k:$hash');
      final weight = logs
          .where((e) => key(e.date) == k)
          .firstOrNull
          ?.weightKg;
      evidence.add('weight:$weight');
      final valid = _hasValidFoods(foods);
      final kcal = valid
          ? foods.fold<double>(0, (sum, e) => sum + e.totalKcal)
          : null;
      final storedHash = completeMap[k];
      final complete =
          skippedMap[k] != true &&
          (storedHash == hash ||
              (autoInc &&
                  storedHash == null &&
                  kcal != null &&
                  kcal >= autoIncludeMinKcal));
      observations.add(
        NutritionObservation(
          day,
          calories: kcal,
          weightKg: weight,
          complete: complete,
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
