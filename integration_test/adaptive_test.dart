// ignore: depend_on_referenced_packages
import 'package:device_info_plus/device_info_plus.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:integration_test/integration_test.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/weight_log_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/adaptive_nutrition/adaptive_repository.dart';
import 'package:opennutritracker/features/adaptive_nutrition/adaptive_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';
import '../test/helpers/adaptive_fixture.dart';
import '../test/helpers/hive_test_setup.dart';
import '../test/fixture/user_entity_fixtures.dart';

class _User extends Fake implements GetUserUsecase {
  @override
  Future<UserEntity> getUserData() async =>
      UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight;
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('adaptive production review on isolated simulator data', (
    tester,
  ) async {
    expect((await DeviceInfoPlugin().iosInfo).isPhysicalDevice, isFalse);
    final dir = await Directory.systemTemp.createTemp('adaptive-qa');
    Hive.init(dir.path);
    registerHiveAdaptersOnce();
    final db = AdaptiveTestDB()
      ..box = await Hive.openBox<String>('qa')
      ..foods = await Hive.openBox<IntakeDBO>('foods');
    final weights = AdaptiveWeights();
    final repo = AdaptiveRepository(db, AdaptiveConfig(), weights);
    locator.registerSingleton<AdaptiveRepository>(repo);
    locator.registerSingleton<GetUserUsecase>(_User());
    Future<void> open({double scale = 1}) async {
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          locale: const Locale('en'),
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          builder: (c, w) => MediaQuery(
            data: MediaQuery.of(
              c,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: w!,
          ),
          home: const AdaptiveScreen(),
        ),
      );
      await tester.pumpAndSettle();
    }

    await open();
    expect(find.textContaining('More complete food days'), findsOneWidget);
    await binding.takeScreenshot('adaptive-empty');
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    for (var i = 14; i >= 1; i--) {
      final day = DateTime(today.year, today.month, today.day - i);
      final food = adaptiveFood(day.add(const Duration(hours: 12)));
      await db.foods.put(food.id, food);
      weights.entries.add(WeightLogEntity(date: day, weightKg: 80));
      await repo.confirm(day, true);
    }
    await open();
    expect(find.bySemanticsIdentifier('adaptive-apply'), findsOneWidget);
    await binding.takeScreenshot('adaptive-review');
    await tester.ensureVisible(find.bySemanticsIdentifier('adaptive-apply'));
    await tester.tap(find.bySemanticsIdentifier('adaptive-apply'));
    await tester.pumpAndSettle();
    expect(repo.state['enabled'], true);
    await binding.takeScreenshot('adaptive-applied');
    await open(scale: 2);
    await tester.scrollUntilVisible(
      find.bySemanticsIdentifier('adaptive-formula'),
      180,
    );
    await binding.takeScreenshot('adaptive-large-text');
    expect(tester.takeException(), isNull);
    await tester.tap(find.bySemanticsIdentifier('adaptive-formula'));
    await tester.pumpAndSettle();
    expect(repo.state['enabled'], false);
    final other = await Hive.openBox<String>('other');
    db.switched(other);
    await tester.pumpAndSettle();
    expect(repo.state, isEmpty);
    await binding.takeScreenshot('adaptive-profile-empty');
    await tester.pumpWidget(const SizedBox.shrink());
    await locator.reset();
    repo.dispose();
    await Hive.close();
    await dir.delete(recursive: true);
  });
}
