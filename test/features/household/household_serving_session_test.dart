import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/dbo/profile_dbo.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/household/domain/entity/household_serving_session.dart';

void main() {
  ProfileEntity profile(String id) => ProfileEntity(
    id: id,
    name: id,
    createdAt: DateTime(2026),
    boxSuffix: id,
    isHouseholdMember: true,
  );

  const meal = MealEntity(
    code: 'chicken-rice',
    name: 'Chicken Rice',
    url: null,
    mealQuantity: '1187',
    mealUnit: 'g',
    servingQuantity: null,
    servingUnit: 'g',
    servingSize: null,
    nutriments: MealNutrimentsEntity(
      energyKcal100: 192.7548,
      carbohydrates100: 20,
      fat100: 4,
      proteins100: 15,
      sugars100: 1,
      saturatedFat100: 1,
      fiber100: 2,
    ),
    source: MealSourceEntity.recipe,
  );

  test(
    'supports multiple manual and scale portions and computes leftovers',
    () {
      final session = HouseholdServingSession(
        id: 'session',
        meal: meal,
        mealType: IntakeTypeEntity.dinner,
        dateTime: DateTime(2026, 9, 7, 18, 30),
        batchWeightGrams: 1187,
        servings: [
          HouseholdServing(
            profile: profile('Max'),
            grams: 428.2,
            source: HouseholdQuantitySource.scale,
          ),
          HouseholdServing(
            profile: profile('Diana'),
            grams: 286.9,
            source: HouseholdQuantitySource.manual,
          ),
          HouseholdServing(
            profile: profile('Guest'),
            grams: 50,
            source: HouseholdQuantitySource.manual,
          ),
        ],
        status: HouseholdServingSessionStatus.ready,
      );

      expect(session.servings, hasLength(3));
      expect(session.totalPortionedGrams, closeTo(765.1, 0.0001));
      expect(session.remainingGrams, closeTo(421.9, 0.0001));
      expect(session.dateTime, DateTime(2026, 9, 7, 18, 30));
    },
  );

  test('an old profile record migrates to non-member without duplication', () {
    final old = ProfileDBO(
      id: 'old',
      name: 'Existing profile',
      createdAt: DateTime(2025),
      boxSuffix: '',
    );

    final entity = ProfileEntity.fromProfileDBO(old);

    expect(entity.isHouseholdMember, isFalse);
    expect(entity.id, 'old');
    expect(entity.boxSuffix, isEmpty);
  });
}
