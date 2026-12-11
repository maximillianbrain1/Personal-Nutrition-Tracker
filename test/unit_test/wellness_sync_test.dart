import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:health/health.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/features/health_sync/wellness_repository.dart';
import 'package:opennutritracker/features/health_sync/wellness_service.dart';

class _DB extends Fake implements HiveDBProvider {
  String profile = 'a';
  late Box<String> box;
  @override
  String get activeProfileId => profile;
  @override
  Box<String> get wellnessBox => box;
}

class _Service extends Fake implements WellnessService {
  int calls = 0;
  Completer<void>? barrier;
  bool fail = false;
  int steps = 100;
  @override
  Future<Map<String, dynamic>> readDay(DateTime day, DateTime now) async {
    calls++;
    await barrier?.future;
    if (fail) throw StateError('permission revoked');
    return {'day': day.toIso8601String(), 'steps': steps};
  }
}

class _Health extends Fake implements Health {
  final queried = <HealthDataType>[];
  @override
  Future<void> configure() async {}
  @override
  Future<bool?> hasPermissions(
    List<HealthDataType> types, {
    List<HealthDataAccess>? permissions,
  }) async => !types.contains(HealthDataType.WEIGHT);
  @override
  Future<List<HealthDataPoint>> getHealthDataFromTypes({
    required List<HealthDataType> types,
    required DateTime startTime,
    required DateTime endTime,
    List<RecordingMethod> recordingMethodsToFilter = const [],
    Map<HealthDataType, HealthDataUnit>? preferredUnits,
  }) async {
    queried.addAll(types);
    return [];
  }

  @override
  Future<int?> getTotalStepsInInterval(
    DateTime startTime,
    DateTime endTime, {
    bool includeManualEntry = true,
  }) async => 456;
}

HealthDataPoint point(
  HealthDataType type,
  DateTime start,
  DateTime end, {
  num value = 1,
  HealthDataUnit unit = HealthDataUnit.MINUTE,
}) => HealthDataPoint(
  uuid: '$type-$start-$value',
  value: NumericHealthValue(numericValue: value),
  type: type,
  unit: unit,
  dateFrom: start,
  dateTo: end,
  sourcePlatform: HealthPlatformType.appleHealth,
  sourceDeviceId: 'watch',
  sourceId: 'watch',
  sourceName: 'Watch',
);

