import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_type_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_nutriments_dbo.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/weight_log_entity.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/domain/usecase/get_weight_log_usecase.dart';
import 'tracking_fixture.dart';

class AdaptiveTestDB extends TrackingTestDB {
  late Box<IntakeDBO> foods;
  @override
  Box<IntakeDBO> get intakeBox => foods;
}

class AdaptiveConfig extends Fake implements ConfigRepository {
  ConfigEntity value = const ConfigEntity(
    false,
    false,
    false,
    AppThemeEntity.system,
  );
  @override
  Future<ConfigEntity> getConfig() async => value;
}

class AdaptiveWeights extends Fake implements GetWeightLogUsecase {
  List<WeightLogEntity> entries = [];
  @override
  Future<List<WeightLogEntity>> getAllEntries() async => entries.toList();
}

IntakeDBO adaptiveFood(
  DateTime date, {
  double amount = 2500,
  double? energy = 100,
}) => IntakeDBO(
  id: 'food-${date.toIso8601String()}',
  unit: 'g',
  amount: amount,
  type: IntakeTypeDBO.lunch,
  dateTime: date,
  meal: MealDBO(
    code: 'qa',
    name: 'Synthetic test food',
    brands: null,
    thumbnailImageUrl: null,
    mainImageUrl: null,
    url: null,
    mealQuantity: '100',
    mealUnit: 'g',
    servingQuantity: 100,
    servingUnit: 'g',
    servingSize: '100g',
    source: MealSourceDBO.custom,
    nutriments: MealNutrimentsDBO(
      energyKcal100: energy,
      carbohydrates100: 10,
      fat100: 5,
      proteins100: 5,
      sugars100: 0,
      saturatedFat100: 0,
      fiber100: 0,
    ),
  ),
);
