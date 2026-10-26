// Transitive plugin is already included in the native app.
// ignore: depend_on_referenced_packages
import 'package:device_info_plus/device_info_plus.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:integration_test/integration_test.dart';
import 'package:opennutritracker/features/body_tracking/tracking_repository.dart';
import 'package:opennutritracker/features/body_tracking/tracking_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';
import '../test/helpers/tracking_fixture.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('tracking production screens in isolated simulator storage', (
    tester,
  ) async {
    expect(
      (await DeviceInfoPlugin().iosInfo).isPhysicalDevice,
      isFalse,
      reason: 'Never run synthetic tracking on hardware',
    );
    final dir = await Directory.systemTemp.createTemp('tracking-simulator');
    Hive.init(dir.path);
    final db = TrackingTestDB()
      ..box = await Hive.openBox<String>(
        'qa',
        encryptionCipher: HiveAesCipher(List.generate(32, (i) => i + 1)),
      );
    final repo = TrackingRepository(db);
    Future<void> open(bool measurements, {double scale = 1}) async {
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          locale: const Locale('en'),
          builder: (c, w) => MediaQuery(
            data: MediaQuery.of(
              c,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: w!,
          ),
          home: TrackingScreen(repository: repo, measurements: measurements),
        ),
      );
      await tester.pumpAndSettle();
    }

    await open(true);
    await binding.takeScreenshot('tracking-empty');
    await tester.tap(find.bySemanticsIdentifier('tracking-add'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '85');
    await tester.tap(find.bySemanticsIdentifier('tracking-save'));
    await tester.pumpAndSettle();
    expect(repo.records.single.value, 85);
    final now = DateTime.now();
    await repo.save(
      TrackingRecord(
        id: 'earlier',
        kind: 'measurement',
        name: 'waist',
        unit: 'in',
        value: 34,
        date: now.subtract(const Duration(days: 7)),
      ),
    );
    await tester.pumpAndSettle();
    await binding.takeScreenshot('tracking-populated');
    await open(true, scale: 2);
    expect(tester.takeException(), isNull);
    await binding.takeScreenshot('tracking-large-text');
    await open(false);
    await tester.tap(find.bySemanticsIdentifier('tracking-add'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '3');
    await tester.tap(find.bySemanticsIdentifier('tracking-save'));
    await tester.pumpAndSettle();
    expect(repo.records.where((r) => !r.isMeasurement).single.unit, 'g');
    await binding.takeScreenshot('tracking-supplements');
    final other = await Hive.openBox<String>(
      'other',
      encryptionCipher: HiveAesCipher(List.generate(32, (i) => i + 1)),
    );
    db.switched(other);
    await tester.pumpAndSettle();
    expect(find.text('No entries yet. Add your first entry.'), findsOneWidget);
    await binding.takeScreenshot('tracking-profile-empty');
    await tester.pumpWidget(const SizedBox.shrink());
    repo.dispose();
    await Hive.close();
    await dir.delete(recursive: true);
  });
}
