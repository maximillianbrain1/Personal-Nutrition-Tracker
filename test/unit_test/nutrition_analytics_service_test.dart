import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/weight_log_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/trends/domain/entity/nutrition_analytics.dart';
import 'package:opennutritracker/features/trends/domain/service/nutrition_analytics_service.dart';

DateTime _day(int value) => DateTime(2026, 8, value);

TrackedDayEntity _tracked(
  int day, {
  double calories = 2000,
  double protein = 80,
  double sodium = 2300,
}) => TrackedDayEntity(
  day: _day(day),
  calorieGoal: calories,
  caloriesTracked: 0,
  proteinGoal: protein,
  sodiumGoal: sodium,
);

IntakeEntity _intake(
  String name,
  int day, {
  double protein = 0,
  double calories = 0,
  double carbohydrates = 0,
  double fat = 0,
  double fiber = 0,
  double sodium = 0,
  double saturatedFat = 0,
  double amount = 100,
  int hour = 12,
}) => IntakeEntity(
  id: '$name-$day-$protein',
  unit: 'g',
  amount: amount,
  type: IntakeTypeEntity.lunch,
  dateTime: DateTime(2026, 8, day, hour),
  meal: MealEntity(
    code: name.toLowerCase(),
    name: name,
    url: null,
    mealQuantity: '100',
    mealUnit: 'g',
    servingQuantity: null,
    servingUnit: null,
    servingSize: null,
    nutriments: MealNutrimentsEntity(
      energyKcal100: calories,
      carbohydrates100: carbohydrates,
      fat100: fat,
      proteins100: protein,
      sugars100: 0,
      saturatedFat100: saturatedFat,
      fiber100: fiber,
      sodium100: sodium,
    ),
    source: MealSourceEntity.custom,
  ),
);

