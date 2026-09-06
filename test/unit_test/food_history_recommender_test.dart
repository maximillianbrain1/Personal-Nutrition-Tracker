import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/util/food_history_recommender.dart';

MealEntity _meal(String name) => MealEntity(
  code: name.toLowerCase().replaceAll(' ', '-'),
  name: name,
  url: null,
  mealQuantity: '100',
  mealUnit: 'g',
  servingQuantity: null,
  servingUnit: null,
  servingSize: null,
  nutriments: MealNutrimentsEntity.empty(),
  source: MealSourceEntity.custom,
);

List<IntakeEntity> _logs(
  MealEntity meal,
  IntakeTypeEntity type,
  int count,
  DateTime now, {
  double amount = 100,
  double? outlier,
}) => List.generate(
  count,
  (index) => IntakeEntity(
    id: '${meal.code}-$index',
    unit: 'g',
    amount: index == 0 && outlier != null ? outlier : amount,
    type: type,
    meal: meal,
    dateTime: now
        .subtract(Duration(days: index + 1))
        .copyWith(
          hour: switch (type) {
            IntakeTypeEntity.breakfast => 8,
            IntakeTypeEntity.lunch => 13,
            IntakeTypeEntity.dinner => 19,
            IntakeTypeEntity.snack => 16,
          },
        ),
  ),
);

void main() {
  const recommender = FoodHistoryRecommender();
  final now = DateTime(2026, 9, 6, 8);
  final eggs = _meal('Eggs');
  final yogurt = _meal('Greek yogurt');
  final chicken = _meal('Chicken');
  final rice = _meal('Rice');
  late List<IntakeEntity> fixture;

  setUp(() {
    fixture = [
      ..._logs(eggs, IntakeTypeEntity.breakfast, 12, now, amount: 150),
      ..._logs(
        yogurt,
        IntakeTypeEntity.breakfast,
        10,
        now,
        amount: 185,
        outlier: 1000,
      ),
      ..._logs(chicken, IntakeTypeEntity.lunch, 9, now, amount: 140),
      ..._logs(rice, IntakeTypeEntity.dinner, 9, now, amount: 200),
    ];
  });

  test('breakfast strongly favors eggs and yogurt', () {
    final result = recommender.build(
      history: fixture,
      targetType: IntakeTypeEntity.breakfast,
      favoriteKeys: const {},
      now: now,
    );
    expect(result.suggested.take(2).map((item) => item.meal.name).toSet(), {
      'Eggs',
      'Greek yogurt',
    });
  });

  test('dinner ranking is materially different from breakfast', () {
    final breakfast = recommender.build(
      history: fixture,
      targetType: IntakeTypeEntity.breakfast,
      favoriteKeys: const {},
      now: now,
    );
    final dinner = recommender.build(
      history: fixture,
      targetType: IntakeTypeEntity.dinner,
      favoriteKeys: const {},
      now: now.copyWith(hour: 19),
    );
    expect(
      breakfast.suggested.first.meal.name,
      isNot(dinner.suggested.first.meal.name),
    );
    expect(dinner.suggested.first.meal.name, 'Rice');
  });

  test('usual quantity is the contextual median and ignores an outlier', () {
    final result = recommender.build(
      history: fixture,
      targetType: IntakeTypeEntity.breakfast,
      favoriteKeys: const {},
      now: now,
    );
    final item = result.suggested.singleWhere(
      (suggestion) => suggestion.meal.name == 'Greek yogurt',
    );
    expect(item.usualBaseAmount, 185);
    expect(item.usualUnit, 'g');
  });

  test('favorites are persisted as a separate deduplicated section', () {
    final key = mealHistoryKey(eggs);
    final result = recommender.build(
      history: fixture,
      targetType: IntakeTypeEntity.breakfast,
      favoriteKeys: {key},
      now: now,
    );
    expect(result.favorites.single.key, key);
    expect(result.suggested.any((item) => item.key == key), isFalse);
    expect(result.recent.any((item) => item.key == key), isFalse);
  });
}
