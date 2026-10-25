import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/training/domain/training_catalog.dart';
import 'package:opennutritracker/features/training/domain/training_models.dart';
import 'package:opennutritracker/features/training/domain/workout_next_set.dart';

void main() {
  SessionExercise exercise(
    String id,
    int count, {
    String? group,
    Set<int> completed = const {},
    Set<int> skipped = const {},
  }) => SessionExercise(
    id: id,
    exercise: TrainingCatalog.exercises.first,
    groupId: group,
    sets: List.generate(
      count,
      (i) => TrainingSet(
        id: '$id-$i',
        status: completed.contains(i)
            ? TrainingSetStatus.completed
            : skipped.contains(i)
            ? TrainingSetStatus.skipped
            : TrainingSetStatus.pending,
      ),
    ),
  );

  test('straight sets finish before next exercise; skipped is terminal', () {
    final next = findNextTrainingSet([
      exercise('a', 3, completed: {0}, skipped: {1}),
      exercise('b', 2),
    ]);
    expect(next, (exerciseIndex: 0, setIndex: 2, setId: 'a-2'));
  });
  test('supersets alternate unequal members round by round', () {
    final next = findNextTrainingSet([
      exercise('a', 3, group: 'pair', completed: {0}),
      exercise('b', 1, group: 'pair'),
      exercise('c', 1),
    ]);
    expect(next!.setId, 'b-0');
    expect(
      findNextTrainingSet([
        exercise('a', 3, group: 'pair', completed: {0}),
        exercise('b', 1, group: 'pair', completed: {0}),
      ])!.setId,
      'a-1',
    );
  });
  test('noncontiguous group labels do not reorder other exercises', () {
    expect(
      findNextTrainingSet([
        exercise('a', 1, group: 'pair', completed: {0}),
        exercise('b', 1),
        exercise('c', 1, group: 'pair'),
      ])!.setId,
      'b-0',
    );
    expect(
      findNextTrainingSet([
        exercise('a', 1, skipped: {0}),
      ]),
      isNull,
    );
    expect(findNextTrainingSet([]), isNull);
  });
}
