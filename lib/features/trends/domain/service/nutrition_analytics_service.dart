import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/weight_log_entity.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/trends/domain/entity/nutrition_analytics.dart';

class NutritionAnalyticsService {
  const NutritionAnalyticsService();

  NutritionAnalyticsReport analyze({
    required NutritionPeriod period,
    required List<TrackedDayEntity> trackedDays,
    required List<TrackedDayEntity> previousTrackedDays,
    required List<IntakeEntity> intakes,
    required List<WeightLogEntity> weightEntries,
    int dayStartOffsetMinutes = 0,
  }) {
    final currentDays = _dateMap(trackedDays);
    final previousDays = _dateMap(previousTrackedDays);
    final currentIntakes = <IntakeEntity>[];
    final previousIntakes = <IntakeEntity>[];
    for (final intake in intakes) {
      final day = _logicalDay(intake.dateTime, dayStartOffsetMinutes);
      if (currentDays.containsKey(day)) currentIntakes.add(intake);
      if (previousDays.containsKey(day)) previousIntakes.add(intake);
    }

    final currentDaily = _dailyTotals(
      currentDays.keys,
      currentIntakes,
      dayStartOffsetMinutes,
    );
    final previousDaily = _dailyTotals(
      previousDays.keys,
      previousIntakes,
      dayStartOffsetMinutes,
    );
    final summaries = <AnalyticsNutrient, NutrientSummary>{};
    final contributions = <AnalyticsNutrient, List<NutrientContribution>>{};
    for (final nutrient in AnalyticsNutrient.values) {
      summaries[nutrient] = _summary(
        nutrient,
        currentDays,
        previousDays,
        currentDaily,
        previousDaily,
      );
      contributions[nutrient] = _contributions(nutrient, currentIntakes);
    }

    final foods = _foodUsage(currentIntakes);
    final energy = _energyBalance(
      summaries[AnalyticsNutrient.calories]!,
      trackedDays,
      weightEntries.where((entry) {
        final day = _dateOnly(entry.date);
        return period.contains(day);
      }).toList(),
    );
    return NutritionAnalyticsReport(
      period: period,
      nutrients: summaries,
      contributions: contributions,
      foods: foods,
      dailyValues: currentDaily,
      energyBalance: energy,
    );
  }

  Map<DateTime, TrackedDayEntity> _dateMap(List<TrackedDayEntity> days) => {
    for (final day in days) _dateOnly(day.day): day,
  };

  Map<AnalyticsNutrient, Map<DateTime, double>> _dailyTotals(
    Iterable<DateTime> trackedDates,
    List<IntakeEntity> intakes,
    int offsetMinutes,
  ) {
    final result = {
      for (final nutrient in AnalyticsNutrient.values)
        nutrient: {for (final day in trackedDates) day: 0.0},
    };
    for (final intake in intakes) {
      final day = _logicalDay(intake.dateTime, offsetMinutes);
      for (final nutrient in AnalyticsNutrient.values) {
        result[nutrient]![day] =
            (result[nutrient]![day] ?? 0) + _amount(intake, nutrient);
      }
    }
    return result;
  }

  NutrientSummary _summary(
    AnalyticsNutrient nutrient,
    Map<DateTime, TrackedDayEntity> currentDays,
    Map<DateTime, TrackedDayEntity> previousDays,
    Map<AnalyticsNutrient, Map<DateTime, double>> currentDaily,
    Map<AnalyticsNutrient, Map<DateTime, double>> previousDaily,
  ) {
    final current = currentDaily[nutrient]!.values;
    final previous = previousDaily[nutrient]!.values;
    final total = current.fold<double>(0, (sum, value) => sum + value);
    final previousTotal = previous.fold<double>(0, (sum, value) => sum + value);
    final targets = <double>[];
    var hitDays = 0;
    for (final entry in currentDays.entries) {
      final target = _target(entry.value, nutrient);
      if (target == null || target <= 0) continue;
      targets.add(target);
      if (_hitsGoal(
        nutrient,
        currentDaily[nutrient]![entry.key] ?? 0,
        target,
      )) {
        hitDays++;
      }
    }
    return NutrientSummary(
      nutrient: nutrient,
      unit: _unit(nutrient),
      semantics: _semantics(nutrient),
      total: total,
      dailyAverage: currentDays.isEmpty ? 0 : total / currentDays.length,
      targetAverage: targets.isEmpty
          ? null
          : targets.fold<double>(0, (sum, value) => sum + value) /
                targets.length,
      goalHitDays: hitDays,
      goalEligibleDays: targets.length,
      trackedDays: currentDays.length,
      previousTrackedDays: previousDays.length,
      previousDailyAverage: previousDays.isEmpty
          ? 0
          : previousTotal / previousDays.length,
    );
  }

