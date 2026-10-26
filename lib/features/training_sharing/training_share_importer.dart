import 'package:synchronized/synchronized.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/features/training/data/training_repository.dart';
import 'package:opennutritracker/features/training/domain/training_models.dart';
import 'training_share.dart';

class TrainingShareImportResult {
  final TrainingRoutine routine;
  final bool created;
  const TrainingShareImportResult(this.routine, this.created);
}

/// Imports a reusable routine, never the sender's diary or workout history.
/// Selected workout results remain visible in preview/share cards; importing
/// that workout creates a routine definition without calorie/health credits.
class TrainingShareImporter {
  final HiveDBProvider db;
  final TrainingRepository repository;
  final _lock = Lock();
  TrainingShareImporter(this.db, this.repository);
  Future<TrainingShareImportResult> import(
    TrainingShare share, {
    required String profile,
    bool anotherCopy = false,
  }) => _lock.synchronized(() async {
    if (profile != db.activeProfileId) {
      throw StateError('Profile changed; review the share again');
    }
    await repository.load();
    if (repository.error != null) throw StateError(repository.error!);
    if (profile != db.activeProfileId) {
      throw StateError('Profile changed; review the share again');
    }
    if (!anotherCopy) {
      for (final routine in repository.routines) {
        if (routine.id == share.importedRoutineId) {
          return TrainingShareImportResult(routine, false);
        }
        try {
          if (TrainingShare.routine(routine).fingerprint == share.fingerprint) {
            return TrainingShareImportResult(routine, false);
          }
        } on FormatException {
          /* Empty/incomplete local drafts are not duplicate definitions. */
        }
      }
    }
    final routine = share.asRoutine(anotherCopy: anotherCopy);
    await repository.saveRoutine(routine);
    return TrainingShareImportResult(routine, true);
  });
}
