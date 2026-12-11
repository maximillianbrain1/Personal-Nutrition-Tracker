import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/features/training/data/training_repository.dart';
import 'package:opennutritracker/features/training/domain/training_catalog.dart';
import 'package:opennutritracker/features/training/domain/training_models.dart';
import 'package:opennutritracker/features/training/presentation/training_page.dart';
import 'package:opennutritracker/generated/l10n.dart';

class _Repository extends TrainingRepository {
  TrainingSession current;
  TrainingSession? saved;
  int saveCount = 0;
  _Repository(this.current) : super(HiveDBProvider());
  @override
  List<TrainingSession> get sessions => [current];
  @override
  Future<void> saveSession(TrainingSession value) async {
    saveCount++;
    current = saved = value;
    notifyListeners();
  }
}

void main() {
  testWidgets(
    'inline logbook validates and saves reps, RIR and secondary rest timer',
    (tester) async {
      final repository = _Repository(
        TrainingSession(
          id: 'session',
          name: 'Bench',
          startedAt: DateTime.now(),
          exercises: [
            SessionExercise(
              id: 'exercise',
              exercise: TrainingCatalog.exercises.first,
              sets: [
                TrainingSet(id: 'set', loadKg: 50, reps: 8, restSeconds: 120),
              ],
            ),
          ],
        ),
      );
      addTearDown(repository.dispose);
      tester.view.physicalSize = const Size(700, 2000);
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
          home: TrainingSessionScreen(
            sessionId: 'session',
            repository: repository,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final strings = S.of(tester.element(find.byType(TrainingSessionScreen)));
      final rir = find.descendant(
        of: find.bySemanticsIdentifier('training-set-rir-set'),
        matching: find.byType(TextField),
      );
      await tester.enterText(rir, '11');
      await tester.tap(find.bySemanticsIdentifier('training-set-complete-set'));
      await tester.pumpAndSettle();
      expect(find.text(strings.trainingInvalid), findsWidgets);
      expect(repository.saved, isNull);
      await tester.enterText(rir, '2');
      await tester.tap(find.bySemanticsIdentifier('training-set-complete-set'));
      await tester.pumpAndSettle();
      final saved = repository.saved!.exercises.single.sets.single;
      expect(repository.saveCount, 1);
      expect((saved.reps, saved.repsInReserve, saved.restSeconds), (8, 2, 120));
      expect(saved.status, TrainingSetStatus.completed);
      expect(repository.saved!.restEndsAt, isNotNull);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