  List<NutrientContribution> _contributions(
    AnalyticsNutrient nutrient,
    List<IntakeEntity> intakes,
  ) {
    final amounts = <String, double>{};
    final names = <String, String>{};
    for (final intake in intakes) {
      final key = _foodKey(intake);
      amounts[key] = (amounts[key] ?? 0) + _amount(intake, nutrient);
      names[key] = intake.meal.name?.trim().isNotEmpty == true
          ? intake.meal.name!.trim()
          : 'Unknown food';
    }
    final total = amounts.values.fold<double>(0, (sum, value) => sum + value);
    if (total <= 0) return const [];
    final result = [
      for (final entry in amounts.entries)
        if (entry.value > 0)
          NutrientContribution(
            foodKey: entry.key,
            foodName: names[entry.key]!,
            amount: entry.value,
            fraction: entry.value / total,
          ),
    ];
    result.sort((a, b) {
      final amountOrder = b.amount.compareTo(a.amount);
      return amountOrder != 0 ? amountOrder : a.foodKey.compareTo(b.foodKey);
    });
    return result;
  }

  List<FoodUsageSummary> _foodUsage(List<IntakeEntity> intakes) {
    final builders = <String, _FoodUsageBuilder>{};
    for (final intake in intakes) {
      final key = _foodKey(intake);
      final builder = builders.putIfAbsent(
        key,
        () => _FoodUsageBuilder(
          key,
          intake.meal.name?.trim().isNotEmpty == true
              ? intake.meal.name!.trim()
              : 'Unknown food',
        ),
      );
      builder.count++;
      builder.amount += intake.amount;
      for (final nutrient in AnalyticsNutrient.values) {
        builder.nutrients[nutrient] =
            (builder.nutrients[nutrient] ?? 0) + _amount(intake, nutrient);
      }
    }
    final result = [
      for (final builder in builders.values)
        FoodUsageSummary(
          foodKey: builder.key,
          foodName: builder.name,
          logCount: builder.count,
          averageAmountG: builder.amount / builder.count,
          nutrientTotals: Map.unmodifiable(builder.nutrients),
        ),
    ];
    result.sort((a, b) {
      final countOrder = b.logCount.compareTo(a.logCount);
      return countOrder != 0 ? countOrder : a.foodKey.compareTo(b.foodKey);
    });
    return result;
  }

  EnergyBalanceSummary _energyBalance(
    NutrientSummary calories,
    List<TrackedDayEntity> days,
    List<WeightLogEntity> weights,
  ) {
    final calorieTargets = days
        .map((day) => day.calorieGoal)
        .where((target) => target > 0)
        .toList();
    final averageTarget = calorieTargets.isEmpty
        ? null
        : calorieTargets.reduce((a, b) => a + b) / calorieTargets.length;
    final loggedDifference = averageTarget == null
        ? null
        : (calories.dailyAverage - averageTarget) * calories.trackedDays;
    weights.sort((a, b) => a.date.compareTo(b.date));
    final startWeight = weights.isEmpty ? null : weights.first.weightKg;
    final endWeight = weights.isEmpty ? null : weights.last.weightKg;
    final change = weights.length < 2 ? null : endWeight! - startWeight!;
    final equivalent = change == null
        ? null
        : change * EnergyBalanceSummary.approximateKcalPerKgBodyMass;
    return EnergyBalanceSummary(
      averageCalories: calories.dailyAverage,
      averageCalorieTarget: averageTarget,
      estimatedLoggedDifferenceKcal: loggedDifference,
      startWeightKg: startWeight,
      endWeightKg: endWeight,
      bodyWeightChangeKg: change,
      approximateBodyWeightEnergyKcal: equivalent,
      proxyDifferenceKcal: loggedDifference == null || equivalent == null
          ? null
          : loggedDifference - equivalent,
    );
  }

