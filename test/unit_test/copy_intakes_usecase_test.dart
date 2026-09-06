import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/tracked_day_data_source.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/usecase/copy_intakes_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';

import '../helpers/fake_hive_db_provider.dart';
import '../helpers/hive_test_setup.dart';

class _ConfigUsecase implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async => const ConfigEntity(
    false,
    false,
    false,
    AppThemeEntity.system,
    dayStartOffsetHours: 6,
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _UnusedKcalGoal implements GetKcalGoalUsecase {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Target tracked day should already exist');
}

class _UnusedMacroGoal implements GetMacroGoalUsecase {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Target tracked day should already exist');
}

MealEntity _meal(String name, double kcal100, double protein100) => MealEntity(
  code: name,
  name: name,
  url: null,
  mealQuantity: '100',
  mealUnit: 'g',
  servingQuantity: null,
  servingUnit: null,
  servingSize: null,
  nutriments: MealNutrimentsEntity(
    energyKcal100: kcal100,
    carbohydrates100: 10,
    fat100: 5,
    proteins100: protein100,
    sugars100: 1,
    saturatedFat100: 1,
    fiber100: 1,
  ),
  source: MealSourceEntity.custom,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Box<IntakeDBO> intakeBox;
  late Box<TrackedDayDBO> trackedBox;
  late IntakeRepository intakeRepository;
  late TrackedDayRepository trackedRepository;
  late CopyIntakesUsecase usecase;

  setUp(() async {
    Hive.init('.');
    registerHiveAdaptersOnce();
    final tag = DateTime.now().microsecondsSinceEpoch;
    intakeBox = await Hive.openBox<IntakeDBO>('copy_intakes_$tag');
    trackedBox = await Hive.openBox<TrackedDayDBO>('copy_tracked_$tag');
    final provider = FakeHiveDBProvider(
      intakeBox: intakeBox,
      trackedDayBox: trackedBox,
    );
    intakeRepository = IntakeRepository(IntakeDataSource(provider));
    trackedRepository = TrackedDayRepository(TrackedDayDataSource(provider));
    usecase = CopyIntakesUsecase(
      intakeRepository,
      trackedRepository,
      _UnusedKcalGoal(),
      _UnusedMacroGoal(),
      _ConfigUsecase(),
    );
  });

  tearDown(() async => Hive.deleteFromDisk());

  test('copies breakfast with fresh ids and exact nutrition totals', () async {
    final yesterday = DateTime(2026, 9, 5);
    final today = DateTime(2026, 9, 6);
    final source = [
      IntakeEntity(
        id: 'eggs-old',
        unit: 'g',
        amount: 150,
        type: IntakeTypeEntity.breakfast,
        meal: _meal('Eggs', 140, 12),
        dateTime: DateTime(2026, 9, 5, 8),
      ),
      IntakeEntity(
        id: 'toast-old',
        unit: 'g',
        amount: 80,
        type: IntakeTypeEntity.breakfast,
        meal: _meal('Toast', 250, 8),
        dateTime: DateTime(2026, 9, 5, 8, 5),
      ),
      IntakeEntity(
        id: 'coffee-old',
        unit: 'ml',
        amount: 250,
        type: IntakeTypeEntity.breakfast,
        meal: _meal('Coffee', 2, 0),
        dateTime: DateTime(2026, 9, 5, 8, 10),
      ),
    ];
    for (final intake in source) {
      await intakeRepository.addIntake(intake);
    }
    await trackedRepository.addNewTrackedDay(today, 2000, 250, 70, 150);

    final result = await usecase.copyDay(
      sourceDay: yesterday,
      destinationDay: today,
      types: {IntakeTypeEntity.breakfast},
    );

    expect(result.intakes, hasLength(3));
    expect(result.intakes.map((i) => i.id).toSet(), hasLength(3));
    expect(
      result.intakes.map((i) => i.id),
      isNot(containsAll(source.map((i) => i.id))),
    );
    expect(result.intakes.map((i) => i.amount), [150, 80, 250]);
    expect(result.intakes.map((i) => i.dateTime.day).toSet(), {today.day});
    expect(
      await intakeRepository.getIntakeByDateAndType(
        IntakeTypeEntity.breakfast,
        yesterday,
        dayStartOffsetHours: 6,
      ),
      hasLength(3),
    );
    final tracked = await trackedRepository.getTrackedDay(today);
    final expectedKcal = source.fold<double>(0, (sum, i) => sum + i.totalKcal);
    expect(tracked!.caloriesTracked, closeTo(expectedKcal, 1e-9));
    expect(
      tracked.proteinTracked,
      closeTo(
        source.fold<double>(0, (sum, i) => sum + i.totalProteinsGram),
        1e-9,
      ),
    );

    await usecase.undo(result);
    expect(
      await intakeRepository.getIntakeByDateAndType(
        IntakeTypeEntity.breakfast,
        today,
        dayStartOffsetHours: 6,
      ),
      isEmpty,
    );
    expect((await trackedRepository.getTrackedDay(today))!.caloriesTracked, 0);
  });

  test('remaps an after-midnight intake inside a 06:00 logical day', () {
    final mapped = CopyIntakesUsecase.remapTimestamp(
      sourceTimestamp: DateTime(2026, 9, 6, 2, 30),
      sourceDay: DateTime(2026, 9, 5),
      destinationDay: DateTime(2026, 9, 10),
      dayStartOffsetMinutes: 360,
    );
    expect(mapped, DateTime(2026, 9, 11, 2, 30));
  });

  test('keeps midnight diary labels on the destination date', () {
    final mapped = CopyIntakesUsecase.remapTimestamp(
      sourceTimestamp: DateTime(2026, 9, 5),
      sourceDay: DateTime(2026, 9, 5),
      destinationDay: DateTime(2026, 9, 10),
      dayStartOffsetMinutes: 360,
    );
    expect(mapped, DateTime(2026, 9, 10));
  });
}
