import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/training/domain/training_models.dart';
import 'package:opennutritracker/features/training/presentation/widgets/muscle_map.dart';
import 'package:opennutritracker/generated/l10n.dart';

void main() {
  final now = DateTime.utc(2026, 10, 24, 16);
  final bench = TrainingExercise(
    id: 'bench',
    name: 'Bench press',
    muscles: {MuscleGroup.chest: 1, MuscleGroup.triceps: .5},
  );
  final session = TrainingSession(
    id: 'session',
    startedAt: now.subtract(const Duration(hours: 2)),
    endedAt: now.subtract(const Duration(hours: 1)),
    status: TrainingSessionStatus.completed,
    exercises: [
      SessionExercise(
        id: 'exercise',
        exercise: bench,
        sets: [
          TrainingSet(
            id: 'set',
            status: TrainingSetStatus.completed,
            loadKg: 60,
            reps: 8,
            completedAt: now.subtract(const Duration(hours: 1)),
          ),
        ],
      ),
    ],
  );

  Future<void> pumpMap(
    WidgetTester tester, {
    List<TrainingSession> sessions = const [],
    List<TrainingExercise>? targetedExercises,
    double width = 390,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = Size(width, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          S.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en')],
        home: Scaffold(
          body: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
            child: SingleChildScrollView(
              child: TrainingMuscleMap(
                sessions: sessions,
                now: now,
                targetedExercises: targetedExercises,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'empty history keeps both body views and accessible muscle actions',
    (tester) async {
      await pumpMap(tester);
      expect(find.byType(ActionChip), findsNWidgets(MuscleGroup.values.length));
      final context = tester.element(find.byType(TrainingMuscleMap));
      final strings = S.of(context);
      expect(find.text(strings.trainingFront), findsOneWidget);
      expect(find.text(strings.trainingBack), findsOneWidget);
      await tester.tap(
        find.widgetWithText(ActionChip, strings.trainingMuscleChest),
      );
      await tester.pumpAndSettle();
      expect(find.text(strings.trainingNoRecentTraining), findsOneWidget);
      expect(find.text(strings.trainingContributingExercises), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'painted chest hit opens the same exercise detail as muscle action',
    (tester) async {
      await pumpMap(tester, sessions: [session]);
      final map = find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.identifier == 'training-muscle-map-front',
      );
      final bounds = tester.getRect(map);
      await tester.tapAt(
        Offset(
          bounds.left + bounds.width * 76 / 180,
          bounds.top + bounds.height * 90 / 400,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Bench press'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'routine preview shows targets without invented recovery figures',
    (tester) async {
      await pumpMap(tester, targetedExercises: [bench]);
      final strings = S.of(tester.element(find.byType(TrainingMuscleMap)));
      expect(find.text(strings.trainingTargetedMuscles), findsOneWidget);
      expect(find.text(strings.trainingRecoveryExplanation), findsNothing);
      await tester.tap(
        find.widgetWithText(ActionChip, strings.trainingMuscleChest),
      );
      await tester.pumpAndSettle();
      expect(find.text('Bench press'), findsOneWidget);
      expect(find.textContaining(strings.trainingLoadPoints), findsNothing);
    },
  );

  testWidgets('narrow screen and large text do not overflow', (tester) async {
    await pumpMap(tester, sessions: [session], width: 320, textScale: 2);
    expect(tester.takeException(), isNull);
  });
}