  double _amount(IntakeEntity intake, AnalyticsNutrient nutrient) {
    final per100 = _per100(intake.meal.nutriments, nutrient) ?? 0;
    return per100 * intake.amount / 100;
  }

  double? _per100(MealNutrimentsEntity value, AnalyticsNutrient nutrient) =>
      switch (nutrient) {
        AnalyticsNutrient.calories => value.energyKcal100,
        AnalyticsNutrient.protein => value.proteins100,
        AnalyticsNutrient.carbohydrates => value.carbohydrates100,
        AnalyticsNutrient.fat => value.fat100,
        AnalyticsNutrient.fiber => value.fiber100,
        AnalyticsNutrient.sodium => value.sodium100,
        AnalyticsNutrient.saturatedFat => value.saturatedFat100,
      };

  double? _target(TrackedDayEntity day, AnalyticsNutrient nutrient) =>
      switch (nutrient) {
        AnalyticsNutrient.calories => day.calorieGoal,
        AnalyticsNutrient.protein => day.proteinGoal,
        AnalyticsNutrient.carbohydrates => day.carbsGoal,
        AnalyticsNutrient.fat => day.fatGoal,
        AnalyticsNutrient.fiber => day.fibreGoal,
        AnalyticsNutrient.sodium => day.sodiumGoal,
        AnalyticsNutrient.saturatedFat => day.satFatGoal,
      };

  bool _hitsGoal(AnalyticsNutrient nutrient, double value, double target) =>
      switch (_semantics(nutrient)) {
        NutrientGoalSemantics.minimum => value >= target,
        NutrientGoalSemantics.maximum => value <= target,
        NutrientGoalSemantics.targetRange =>
          nutrient == AnalyticsNutrient.calories
              ? value > target - TrackedDayEntity.maxKcalDifferenceUnderGoal &&
                    value < target + TrackedDayEntity.maxKcalDifferenceOverGoal
              : value >= target * 0.9 && value <= target * 1.1,
      };

  NutrientGoalSemantics _semantics(AnalyticsNutrient nutrient) =>
      switch (nutrient) {
        AnalyticsNutrient.protein ||
        AnalyticsNutrient.fiber => NutrientGoalSemantics.minimum,
        AnalyticsNutrient.sodium ||
        AnalyticsNutrient.saturatedFat => NutrientGoalSemantics.maximum,
        _ => NutrientGoalSemantics.targetRange,
      };

  String _unit(AnalyticsNutrient nutrient) => switch (nutrient) {
    AnalyticsNutrient.calories => 'kcal',
    AnalyticsNutrient.sodium => 'mg',
    _ => 'g',
  };

  String _foodKey(IntakeEntity intake) =>
      '${intake.meal.source.name}:${intake.meal.code ?? intake.meal.name?.trim().toLowerCase() ?? ''}';

  DateTime _logicalDay(DateTime value, int offsetMinutes) {
    if (value.hour == 0 &&
        value.minute == 0 &&
        value.second == 0 &&
        value.millisecond == 0 &&
        value.microsecond == 0) {
      return _dateOnly(value);
    }
    return DayBoundaryCalc.logicalDayOfMinutes(value, offsetMinutes);
  }

  DateTime _dateOnly(DateTime value) =>
      DateTime(value.year, value.month, value.day);
}

class _FoodUsageBuilder {
  final String key;
  final String name;
  int count = 0;
  double amount = 0;
  final Map<AnalyticsNutrient, double> nutrients = {};

  _FoodUsageBuilder(this.key, this.name);
}
