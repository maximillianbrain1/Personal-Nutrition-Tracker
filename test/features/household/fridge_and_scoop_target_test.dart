import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/household/data/fridge_batch_store.dart';
import 'package:opennutritracker/features/household/domain/household_nutrition.dart';

import '../../helpers/fake_hive_db_provider.dart';
import '../../helpers/hive_test_setup.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final chiliNutrients = MealNutrimentsEntity(
    energyKcal100: 160,
    carbohydrates100: 14,
    fat100: 5,
    proteins100: 15,
    sugars100: 3,
    saturatedFat100: 1.5,
    fiber100: 4,
  );

  test('Scoop-to-Target computes exact grams for target protein and kcal', () {
    // 45 g protein at 15 g / 100 g => 300.0 g
    expect(
      HouseholdNutrition.gramsForTargetProtein(chiliNutrients, 45),
      300.0,
    );
    // 400 kcal at 160 kcal / 100 g => 250.0 g
    expect(
      HouseholdNutrition.gramsForTargetKcal(chiliNutrients, 400),
      250.0,
    );
    expect(HouseholdNutrition.gramsForTargetKcal(chiliNutrients, 0), isNull);
  });

  group('FridgeBatchStore', () {
    late Directory dir;
    late Box<String> draftBox;

    setUp(() async {
      registerHiveAdaptersOnce();
      dir = await Directory.systemTemp.createTemp('ont_fridge_test_');
      Hive.init(dir.path);
      draftBox = await Hive.openBox<String>('fridge_draft_test');
    });

    tearDown(() async {
      await Hive.close();
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    });

    test('saves batch, deducts consumed leftovers, and clears when finished', () async {
      final provider = FakeHiveDBProvider(householdDraftBox: draftBox);
      final store = FridgeBatchStore(provider);
      final meal = MealEntity(
        code: 'chili-1',
        name: 'Turkey Chili',
        url: null,
        mealQuantity: '100',
        mealUnit: 'g',
        servingQuantity: 100,
        servingUnit: 'g',
        servingSize: '100 g',
        nutriments: chiliNutrients,
        source: MealSourceEntity.custom,
      );

      final saved = await store.saveBatch(
        meal: meal,
        remainingGrams: 640,
        initialGrams: 1200,
      );
      expect(store.batches, hasLength(1));
      expect(store.batches.single.remainingGrams, 640);

      await store.consumeGrams(saved.id, 300);
      expect(store.batches.single.remainingGrams, 340);

      await store.consumeGrams(saved.id, 340);
      expect(store.batches, isEmpty);
    });
  });
}