void main() {
  const service = NutritionAnalyticsService();

  test('computes exact protein contributions from logged quantities', () {
    final report = service.analyze(
      period: NutritionPeriod(_day(1), _day(2)),
      trackedDays: [_tracked(1), _tracked(2)],
      previousTrackedDays: const [],
      intakes: [
        _intake('Chicken', 1, protein: 50),
        _intake('Yogurt', 1, protein: 20),
        _intake('Eggs', 1, protein: 30),
        _intake('Chicken', 2, protein: 40),
        _intake('Yogurt', 2, protein: 20),
        _intake('Eggs', 2, protein: 20),
      ],
      weightEntries: const [],
    );

    final protein = report.nutrients[AnalyticsNutrient.protein]!;
    expect(protein.total, 180);
    expect(protein.dailyAverage, 90);
    final sources = report.contributions[AnalyticsNutrient.protein]!;
    expect(sources.map((source) => source.foodName), [
      'Chicken',
      'Eggs',
      'Yogurt',
    ]);
    expect(sources.map((source) => source.amount), [90, 50, 40]);
    expect(sources[0].fraction, closeTo(0.5, 1e-10));
    expect(sources[1].fraction, closeTo(50 / 180, 1e-10));
    expect(sources[2].fraction, closeTo(40 / 180, 1e-10));
  });

  test('averages every supported nutrient and derives optional net carbs', () {
    final report = service.analyze(
      period: NutritionPeriod(_day(1), _day(2)),
      trackedDays: [_tracked(1), _tracked(2)],
      previousTrackedDays: const [],
      intakes: [
        _intake(
          'Complete food',
          1,
          amount: 200,
          calories: 100,
          protein: 10,
          carbohydrates: 30,
          fat: 5,
          fiber: 4,
          sodium: 200,
          saturatedFat: 2,
        ),
      ],
      weightEntries: const [],
    );

    expect(report.nutrients[AnalyticsNutrient.calories]!.dailyAverage, 100);
    expect(report.nutrients[AnalyticsNutrient.protein]!.dailyAverage, 10);
    expect(report.nutrients[AnalyticsNutrient.carbohydrates]!.dailyAverage, 30);
    expect(report.nutrients[AnalyticsNutrient.fat]!.dailyAverage, 5);
    expect(report.nutrients[AnalyticsNutrient.fiber]!.dailyAverage, 4);
    expect(report.nutrients[AnalyticsNutrient.sodium]!.dailyAverage, 200);
    expect(report.nutrients[AnalyticsNutrient.saturatedFat]!.dailyAverage, 2);
    expect(report.netCarbsDailyAverage, 26);
  });

  test('averages only tracked days and includes tracked zero days', () {
    final report = service.analyze(
      period: NutritionPeriod(_day(1), _day(3)),
      trackedDays: [_tracked(1), _tracked(3)],
      previousTrackedDays: const [],
      intakes: [_intake('Chicken', 1, protein: 50)],
      weightEntries: const [],
    );

    final protein = report.nutrients[AnalyticsNutrient.protein]!;
    expect(protein.trackedDays, 2);
    expect(protein.dailyAverage, 25);
    expect(report.dailyValues[AnalyticsNutrient.protein]![_day(2)], isNull);
    expect(report.dailyValues[AnalyticsNutrient.protein]![_day(3)], 0);
  });

  test('uses minimum, maximum, and range goal semantics', () {
    final report = service.analyze(
      period: NutritionPeriod(_day(1), _day(2)),
      trackedDays: [_tracked(1), _tracked(2)],
      previousTrackedDays: const [],
      intakes: [
        _intake('Day one', 1, protein: 90, calories: 2100, sodium: 2000),
        _intake('Day two', 2, protein: 70, calories: 2800, sodium: 2600),
      ],
      weightEntries: const [],
    );

    expect(report.nutrients[AnalyticsNutrient.protein]!.goalHitDays, 1);
    expect(report.nutrients[AnalyticsNutrient.sodium]!.goalHitDays, 1);
    expect(report.nutrients[AnalyticsNutrient.calories]!.goalHitDays, 1);
  });

  test('compares daily averages with the analogous previous period', () {
    final report = service.analyze(
      period: NutritionPeriod(_day(8), _day(9)),
      trackedDays: [_tracked(8), _tracked(9)],
      previousTrackedDays: [_tracked(6), _tracked(7)],
      intakes: [
        _intake('Current', 8, protein: 100),
        _intake('Current', 9, protein: 100),
        _intake('Previous', 6, protein: 80),
        _intake('Previous', 7, protein: 80),
      ],
      weightEntries: const [],
    );

    final protein = report.nutrients[AnalyticsNutrient.protein]!;
    expect(protein.previousDailyAverage, 80);
    expect(protein.comparisonDelta, 20);
  });

  test('centralizes descriptive food-log and body-weight energy proxies', () {
    final report = service.analyze(
      period: NutritionPeriod(_day(1), _day(2)),
      trackedDays: [_tracked(1, calories: 2000), _tracked(2, calories: 2000)],
      previousTrackedDays: const [],
      intakes: [
        _intake('Food', 1, calories: 2100),
        _intake('Food', 2, calories: 2100),
      ],
      weightEntries: [
        WeightLogEntity(date: _day(1), weightKg: 80),
        WeightLogEntity(date: _day(2), weightKg: 79),
      ],
    );

    final energy = report.energyBalance;
    expect(energy.averageCalories, 2100);
    expect(energy.estimatedLoggedDifferenceKcal, 200);
    expect(energy.bodyWeightChangeKg, -1);
    expect(energy.approximateBodyWeightEnergyKcal, -7700);
    expect(energy.proxyDifferenceKcal, 7900);
  });

  test('respects the configured logical-day boundary', () {
    final report = service.analyze(
      period: NutritionPeriod(_day(1), _day(1)),
      trackedDays: [_tracked(1)],
      previousTrackedDays: const [],
      intakes: [_intake('Late snack', 2, protein: 20, hour: 2)],
      weightEntries: const [],
      dayStartOffsetMinutes: 6 * 60,
    );

    expect(report.nutrients[AnalyticsNutrient.protein]!.total, 20);
  });
}
