import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/dbo/weight_log_dbo.dart';
import 'package:opennutritracker/core/data/dbo/water_intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/features/health_sync/wellness_repository.dart';
import 'package:opennutritracker/features/health_sync/wellness_export.dart';
import '../fixture/physical_activity_entity_fixtures.dart';
import '../helpers/hive_test_setup.dart';
import '../helpers/wellness_fixture.dart';

class _ExportDB extends WellnessTestDB {
  late Box<WeightLogDBO> weights;
  late Box<WaterIntakeDBO> water;
  late Box<IntakeDBO> meals;
  late Box<UserActivityDBO> workouts;
  @override
  Box<WeightLogDBO> get weightLogBox => weights;
  @override
  Box<WaterIntakeDBO> get waterIntakeBox => water;
  @override
  Box<IntakeDBO> get intakeBox => meals;
  @override
  Box<UserActivityDBO> get userActivityBox => workouts;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late _ExportDB db;
  late WellnessRepository repo;
  late List<MethodCall> calls;
  Completer<void>? barrier;
  bool fail = false;
  setUp(() async {
    registerHiveAdaptersOnce();
    directory = await Directory.systemTemp.createTemp('health-export');
    Hive.init(directory.path);
    db = _ExportDB()
      ..box = await Hive.openBox<String>('wellness')
      ..weights = await Hive.openBox<WeightLogDBO>('weights')
      ..water = await Hive.openBox<WaterIntakeDBO>('water')
      ..meals = await Hive.openBox<IntakeDBO>('meals')
      ..workouts = await Hive.openBox<UserActivityDBO>('workouts');
    repo = WellnessRepository(db, WellnessFixtureService());
    calls = [];
    barrier = null;
    fail = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(WellnessExport.channel, (call) async {
          calls.add(call);
          await barrier?.future;
          if (fail) throw PlatformException(code: 'denied');
          return call.method == 'authorize' ? true : null;
        });
    await db.weights.put(
      'a',
      WeightLogDBO(date: DateTime(2026, 10, 1), weightKg: 80),
    );
  });
  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(WellnessExport.channel, null);
    await Hive.close();
    await directory.delete(recursive: true);
  });
  test(
    'disabled export does not request or write; independent of read consent',
    () async {
      await repo.exporter.exportNow();
      expect(calls, isEmpty);
      await repo.exporter.setDomains(['weight']);
      expect(repo.enabled, isFalse);
      await repo.exporter.exportNow();
      expect(calls.single.method, 'upsert');
    },
  );
  test(
    'repeated export skips unchanged; edits replace stable identity; deletion targets ID',
    () async {
      await repo.exporter.setDomains(['weight']);
      await repo.exporter.exportNow();
      final first = Map.from(calls.single.arguments as Map);
      await repo.exporter.exportNow();
      expect(calls.length, 1);
      await db.weights.put(
        'a',
        WeightLogDBO(date: DateTime(2026, 10, 1), weightKg: 81),
      );
      await repo.exporter.exportNow();
      expect((calls.last.arguments as Map)['id'], first['id']);
      expect(
        (calls.last.arguments as Map)['revision'],
        greaterThan(first['revision'] as int),
      );
      await db.weights.clear();
      await repo.exporter.exportNow();
      expect(calls.last.method, 'delete');
      expect((calls.last.arguments as Map)['id'], first['id']);
    },
  );
  test('denied write does not advance ledger; retry uses same ID', () async {
    await repo.exporter.setDomains(['weight']);
    fail = true;
    await expectLater(
      repo.exporter.exportNow(),
      throwsA(isA<PlatformException>()),
    );
    expect(repo.state['exportLedger'], isNull);
    final id = (calls.single.arguments as Map)['id'];
    fail = false;
    await repo.exporter.exportNow();
    expect((calls.last.arguments as Map)['id'], id);
  });
  test(
    'disable or profile switch during write prevents subsequent records and ledger writes',
    () async {
      await db.weights.put(
        'b',
        WeightLogDBO(date: DateTime(2026, 10, 2), weightKg: 82),
      );
      await repo.exporter.setDomains(['weight']);
      barrier = Completer<void>();
      final pending = repo.exporter.exportNow();
      await Future<void>.delayed(Duration.zero);
      await repo.exporter.setDomains([]);
      barrier!.complete();
      await pending;
      expect(calls.length, 1);
      expect(repo.state['exportLedger'], isNull);
      barrier = null;
      calls.clear();
      await repo.exporter.setDomains(['weight']);
      barrier = Completer<void>();
      final next = repo.exporter.exportNow();
      await Future<void>.delayed(Duration.zero);
      db.profile = 'b';
      db.box = await Hive.openBox<String>('profile-b');
      barrier!.complete();
      await next;
      expect(repo.state, isEmpty);
      expect(calls.length, 1);
    },
  );
  test('imported workouts never echo back and hydration uses liters', () async {
    await db.water.put(
      'w',
      WaterIntakeDBO(id: 'w', dateTime: DateTime(2026, 10, 1), amountMl: 250),
    );
    for (final id in ['manual', 'imported']) {
      await db.workouts.put(
        id,
        UserActivityDBO.fromUserActivityEntity(
          UserActivityEntity(
            id,
            60,
            400,
            DateTime(2026, 10, 1),
            PhysicalActivityFixtures.moderateBicycling,
            externalId: id == 'imported' ? 'health-123' : null,
          ),
        ),
      );
    }
    final records = repo.exporter.records(['water', 'workout'], db.profile);
    expect(records.length, 2);
    expect(records.first['value'], .25);
    expect(records.last['id'], contains('manual'));
    expect(
      (records.last['end'] as int) - (records.last['start'] as int),
      3600000,
    );
  });
  test(
    'clearing wearable summaries retains independent export consent and ledger',
    () async {
      await repo.exporter.setDomains(['weight']);
      await repo.exporter.exportNow();
      final ledger = repo.state['exportLedger'];
      await repo.clear();
      expect(repo.enabled, isFalse);
      expect(repo.state['exportDomains'], ['weight']);
      expect(repo.state['exportLedger'], ledger);
    },
  );
  test(
    'nutrition scales actual nutrients and leaves unknown values absent',
    () async {
      const meal = MealEntity(
        code: 'partial',
        name: 'Partial food',
        url: null,
        mealQuantity: null,
        mealUnit: 'g',
        servingQuantity: null,
        servingUnit: null,
        servingSize: null,
        source: MealSourceEntity.custom,
        nutriments: MealNutrimentsEntity(
          energyKcal100: 200,
          carbohydrates100: null,
          fat100: 0,
          proteins100: 10,
          sugars100: null,
          saturatedFat100: null,
          fiber100: 5,
          sodium100: .4,
        ),
      );
      final intake = IntakeEntity(
        id: 'n1',
        unit: 'g',
        amount: 150,
        type: IntakeTypeEntity.lunch,
        meal: meal,
        dateTime: DateTime(2026, 10, 1),
      );
      await db.meals.put('n1', IntakeDBO.fromIntakeEntity(intake));
      final record = repo.exporter.records(['nutrition'], db.profile).single;
      expect(record['energy'], 300);
      expect(record['protein'], 15);
      expect(record['fat'], 0);
      expect(record['fiber'], 7.5);
      expect(record['sodium'], closeTo(.6, .0001));
      expect(record.containsKey('carbs'), isFalse);
      expect(record.containsKey('sugar'), isFalse);
    },
  );
}
