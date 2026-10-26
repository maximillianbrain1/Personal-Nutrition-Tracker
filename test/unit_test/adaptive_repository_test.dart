import 'dart:async';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/data/repository/user_repository.dart';
import 'package:opennutritracker/core/data/repository/user_activity_repository.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/entity/kcal_goal_breakdown_entity.dart';
import 'dart:io';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/domain/entity/weight_log_entity.dart';
import 'package:opennutritracker/features/adaptive_nutrition/adaptive_repository.dart';
import 'package:opennutritracker/features/body_tracking/tracking_repository.dart';
import 'package:opennutritracker/core/domain/entity/user_weight_goal_entity.dart';
import '../fixture/user_entity_fixtures.dart';
import '../helpers/adaptive_fixture.dart';
import '../helpers/hive_test_setup.dart';

class _UserRepository extends Fake implements UserRepository {
  @override
  Future<UserEntity> getUserData() async =>
      UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight;
}

class _UnqueriedActivities extends Fake implements UserActivityRepository {}

class _DelayedConfig extends AdaptiveConfig {
  final pending = Completer<ConfigEntity>();
  @override
  Future<ConfigEntity> getConfig() => pending.future;
}

void main() {
  late Directory dir;
  late AdaptiveTestDB db;
  late AdaptiveConfig config;
  late AdaptiveWeights weights;
  late AdaptiveRepository repo;
  final user = UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight;
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('adaptive-test');
    Hive.init(dir.path);
    registerHiveAdaptersOnce();
    db = AdaptiveTestDB()
      ..box = await Hive.openBox<String>('a')
      ..foods = await Hive.openBox<IntakeDBO>('foods');
    config = AdaptiveConfig();
    weights = AdaptiveWeights();
    repo = AdaptiveRepository(db, config, weights);
  });
  tearDown(() async {
    repo.dispose();
    await Hive.close();
    await dir.delete(recursive: true);
  });
  Future<void> populate() async {
    for (var i = 14; i >= 1; i--) {
      final day = DateTime(today.year, today.month, today.day - i);
      final food = adaptiveFood(day.add(const Duration(hours: 12)));
      await db.foods.put(food.id, food);
      weights.entries.add(WeightLogEntity(date: day, weightKg: 80));
      await repo.confirm(day, true);
    }
  }

  test('formula reset cannot copy outgoing adaptive data into a new profile', () async {
    const outgoing = '{"enabled":true,"target":2300,"complete":{"old":"evidence"}}';
    const incoming = '{"enabled":true,"target":2600,"complete":{"new":"evidence"}}';
    await db.box.put('@adaptive', outgoing);
    final original = db.box;
    final next = await Hive.openBox<String>('b');
    await next.put('@adaptive', incoming);
    final delayed = _DelayedConfig();
    repo.dispose();
    repo = AdaptiveRepository(db, delayed, weights);
    final reset = repo.useFormula();
    db.switched(next);
    delayed.pending.complete(config.value);
    await reset;
    expect(original.get('@adaptive'), outgoing);
    expect(next.get('@adaptive'), incoming);
  });

  test(
    'active targets bypass exercise credits and match macro breakdown',
    () async {
      await db.box.put(
        '@adaptive',
        jsonEncode({
          'enabled': true,
          'target': 2400,
          'appliedAt': DateTime.now().toIso8601String(),
          'goal': AdaptiveRepository.goalSignature(user, null),
        }),
      );
      final goals = GetKcalGoalUsecase(
        _UserRepository(),
        config,
        _UnqueriedActivities(),
        adaptive: repo,
      );
      expect(await goals.getKcalGoal(totalKcalActivitiesParam: 999), 2400);
      expect(await goals.getKcalGoal(), 2400);
      final breakdown = KcalGoalBreakdownEntity.compute(
        user: user,
        totalKcalActivities: 999,
        adaptiveTarget: 2400,
      );
      expect(breakdown.totalKcalGoal, 2400);
      expect(
        breakdown.carbsGoalGrams * 4 +
            breakdown.fatsGoalGrams * 9 +
            breakdown.proteinsGoalGrams * 4,
        closeTo(2400, 0.01),
      );
    },
  );
  test(
    'completeness follows food edits/deletion, missing energy is rejected',
    () async {
      await expectLater(repo.confirm(today, true), throwsFormatException);
      final food = adaptiveFood(today.add(const Duration(hours: 12)));
      await db.foods.put(food.id, food);
      await repo.confirm(today, true);
      expect(await repo.isComplete(today), isTrue);
      await db.foods.put(food.id, adaptiveFood(food.dateTime, amount: 2600));
      expect(await repo.isComplete(today), isFalse);
      await repo.confirm(today, true);
      await db.foods.clear();
      expect(await repo.isComplete(today), isFalse);
      await db.foods.put(food.id, adaptiveFood(food.dateTime, energy: null));
      await expectLater(repo.confirm(today, true), throwsFormatException);
    },
  );
  test(
    'review/apply is explicit, weekly, bounded, and formula fallback works',
    () async {
      await populate();
      final review = (await repo.review(user))!;
      expect(repo.activeTarget(user, null), isNull);
      expect((review.target - review.current).abs(), lessThanOrEqualTo(100));
      expect(await repo.apply(review, user), isTrue);
      expect(repo.activeTarget(user, null), review.target);
      expect(repo.reviewDue, isFalse);
      expect(await repo.apply(review, user), isFalse);
      expect(
        repo.activeTarget(user, null, now: now.add(const Duration(days: 15))),
        isNull,
      );
      await repo.useFormula();
      expect(repo.activeTarget(user, null), isNull);
      final tracking = TrackingRepository(db);
      expect(tracking.records, isEmpty);
      tracking.dispose();
    },
  );
  test('changed evidence and profile prevent applying stale review', () async {
    await populate();
    final review = (await repo.review(user))!;
    final food = db.foods.values.first;
    await db.foods.put(food.id, adaptiveFood(food.dateTime, amount: 2600));
    expect(await repo.apply(review, user), isFalse);
    await repo.confirm(food.dateTime, true);
    final fresh = (await repo.review(user))!;
    db.profile = 'b';
    expect(await repo.apply(fresh, user), isFalse);
  });
  test(
    'goal edits invalidate accepted targets; reserved metadata is excluded from backup',
    () async {
      await db.box.put(
        '@adaptive',
        jsonEncode({
          'enabled': true,
          'target': 2400,
          'appliedAt': now.toIso8601String(),
          'goal': AdaptiveRepository.goalSignature(user, null),
        }),
      );
      expect(repo.activeTarget(user, null), 2400);
      final old = user.weeklyWeightGoalKg;
      user.weeklyWeightGoalKg = -.25;
      expect(repo.activeTarget(user, null), isNull);
      user.weeklyWeightGoalKg = old;
      final oldGoal = user.goal;
      user.goal = UserWeightGoalEntity.loseWeight;
      expect(repo.activeTarget(user, null), isNull);
      user.goal = oldGoal;
      final tracking = TrackingRepository(db);
      expect(jsonDecode(tracking.exportJson())['records'], isEmpty);
      tracking.dispose();
    },
  );
}
