import 'package:opennutritracker/features/training_sharing/training_share.dart';
import 'package:opennutritracker/features/training_sharing/training_share_importer.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/data/data_source/tracked_day_data_source.dart';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_dbo.dart';
import 'package:opennutritracker/features/training/data/training_repository.dart';
import 'package:opennutritracker/features/training/domain/training_catalog.dart';
import 'package:opennutritracker/features/training/domain/training_models.dart';

import '../fixture/user_entity_fixtures.dart';
import '../helpers/fake_hive_db_provider.dart';
import '../helpers/hive_test_setup.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late FakeHiveDBProvider provider;
  late TrainingRepository repository;
  late Box<String> training;
  late Box<TrackedDayDBO> days;
  late Box<UserActivityDBO> activities;
  final start = DateTime(2026, 10, 24, 12);
  TrainingSession workout({double credit = 100}) => TrainingSession(
    id: 'session',
    name: 'Bench',
    startedAt: start,
    endedAt: start.add(const Duration(minutes: 30)),
    status: TrainingSessionStatus.completed,
    creditedKcal: credit,
    exercises: [
      SessionExercise(
        id: 'bench',
        exercise: TrainingCatalog.exercises.first,
        sets: [
          TrainingSet(
            id: 'set',
            loadKg: 50,
            reps: 8,
            repsInReserve: 2,
            restSeconds: 120,
            completedAt: start.add(const Duration(minutes: 5)),
            status: TrainingSetStatus.completed,
          ),
        ],
      ),
    ],
  );

  setUp(() async {
    registerHiveAdaptersOnce();
    directory = await Directory.systemTemp.createTemp('training-repository-');
    Hive.init(directory.path);
    training = await Hive.openBox<String>(
      'training',
      encryptionCipher: HiveAesCipher(List.generate(32, (i) => i)),
    );
    days = await Hive.openBox<TrackedDayDBO>('days');
    activities = await Hive.openBox<UserActivityDBO>('activities');
    final user = await Hive.openBox<UserDBO>('user');
    await user.put(
      'UserKey',
      UserDBO.fromUserEntity(
        UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight,
      ),
    );
    provider = FakeHiveDBProvider(
      trainingBox: training,
      configBox: await Hive.openBox<ConfigDBO>('config'),
      userActivityBox: activities,
      trackedDayBox: days,
      userBox: user,
    );
    await ConfigDataSource(provider).initializeConfig();
    repository = TrainingRepository(provider);
    await repository.load();
  });
  tearDown(() async {
    repository.dispose();
    await Hive.close();
    await directory.delete(recursive: true);
  });

  test('queued training save cannot move an outgoing routine into a new profile', () async {
    final load = repository.load();
    final routine = TrainingRoutine(id: 'queued-routine', name: 'Original profile', exercises: []);
    final save = repository.saveRoutine(routine);
    final rejected = expectLater(save, throwsStateError);
    provider.activeProfileId = 'another-profile';
    await load;
    await rejected;
    expect(training.get('state'), isNull);
  });

  test('portable routine survives full backup and repeated household code import', () async {
    final source = TrainingRoutine(id: 'qa-routine', name: 'Portable routine', exercises: [RoutineExercise(id: 'qa-exercise', exercise: TrainingCatalog.exercises.first, sets: [TrainingSet(id: 'qa-set', targetRepsMin: 8, targetRepsMax: 12, restSeconds: 90)])]);
    final share = TrainingShare.routine(source);
    final importer = TrainingShareImporter(provider, repository);
    final imported = await importer.import(share, profile: provider.activeProfileId);
    final backup = repository.exportJson();
    await repository.importJson(backup);
    final repeated = await importer.import(TrainingShare.decode(share.sharingCode), profile: provider.activeProfileId);
    expect(repeated.created, isFalse);
    expect(repeated.routine.id, imported.routine.id);
    expect(repository.sessions, isEmpty);
    expect(activities.values, isEmpty);
    expect(days.values, isEmpty);
  });

  test(
    'adaptive fixed diary target survives workout completion edits and deletion',
    () async {
      repository.dispose();
      repository = TrainingRepository(
        provider,
        fixedCalorieTarget: (_) async => 2400,
      );
      await repository.load();
      await repository.saveSession(workout(credit: 100));
      expect(days.values.single.calorieGoal, 2400);
      final carbs = days.values.single.carbsGoal;
      final diary = TrackedDayRepository(TrackedDayDataSource(provider),fixedTarget: (_) async => 2400);
      await diary.increaseDayCalorieGoal(start,900);
      await diary.reduceDayCalorieGoal(start,500);
      await diary.increaseDayMacroGoal(start,carbGoal:100,fatGoal:100,proteinGoal:100);
      await diary.reduceDayMacroGoal(start,carbGoal:100,fatGoal:100,proteinGoal:100);
      expect(days.values.single.calorieGoal,2400);
      expect(days.values.single.carbsGoal,carbs);

      await repository.saveSession(workout(credit: 300));
      expect(days.values.single.calorieGoal, 2400);
      expect(days.values.single.carbsGoal, carbs);
      await repository.deleteSession('session');
      expect(days.values.single.calorieGoal, 2400);
      expect(
        activities.values.where((a) => a.trainingSessionId == 'session'),
        isEmpty,
      );
    },
  );
  test(
    'completed workout persists reps/RIR/rest; edits do not double credit',
    () async {
      final config = provider.configBox.get('ConfigKey')!;
      config.userCarbGoalPct = .4;
      await config.save();
      await repository.saveSession(workout());
      final initialCarbs = days.values.single.carbsGoal!;
      final initialGoal = days.values.single.calorieGoal;
      expect(activities.length, 1);
      final saved = repository.sessions.single.exercises.single.sets.single;
      expect((saved.reps, saved.repsInReserve, saved.restSeconds), (8, 2, 120));
      await repository.saveSession(workout(credit: 200));
      expect(activities.length, 1);
      expect(days.values.single.calorieGoal, closeTo(initialGoal + 100, .001));
      expect(days.values.single.carbsGoal, closeTo(initialCarbs + 10, .001));
      await repository.load();
      expect(repository.sessions.single.creditedKcal, 200);
      final exported = repository.exportJson();
      await repository.importJson(exported);
      expect(activities.length, 1);
      expect(days.values.single.calorieGoal, closeTo(initialGoal + 100, .001));
      expect(
        repository.exportCsv()['training_sets.csv'],
        contains('"8","2.0","","120.0"'),
      );
      await repository.deleteSession('session');
      expect(activities.isEmpty, true);
      expect(days.values.single.calorieGoal, closeTo(initialGoal - 100, .001));
    },
  );

  test(
    'diary refresh observes saved calorie totals on completion, edit and delete',
    () async {
      repository.dispose();
      final observedCalories = <double>[];
      final observedGoals = <double>[];
      repository = TrainingRepository(
        provider,
        onDiaryChanged: () {
          expect(jsonDecode(training.get('state')!)['projection'], isNull);
          observedCalories.add(
            activities.values.fold<double>(
              0,
              (sum, activity) => sum + activity.burnedKcal,
            ),
          );
          observedGoals.add(days.values.single.calorieGoal);
        },
      );
      await repository.load();
      await repository.saveSession(
        workout().copyWith(status: TrainingSessionStatus.inProgress),
      );
      expect(observedCalories, isEmpty);

      await repository.saveSession(workout(credit: 150));
      await repository.saveSession(workout(credit: 250));
      await repository.deleteSession('session');

      expect(observedCalories, [150, 250, 0]);
      expect(observedGoals[1], closeTo(observedGoals[0] + 100, .001));
      expect(observedGoals[2], closeTo(observedGoals[0] - 150, .001));
      await repository.load();
      expect(observedCalories, hasLength(3));
    },
  );

  test(
    'durable projection replays repeatedly without duplicate activities',
    () async {
      await repository.saveSession(workout());
      final goal = days.values.single.calorieGoal;
      final state = jsonDecode(training.get('state')!) as Map<String, dynamic>;
      state['projection'] = {
        'removeIds': activities.values.map((a) => a.id).toList(),
        'activities': activities.values.map((a) => a.toJson()).toList(),
        'days': days.values.map((d) => d.toJson()).toList(),
      };
      await training.put('state', jsonEncode(state));
      await repository.load();
      await repository.load();
      expect(activities.length, 1);
      expect(days.values.single.calorieGoal, goal);
      expect(jsonDecode(training.get('state')!)['projection'], isNull);
    },
  );

  test(
    'training health tombstones participate in importer deduplication',
    () async {
      await repository.saveSession(
        workout().copyWith(
          healthLinks: [
            HealthWorkoutLink(
              platform: 'apple',
              externalId: 'private-health-id',
              reportedKcal: 150,
            ),
          ],
        ),
      );
      await repository.deleteSession('session');
      final ids = await UserActivityDataSource(
        provider,
      ).getExternalIdsSince(DateTime(2026));
      expect(ids, contains('private-health-id'));
      expect(repository.sessions, isEmpty);
    },
  );

  test(
    'future schema is preserved and refused rather than overwritten',
    () async {
      const raw = '{"schemaVersion":2,"sessions":[]}';
      await training.put('state', raw);
      await repository.load();
      expect(repository.error, isNotNull);
      await expectLater(repository.saveSession(workout()), throwsStateError);
      expect(training.get('state'), raw);
    },
  );

  test(
    'ensureLoaded does not notify when already loaded and caches sessions',
    () async {
      var notifications = 0;
      repository.addListener(() => notifications++);
      await repository.ensureLoaded();
      expect(notifications, 0);
      final first = repository.sessions;
      final second = repository.sessions;
      expect(identical(first, second), isTrue);
    },
  );

  test(
    'in-progress set edits do not re-project diary when past workouts exist',
    () async {
      var diaryChanges = 0;
      final trackedRepo = TrainingRepository(
        provider,
        onDiaryChanged: () => diaryChanges++,
      );
      addTearDown(trackedRepo.dispose);
      await trackedRepo.load();
      await trackedRepo.saveSession(workout());
      expect(diaryChanges, 1);

      final live = TrainingSession(
        id: 'live-session',
        name: 'Squat',
        startedAt: start.add(const Duration(days: 1)),
        status: TrainingSessionStatus.inProgress,
        exercises: [
          SessionExercise(
            id: 'squat',
            exercise: TrainingCatalog.exercises.first,
            sets: [TrainingSet(id: 's1', loadKg: 60, reps: 5)],
          ),
        ],
      );
      await trackedRepo.saveSession(live);
      await trackedRepo.saveSession(
        live.copyWith(
          exercises: [
            live.exercises.single.copyWith(
              sets: [
                TrainingSet(
                  id: 's1',
                  loadKg: 65,
                  reps: 5,
                  status: TrainingSetStatus.completed,
                ),
              ],
            ),
          ],
        ),
      );
      expect(diaryChanges, 1);

      await trackedRepo.saveSession(
        live.copyWith(
          status: TrainingSessionStatus.completed,
          endedAt: start.add(const Duration(days: 1, minutes: 30)),
          creditedKcal: 120,
        ),
      );
      expect(diaryChanges, 2);
    },
  );
}