void main() {
  test(
    'partial grants retain other categories and the aggregate step total',
    () async {
      final health = _Health();
      final day = DateTime(2026, 10, 25);
      final summary = await WellnessService(
        health,
      ).readDay(day, day.add(const Duration(hours: 12)));
      expect(summary['steps'], 456);
      expect(health.queried, isNot(contains(HealthDataType.WEIGHT)));
      expect(health.queried, contains(HealthDataType.HEART_RATE));
      expect(health.queried, contains(HealthDataType.SLEEP_REM));
    },
  );

  test('sleep unions stages and writers, clips midnight, excludes awake', () {
    final day = DateTime(2026, 10, 25);
    final summary = WellnessService.summarize(
      [
        point(
          HealthDataType.SLEEP_ASLEEP,
          day.subtract(const Duration(hours: 1)),
          day.add(const Duration(hours: 4)),
        ),
        point(
          HealthDataType.SLEEP_DEEP,
          day,
          day.add(const Duration(hours: 2)),
        ),
        point(
          HealthDataType.SLEEP_REM,
          day.add(const Duration(hours: 3)),
          day.add(const Duration(hours: 5)),
        ),
        point(
          HealthDataType.SLEEP_AWAKE,
          day.add(const Duration(hours: 6)),
          day.add(const Duration(hours: 7)),
        ),
      ],
      day,
      day.add(const Duration(days: 1)),
    );
    expect(summary['sleepMinutes'], 300);
  });

  test('latest valid weight and heart averages, missing values stay null', () {
    final day = DateTime(2026, 10, 25);
    final summary = WellnessService.summarize(
      [
        point(
          HealthDataType.WEIGHT,
          day,
          day,
          value: 80,
          unit: HealthDataUnit.KILOGRAM,
        ),
        point(
          HealthDataType.WEIGHT,
          day.add(const Duration(hours: 1)),
          day.add(const Duration(hours: 1)),
          value: 81,
          unit: HealthDataUnit.KILOGRAM,
        ),
        point(
          HealthDataType.WEIGHT,
          day.add(const Duration(hours: 2)),
          day.add(const Duration(hours: 2)),
          value: double.nan,
          unit: HealthDataUnit.KILOGRAM,
        ),
        point(HealthDataType.HEART_RATE, day, day, value: 60),
        point(HealthDataType.HEART_RATE, day, day, value: 80),
        point(HealthDataType.HEART_RATE, day, day, value: -10),
      ],
      day,
      day.add(const Duration(days: 1)),
    );
    expect(summary['weightKg'], 81);
    expect(summary['heartRate'], 70);
    expect(summary['restingHeartRate'], isNull);
    expect(summary['sleepMinutes'], isNull);
  });

  group('profile-scoped sync', () {
    late Directory directory;
    late _DB db;
    late _Service service;
    late WellnessRepository repository;
    setUp(() async {
      directory = await Directory.systemTemp.createTemp('wellness-test');
      Hive.init(directory.path);
      db = _DB()..box = await Hive.openBox<String>('metrics');
      service = _Service();
      repository = WellnessRepository(db, service);
    });
    tearDown(() async {
      await Hive.close();
      await directory.delete(recursive: true);
    });
    test(
      'opt-out performs no reads; refresh replaces rather than adds',
      () async {
        await repository.sync();
        expect(service.calls, 0);
        await repository.setEnabled(true);
        await repository.sync();
        expect(repository.days.length, 31);
        await repository.sync();
        expect(service.calls, 31);
        await repository.sync(force: true);
        expect(repository.days.length, 31);
        expect(repository.days.first['steps'], 100);
      },
    );
    test(
      'midnight ignores debounce; late corrections replace; old history retained',
      () async {
        var now = DateTime(2026, 10, 25, 23, 58);
        WellnessRepository.clock = () => now;
        addTearDown(() => WellnessRepository.clock = DateTime.now);
        await repository.setEnabled(true);
        await repository.sync();
        service.steps = 250;
        now = DateTime(2026, 10, 26, 0, 1);
        await repository.sync();
        expect(service.calls, 62);
        expect(repository.days.length, 32);
        expect(repository.days.first['steps'], 250);
        expect(repository.days.last['steps'], 100);
        await repository.syncHistory(DateTime(2026, 9, 1), 7);
        expect(repository.days.length, 39);
        expect(repository.days.first['steps'], 250);
      },
    );
    test(
      'source and goal edits during a read survive snapshot replacement',
      () async {
        await repository.setEnabled(true);
        service.barrier = Completer<void>();
        final pending = repository.sync();
        await Future<void>.delayed(Duration.zero);
        await repository.setSource('watch');
        await repository.setStepGoal(8000);
        service.barrier!.complete();
        await pending;
        expect(repository.state['source'], 'watch');
        expect(repository.state['stepGoal'], 8000);
        await repository.hideWeight(DateTime(2026, 10, 25));
        await repository.sync(force: true);
        expect(repository.state['hiddenWeights'], ['2026-10-25']);
      },
    );
    test('clearing during reads invalidates pending snapshots', () async {
      await repository.setEnabled(true);
      service.barrier = Completer<void>();
      final pending = repository.sync();
      await Future<void>.delayed(Duration.zero);
      await repository.clear();
      service.barrier!.complete();
      await pending;
      expect(repository.days, isEmpty);
      expect(repository.enabled, isFalse);
    });
    test(
      'disabling while reading prevents the pending result from saving',
      () async {
        await repository.setEnabled(true);
        service.barrier = Completer<void>();
        final sync = repository.sync();
        await Future<void>.delayed(Duration.zero);
        await repository.setEnabled(false);
        service.barrier!.complete();
        await sync;
        expect(repository.enabled, isFalse);
        expect(repository.days, isEmpty);
      },
    );
    test('profile switch abandons pending data', () async {
      await repository.setEnabled(true);
      service.barrier = Completer<void>();
      final sync = repository.sync();
      await Future<void>.delayed(Duration.zero);
      db.profile = 'b';
      db.box = await Hive.openBox<String>('other-profile');
      service.barrier!.complete();
      await sync;
      expect(repository.enabled, isFalse);
      expect(repository.days, isEmpty);
    });
    test('failed refresh retains cached data and watermark', () async {
      await repository.setEnabled(true);
      await repository.sync();
      final before = repository.state;
      service.fail = true;
      await expectLater(repository.sync(force: true), throwsStateError);
      expect(repository.state, before);
      await repository.clear();
      expect(repository.days, isEmpty);
      expect(repository.enabled, isFalse);
    });
  });
}
