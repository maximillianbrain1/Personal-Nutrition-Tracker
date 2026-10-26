import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
// Simulator-only QA boundary; this plugin is supplied by the application.
// ignore: depend_on_referenced_packages
import 'package:device_info_plus/device_info_plus.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/features/depth_capture/portion_size_screen.dart';
import 'package:opennutritracker/features/training_sharing/training_share.dart';
import 'package:opennutritracker/features/training_sharing/training_share_screen.dart';
import 'package:opennutritracker/features/training/data/training_repository.dart';
import 'package:opennutritracker/features/training/domain/training_catalog.dart';
import 'package:opennutritracker/features/training/domain/training_models.dart';
import 'package:opennutritracker/generated/l10n.dart';
import '../test/helpers/fake_hive_db_provider.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('local portion fallback and reviewed portable routine import', (
    tester,
  ) async {
    if (!Platform.isIOS || (await DeviceInfoPlugin().iosInfo).isPhysicalDevice) {
      throw StateError('Synthetic QA is simulator-only');
    }
    final dir = await Directory.systemTemp.createTemp('capture-sharing-qa');
    Hive.init(dir.path);
    final box = await Hive.openBox<String>(
      'captureSharing',
      encryptionCipher: HiveAesCipher(List.generate(32, (i) => i)),
    );
    final db = FakeHiveDBProvider(trainingBox: box),
        repository = TrainingRepository(FakeHiveDBProvider(trainingBox: box));
    Widget app(Widget home, {double scale = 1}) => MaterialApp(
      localizationsDelegates: S.localizationsDelegates,
      supportedLocales: S.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: home,
    );
    S strings() => S.of(tester.element(find.byType(Scaffold).last));
    double? grams;
    await tester.pumpWidget(
      app(
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                grams = await Navigator.of(context).push<double>(
                  MaterialPageRoute(builder: (_) => const PortionSizeScreen()),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await binding.takeScreenshot('portion-empty');
    await tester.tap(find.bySemanticsIdentifier('portion-capture'));
    await tester.pumpAndSettle();
    expect(find.text(strings().portionDepthUnavailable), findsOneWidget);
    final fields = find.byType(TextField);
    for (final entry in [(0, '10'), (1, '10'), (2, '2'), (3, '1')]) {
      await tester.ensureVisible(fields.at(entry.$1));
      await tester.enterText(fields.at(entry.$1), entry.$2);
    }
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.bySemanticsIdentifier('portion-apply'));
    await tester.pumpAndSettle();
    await binding.takeScreenshot('portion-reviewed');
    await tester.tap(find.bySemanticsIdentifier('portion-apply'));
    await tester.pumpAndSettle();
    expect(grams, closeTo(104.72, .01));
    final share = TrainingShare.routine(
      TrainingRoutine(
        id: 'qa',
        name: 'Simulator QA routine',
        exercises: [
          RoutineExercise(
            id: 'qa-exercise',
            exercise: TrainingCatalog.exercises.first,
            sets: [
              TrainingSet(
                id: 'qa-set',
                targetRepsMin: 8,
                targetRepsMax: 12,
                restSeconds: 90,
              ),
            ],
          ),
        ],
      ),
    );
    await tester.pumpWidget(
      app(
        TrainingShareScreen(
          share: share,
          importing: true,
          repository: repository,
          db: db,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await binding.takeScreenshot('training-share-preview');
    await tester.ensureVisible(
      find.bySemanticsIdentifier('training-share-import'),
    );
    await tester.tap(find.bySemanticsIdentifier('training-share-import'));
    await tester.pumpAndSettle();
    expect(find.text(strings().shareTrainingImported), findsOneWidget);
    expect(repository.sessions, isEmpty);
    await tester.tap(find.bySemanticsIdentifier('training-share-import'));
    await tester.pumpAndSettle();
    expect(find.text(strings().shareTrainingDuplicate), findsOneWidget);
    await binding.takeScreenshot('training-share-duplicate');
    await tester.pumpWidget(
      app(
        TrainingShareScreen(
          key: UniqueKey(),
          share: share,
          repository: repository,
          db: db,
          shareAction: (params) async {
            final bytes = await params.files!.single.readAsBytes();
            expect(bytes.take(8).toList(), [137, 80, 78, 71, 13, 10, 26, 10]);
            expect(bytes.length, greaterThan(1000));
            await File(
              '${Directory.systemTemp.path}/training-share-card.png',
            ).writeAsBytes(bytes);
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.bySemanticsIdentifier('training-share-export-card'),
    );
    await tester.tap(find.bySemanticsIdentifier('training-share-export-card'));
    await tester.pumpAndSettle();
    expect(find.text(strings().shareTrainingInvalid), findsNothing);
    await binding.takeScreenshot('training-share-card');
    await tester.pumpWidget(
      app(
        TrainingShareScreen(
          key: UniqueKey(),
          share: share,
          importing: true,
          repository: repository,
          db: db,
        ),
        scale: 2,
      ),
    );
    await tester.pumpAndSettle();
    await binding.takeScreenshot('training-share-large-text');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(app(const PortionSizeScreen(), scale: 2));
    await tester.pumpAndSettle();
    await binding.takeScreenshot('portion-large-text');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    repository.dispose();
    await Hive.close();
    await dir.delete(recursive: true);
  });
}
