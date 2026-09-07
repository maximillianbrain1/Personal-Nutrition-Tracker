import 'package:equatable/equatable.dart';

enum AnalyticsNutrient {
  calories,
  protein,
  carbohydrates,
  fat,
  fiber,
  sodium,
  saturatedFat,
}

enum NutrientGoalSemantics { minimum, maximum, targetRange }

class NutritionPeriod extends Equatable {
  final DateTime start;
  final DateTime end;

  NutritionPeriod(DateTime start, DateTime end)
    : start = DateTime(start.year, start.month, start.day),
      end = DateTime(end.year, end.month, end.day);

  int get dayCount => end.difference(start).inDays + 1;

  NutritionPeriod get previous {
    final previousEnd = start.subtract(const Duration(days: 1));
    return NutritionPeriod(
      previousEnd.subtract(Duration(days: dayCount - 1)),
      previousEnd,
    );
  }

  bool contains(DateTime day) => !day.isBefore(start) && !day.isAfter(end);

  @override
  List<Object?> get props => [start, end];
}

class NutrientSummary extends Equatable {
  final AnalyticsNutrient nutrient;
  final String unit;
  final NutrientGoalSemantics semantics;
  final double total;
  final double dailyAverage;
  final double? targetAverage;
  final int goalHitDays;
  final int goalEligibleDays;
  final int trackedDays;
  final int previousTrackedDays;
  final double previousDailyAverage;

  const NutrientSummary({
    required this.nutrient,
    required this.unit,
    required this.semantics,
    required this.total,
    required this.dailyAverage,
    required this.targetAverage,
    required this.goalHitDays,
    required this.goalEligibleDays,
    required this.trackedDays,
    required this.previousTrackedDays,
    required this.previousDailyAverage,
  });

  double get comparisonDelta => dailyAverage - previousDailyAverage;
  double? get goalHitFraction =>
      goalEligibleDays == 0 ? null : goalHitDays / goalEligibleDays;

  @override
  List<Object?> get props => [
    nutrient,
    unit,
    semantics,
    total,
    dailyAverage,
    targetAverage,
    goalHitDays,
    goalEligibleDays,
    trackedDays,
    previousTrackedDays,
    previousDailyAverage,
  ];
}

class NutrientContribution extends Equatable {
  final String foodKey;
  final String foodName;
  final double amount;
  final double fraction;

  const NutrientContribution({
    required this.foodKey,
    required this.foodName,
    required this.amount,
    required this.fraction,
  });

  @override
  List<Object?> get props => [foodKey, foodName, amount, fraction];
}

class FoodUsageSummary extends Equatable {
  final String foodKey;
  final String foodName;
  final int logCount;
  final double averageAmountG;
  final Map<AnalyticsNutrient, double> nutrientTotals;

  const FoodUsageSummary({
    required this.foodKey,
    required this.foodName,
    required this.logCount,
    required this.averageAmountG,
    required this.nutrientTotals,
  });

  @override
  List<Object?> get props => [
    foodKey,
    foodName,
    logCount,
    averageAmountG,
    nutrientTotals,
  ];
}

class EnergyBalanceSummary extends Equatable {
  /// A documented approximation, not a physiological claim. Kept here so a
  /// future evidence/config update changes one value rather than UI magic.
  static const approximateKcalPerKgBodyMass = 7700.0;

  final double averageCalories;
  final double? averageCalorieTarget;
  final double? estimatedLoggedDifferenceKcal;
  final double? startWeightKg;
  final double? endWeightKg;
  final double? bodyWeightChangeKg;
  final double? approximateBodyWeightEnergyKcal;
  final double? proxyDifferenceKcal;

  const EnergyBalanceSummary({
    required this.averageCalories,
    required this.averageCalorieTarget,
    required this.estimatedLoggedDifferenceKcal,
    required this.startWeightKg,
    required this.endWeightKg,
    required this.bodyWeightChangeKg,
    required this.approximateBodyWeightEnergyKcal,
    required this.proxyDifferenceKcal,
  });

  @override
  List<Object?> get props => [
    averageCalories,
    averageCalorieTarget,
    estimatedLoggedDifferenceKcal,
    startWeightKg,
    endWeightKg,
    bodyWeightChangeKg,
    approximateBodyWeightEnergyKcal,
    proxyDifferenceKcal,
  ];
}

class NutritionAnalyticsReport extends Equatable {
  final NutritionPeriod period;
  final Map<AnalyticsNutrient, NutrientSummary> nutrients;
  final Map<AnalyticsNutrient, List<NutrientContribution>> contributions;
  final List<FoodUsageSummary> foods;
  final Map<AnalyticsNutrient, Map<DateTime, double>> dailyValues;
  final EnergyBalanceSummary energyBalance;

  const NutritionAnalyticsReport({
    required this.period,
    required this.nutrients,
    required this.contributions,
    required this.foods,
    required this.dailyValues,
    required this.energyBalance,
  });

  double? get netCarbsDailyAverage {
    final carbs = nutrients[AnalyticsNutrient.carbohydrates];
    final fiber = nutrients[AnalyticsNutrient.fiber];
    if (carbs == null ||
        fiber == null ||
        carbs.total <= 0 ||
        fiber.total <= 0) {
      return null;
    }
    final difference = carbs.dailyAverage - fiber.dailyAverage;
    return difference < 0 ? 0 : difference;
  }

  @override
  List<Object?> get props => [
    period,
    nutrients,
    contributions,
    foods,
    dailyValues,
    energyBalance,
  ];
}
