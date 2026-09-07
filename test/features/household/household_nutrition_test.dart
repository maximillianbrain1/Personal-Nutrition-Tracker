import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/household/domain/household_nutrition.dart';

void main() {
  test('scales every supported nutrient independently by cooked grams', () {
    const nutrients = MealNutrimentsEntity(
      energyKcal100: 200,
      carbohydrates100: 20,
      fat100: 10,
      proteins100: 5,
      sugars100: 4,
      saturatedFat100: 3,
      fiber100: 2,
      monounsaturatedFat100: 1,
      polyunsaturatedFat100: 2,
      transFat100: .1,
      cholesterol100: 8,
      sodium100: 9,
      potassium100: 10,
      magnesium100: 11,
      calcium100: 12,
      iron100: 13,
      zinc100: 14,
      phosphorus100: 15,
      vitaminA100: 16,
      vitaminC100: 17,
      vitaminD100: 18,
      vitaminB6100: 19,
      vitaminB12100: 20,
      niacin100: 21,
    );

    final max = HouseholdNutrition.forGrams(nutrients, 400);
    final diana = HouseholdNutrition.forGrams(nutrients, 250);

    expect(max.energyKcal, 800);
    expect(diana.energyKcal, 500);
    expect(max.carbohydrates, 80);
    expect(max.fat, 40);
    expect(max.proteins, 20);
    expect(max.sugars, 16);
    expect(max.saturatedFat, 12);
    expect(max.fiber, 8);
    expect(max.monounsaturatedFat, 4);
    expect(max.polyunsaturatedFat, 8);
    expect(max.transFat, .4);
    expect(max.cholesterol, 32);
    expect(max.sodium, 36);
    expect(max.potassium, 40);
    expect(max.magnesium, 44);
    expect(max.calcium, 48);
    expect(max.iron, 52);
    expect(max.zinc, 56);
    expect(max.phosphorus, 60);
    expect(max.vitaminA, 64);
    expect(max.vitaminC, 68);
    expect(max.vitaminD, 72);
    expect(max.vitaminB6, 76);
    expect(max.vitaminB12, 80);
    expect(max.niacin, 84);
  });
}
