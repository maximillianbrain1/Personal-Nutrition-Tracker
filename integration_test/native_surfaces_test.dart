import '../test/helpers/native_profile_fixture.dart';
// ignore: depend_on_referenced_packages
import 'package:device_info_plus/device_info_plus.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_dbo.dart';
import 'package:opennutritracker/core/data/dbo/water_intake_dbo.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/features/native_surfaces/native_surfaces.dart';
import 'package:opennutritracker/features/health_sync/wellness_repository.dart';
import 'package:opennutritracker/features/training/data/training_repository.dart';
import 'package:opennutritracker/features/training/domain/training_catalog.dart';
import 'package:opennutritracker/features/training/domain/training_models.dart';
import 'package:opennutritracker/generated/l10n.dart';
import '../test/helpers/fake_hive_db_provider.dart';
import '../test/helpers/adaptive_fixture.dart';
import '../test/helpers/wellness_fixture.dart';
import '../test/helpers/hive_test_setup.dart';
import '../test/fixture/user_entity_fixtures.dart';

class _Goals extends Fake implements GetKcalGoalUsecase {
  @override
  Future<double> getKcalGoal({
    UserEntity? userEntity,
    double? totalKcalActivitiesParam,
    double? kcalUserAdjustment,
  }) async => 2400;
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'native widgets and Live Activity use the saved workout and deadline',
    (tester) async {
      expect(
        (await DeviceInfoPlugin().iosInfo).isPhysicalDevice,
        isFalse,
        reason: 'Synthetic native surface test is simulator only',
      );
      final dir = Directory(
        '${(await getTemporaryDirectory()).path}/breakscale-native-qa',
      );
      await dir.create(recursive: true);
      final marker = File('${dir.path}/phase.json');
      final restoring = await marker.exists();
      final previous = restoring
          ? Map<String, dynamic>.from(
              jsonDecode(await marker.readAsString()) as Map,
            )
          : <String, dynamic>{};
      final clearing = (previous["phase"] as int? ?? 1) >= 3;
      Hive.init(dir.path);
      registerHiveAdaptersOnce();
      final cipher = HiveAesCipher(List.generate(32, (i) => i + 1));
      final original = FakeHiveDBProvider(
        activeProfileId: 'native-qa-profile',
        configBox: await Hive.openBox<ConfigDBO>(
          'config',
          encryptionCipher: cipher,
        ),
        intakeBox: await Hive.openBox<IntakeDBO>(
          'food',
          encryptionCipher: cipher,
        ),
        waterIntakeBox: await Hive.openBox<WaterIntakeDBO>(
          'water',
          encryptionCipher: cipher,
        ),
        userBox: await Hive.openBox<UserDBO>('user', encryptionCipher: cipher),
        userActivityBox: await Hive.openBox<UserActivityDBO>(
          'activities',
          encryptionCipher: cipher,
        ),
        trackedDayBox: await Hive.openBox<TrackedDayDBO>(
          'days',
          encryptionCipher: cipher,
        ),
        trainingBox: await Hive.openBox<String>(
          'training',
          encryptionCipher: cipher,
        ),
        wellnessBox: await Hive.openBox<String>(
          'wellness',
          encryptionCipher: cipher,
        ),
        trackingBox: await Hive.openBox<String>(
          'tracking',
          encryptionCipher: cipher,
        ),
      );
      final db = NativeProfileFixture(original);
      await ConfigDataSource(db).initializeConfig();
      await db.userBox.put(
        'UserKey',
        UserDBO.fromUserEntity(
          UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight,
        ),
      );
      final now = DateTime.now();
      if (!restoring) {
        await db.intakeBox.put('qa', adaptiveFood(now, amount: 400));
        await db.waterIntakeBox.put(
          'qa',
          WaterIntakeDBO(id: 'qa', dateTime: now, amountMl: 750),
        );
        await db.wellnessBox.put(
          'state',
          jsonEncode({
            'enabled': true,
            'syncedAt': now.toIso8601String(),
            'days': [
              {
                'day': DateTime(now.year, now.month, now.day).toIso8601String(),
                'steps': 3000,
              },
            ],
          }),
        );
      }
      final training = TrainingRepository(db);
      await training.load();
      if (!restoring) {
        await training.saveSession(
          TrainingSession(
            id: 'native-qa-current',
            name: 'Simulator QA workout',
            startedAt: now,
            restEndsAt: now.add(const Duration(minutes: 5)),
            exercises: [
              SessionExercise(
                id: 'exercise',
                exercise: TrainingCatalog.exercises.first,
                sets: [
                  TrainingSet(id: 'set-1', reps: 8, loadKg: 50),
                  TrainingSet(id: 'set-2', reps: 8, loadKg: 50),
                ],
              ),
            ],
          ),
        );
      }
      final wellness = WellnessRepository(db, WellnessFixtureService());
      final service = NativeSurfaces(
        db,
        AdaptiveConfig(),
        _Goals(),
        training,
        wellness,
      );
      Future<Map<String, dynamic>> inspect() async => Map<String, dynamic>.from(
        (await NativeSurfaces.channel.invokeMapMethod<String, dynamic>(
          'inspect',
        ))!,
      );
      Future<void> waitFor(Future<bool> Function() condition) async {
        for (var i = 0; i < 60; i++) {
          await tester.pump(const Duration(milliseconds: 100));
          if (await condition()) return;
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        fail('Native state did not converge: ${service.error}');
      }

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          home: Builder(
            builder: (c) {
              service.start(S.of(c));
              return NativeSurfacesScreen(service: service);
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      await service.setEnabled(true);
      await waitFor(
        () async => ((await inspect())['activities'] as List).isNotEmpty,
      );
      var state = await inspect();
      final snapshot = jsonDecode(state['snapshot'] as String) as Map;
      expect(snapshot['sections']['daily'][0]['value'], '400 / 2400');
      expect(snapshot['sections']['hydration'][0]['value'], contains('750'));
      expect(snapshot['sections']['steps'][0]['value'], '3000');
      await binding.takeScreenshot(
        restoring ? 'native-restored' : 'native-enabled',
      );
      final current = training.sessions.firstWhere(
        (s) => s.id == 'native-qa-current',
      );
      if (!restoring) {
        final deadline = current.restEndsAt!;
        await NativeSurfaces.channel.invokeMethod<void>('restAction', {
          'session': current.id,
          'skip': false,
        });
        await waitFor(
          () async =>
              training.sessions
                  .firstWhere((s) => s.id == current.id)
                  .restEndsAt!
                  .difference(deadline)
                  .inMilliseconds
                  .abs() >=
              29998,
        );
        final expected = DateTime.fromMillisecondsSinceEpoch(
          deadline.millisecondsSinceEpoch + 30000,
        );
        await marker.writeAsString(
          jsonEncode({'deadline': expected.toIso8601String()}),
        );
        state = await inspect();
        expect(
          ((state['activities'] as List).single['restEnd'] as num) -
              expected.millisecondsSinceEpoch,
          closeTo(0, 1),
        );
        await binding.takeScreenshot('native-rest-adjusted');
      } else {
        final expected = DateTime.parse(
          (jsonDecode(await marker.readAsString()) as Map)['deadline']
              as String,
        );
        expect(current.restEndsAt, expected);
        state = await inspect();
        expect(
          ((state['activities'] as List).single['restEnd'] as num) -
              expected.millisecondsSinceEpoch,
          closeTo(0, 1),
        );
        if ((previous['phase'] as int? ?? 1) == 2) {
          final second = FakeHiveDBProvider(
            activeProfileId: 'native-qa-b',
            configBox: await Hive.openBox<ConfigDBO>(
              'b-config',
              encryptionCipher: cipher,
            ),
            appConfigBox: original.appConfigBox,
            intakeBox: await Hive.openBox<IntakeDBO>(
              'b-food',
              encryptionCipher: cipher,
            ),
            waterIntakeBox: await Hive.openBox<WaterIntakeDBO>(
              'b-water',
              encryptionCipher: cipher,
            ),
            userBox: await Hive.openBox<UserDBO>(
              'b-user',
              encryptionCipher: cipher,
            ),
            userActivityBox: await Hive.openBox<UserActivityDBO>(
              'b-activities',
              encryptionCipher: cipher,
            ),
            trackedDayBox: await Hive.openBox<TrackedDayDBO>(
              'b-days',
              encryptionCipher: cipher,
            ),
            trainingBox: await Hive.openBox<String>(
              'b-training',
              encryptionCipher: cipher,
            ),
            wellnessBox: await Hive.openBox<String>(
              'b-wellness',
              encryptionCipher: cipher,
            ),
            trackingBox: await Hive.openBox<String>(
              'b-tracking',
              encryptionCipher: cipher,
            ),
          );
          await ConfigDataSource(second).initializeConfig();
          db.select(second);
          await waitFor(
            () async =>
                (await inspect())['snapshot'] == null &&
                ((await inspect())['activities'] as List).isEmpty,
          );
          expect(second.intakeBox.values, isEmpty);
          expect(second.trainingBox.values, isEmpty);
          db.select(original);
          await waitFor(
            () async => ((await inspect())['activities'] as List).isNotEmpty,
          );
          expect(
            training.sessions.firstWhere((s) => s.id == current.id).restEndsAt,
            expected,
          );
          await binding.takeScreenshot('native-profile-restored');
        }
        if (clearing) {
          await NativeSurfaces.channel.invokeMethod<void>('restAction', {
            'session': current.id,
            'skip': true,
          });
          await waitFor(
            () async =>
                training.sessions
                    .firstWhere((s) => s.id == current.id)
                    .restEndsAt ==
                null,
          );
          await service.setEnabled(false);
          await waitFor(() async => (await inspect())['snapshot'] == null);
          expect((await inspect())['activities'], isEmpty);
          await binding.takeScreenshot('native-cleared');
        } else {
          await marker.writeAsString(
            jsonEncode({
              ...previous,
              'phase': (previous['phase'] as int? ?? 1) + 1,
            }),
          );
        }
      }
      await tester.pumpWidget(const SizedBox.shrink());
      service.dispose();
      training.dispose();
      wellness.dispose();
      await Hive.close();
      if (restoring && clearing) await dir.delete(recursive: true);
    },
  );
}
