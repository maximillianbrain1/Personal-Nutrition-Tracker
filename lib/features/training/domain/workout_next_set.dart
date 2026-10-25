// Adapted from Train Libre, GPL-3.0, at
// 5e20bca4a11239dda85d5f37e6e95256ba31012a:
// lib/features/workout/domain/workout_next_set.dart.
// Changes: Breakscale snapshots and string IDs; skipped sets are terminal.
import 'training_models.dart';

typedef NextTrainingSet = ({int exerciseIndex, int setIndex, String setId});

/// Contiguous superset members run round by round, including unequal lengths.
NextTrainingSet? findNextTrainingSet(List<SessionExercise> exercises) {
  var index = 0;
  while (index < exercises.length) {
    final group = exercises[index].groupId;
    var end = index + 1;
    if (group != null && group.isNotEmpty) {
      while (end < exercises.length && exercises[end].groupId == group) {
        end++;
      }
    }
    var rounds = 0;
    for (var member = index; member < end; member++) {
      if (exercises[member].sets.length > rounds) {
        rounds = exercises[member].sets.length;
      }
    }
    for (var round = 0; round < rounds; round++) {
      for (var member = index; member < end; member++) {
        final sets = exercises[member].sets;
        if (round < sets.length &&
            sets[round].status == TrainingSetStatus.pending) {
          return (
            exerciseIndex: member,
            setIndex: round,
            setId: sets[round].id,
          );
        }
      }
    }
    index = end;
  }
  return null;
}
