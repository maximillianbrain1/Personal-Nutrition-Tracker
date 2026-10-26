import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/features/depth_capture/depth_portion.dart';
import 'package:opennutritracker/features/training_sharing/training_share.dart';
import 'package:opennutritracker/features/training_sharing/training_share_importer.dart';
import 'package:opennutritracker/features/training/data/training_repository.dart';
import 'package:opennutritracker/features/training/domain/training_models.dart';
import 'package:opennutritracker/features/training/domain/training_catalog.dart';
import '../helpers/fake_hive_db_provider.dart';

TrainingRoutine fixtureRoutine() => TrainingRoutine(
  id: 'local-private-id',
  name: 'Two exercises',
  notes: 'private note',
  exercises: [
    for (var i = 0; i < 2; i++)
      RoutineExercise(
        id: 'local-exercise-$i',
        exercise: TrainingCatalog.exercises[i],
        sets: [
          TrainingSet(
            id: 'local-set-$i',
            targetRepsMin: 8,
            targetRepsMax: 12,
            restSeconds: 90,
          ),
        ],
      ),
  ],
);
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'intrinsics rotate calibrated dimensions and reject unreliable depth',
    () {
      final r = DepthReference.fromIntrinsics(
        distanceMetres: .4,
        fx: 1000,
        fy: 1000,
        widthPixels: 2000,
        heightPixels: 1000,
        validFraction: .8,
      );
      expect(r.frameWidthCm, 40);
      expect(r.frameHeightCm, 80);
      for (final fraction in [0.0, .49, double.nan, double.infinity]) {
        expect(
          () => DepthReference.fromIntrinsics(
            distanceMetres: .4,
            fx: 1000,
            fy: 1000,
            widthPixels: 2000,
            heightPixels: 1000,
            validFraction: fraction,
          ),
          throwsFormatException,
        );
      }
      expect(
        () => DepthReference.fromIntrinsics(
          distanceMetres: 1.3,
          fx: 1000,
          fy: 1000,
          widthPixels: 2000,
          heightPixels: 1000,
          validFraction: 1,
        ),
        throwsFormatException,
      );
    },
  );
  test(
    'portion requires explicit finite dimensions density and bounded mass',
    () {
      expect(
        const DepthPortion(
          widthCm: 10,
          lengthCm: 10,
          heightCm: 2,
          densityGPerMl: 1,
          shape: PortionShape.box,
        ).grams,
        200,
      );
      expect(
        const DepthPortion(
          widthCm: 10,
          lengthCm: 10,
          heightCm: 2,
          densityGPerMl: 1,
        ).grams,
        closeTo(200 * math.pi / 6, .00001),
      );
      for (final d in [0.0, -1.0, double.nan, double.infinity, 4.0]) {
        expect(
          DepthPortion(
            widthCm: 10,
            lengthCm: 10,
            heightCm: 2,
            densityGPerMl: d,
          ).grams,
          isNull,
        );
      }
      expect(
        const DepthPortion(
          widthCm: 100,
          lengthCm: 100,
          heightCm: 50,
          densityGPerMl: 1,
        ).grams,
        isNull,
      );
    },
  );
  test(
    'routine roundtrip preserves definition and attribution without private IDs or notes',
    () {
      final share = TrainingShare.routine(fixtureRoutine());
      expect(share.encode(), isNot(contains('private')));
      final json = TrainingShare.decode(share.encode()),
          link = TrainingShare.decode(share.portableLink!),
          manual = TrainingShare.decode(share.sharingCode);
      expect(json.fingerprint, share.fingerprint);
      expect(link.fingerprint, share.fingerprint);
      expect(manual.fingerprint, share.fingerprint);
      expect(
        TrainingShare.routine(fixtureRoutine()).importedRoutineId,
        share.importedRoutineId,
      );
      final routine = json.asRoutine();
      expect(routine.exercises.first.sets.first.targetRepsMin, 8);
      expect(
        routine.exercises.first.id,
        isNot(fixtureRoutine().exercises.first.id),
      );
    },
  );
  test(
    'workout preview contains selected performance but imports only a routine',
    () {
      final workout = TrainingSession(
        id: 'private-session',
        name: 'Workout',
        notes: 'private note',
        startedAt: DateTime(2026),
        status: TrainingSessionStatus.completed,
        exercises: [
          SessionExercise(
            id: 'private-exercise',
            exercise: TrainingCatalog.exercises.first,
            sets: [
              TrainingSet(
                id: 'private-set',
                status: TrainingSetStatus.completed,
                reps: 8,
                loadKg: 60,
                repsInReserve: 2,
              ),
            ],
          ),
        ],
      );
      final share = TrainingShare.workout(workout),
          decoded = TrainingShare.decode(
            TrainingShare.workout(workout).encode(),
          );
      expect(share.encode(), isNot(contains('private')));
      expect(decoded.results!.first.first['loadKg'], 60);
      expect(
        decoded.asRoutine().exercises.first.sets.first.status,
        TrainingSetStatus.pending,
      );
      expect(decoded.asRoutine().exercises.first.sets.first.loadKg, isNull);
    },
  );
  test('routine target loads survive portable links and invalid loads are rejected', () {
    final routine = fixtureRoutine();
    final loaded = routine.copyWith(exercises: [for (final e in routine.exercises) e.copyWith(sets: [for (final set in e.sets) set.copyWith(targetLoadKg: 42.5)])]);
    final share = TrainingShare.routine(loaded);
    final decoded = TrainingShare.decode(share.portableLink!);
    expect(decoded.asRoutine().exercises.first.sets.first.targetLoadKg,42.5);
    expect(TrainingShare.decode(share.sharingCode).fingerprint, share.fingerprint);
    for (final loads in [[], [[-1],[0]], [[2001],[0]], [['42'],[0]]]) {
      expect(() => TrainingShare.decode(jsonEncode({...share.toJson(), 'targetLoads': loads})), throwsFormatException);
    }
  });
  test(
    'hostile envelopes links nesting size and result values are rejected',
    () {
      final share = TrainingShare.routine(fixtureRoutine());
      for (final input in [
        '',
        '[]',
        '{',
        'x' * 400001,
        '${'[' * 40}0${']' * 40}',
        'breakscale://share?data=abc&data=def',
        'breakscale://user@share?data=abc',
        'breakscale://share:99?data=abc',
        'breakscale://share?data=%%%',
      ]) {
        expect(() => TrainingShare.decode(input), throwsA(isA<Exception>()));
      }
      final base = share.toJson();
      expect(
        () => TrainingShare.decode(jsonEncode({...base, 'version': 2})),
        throwsFormatException,
      );
      expect(
        () => TrainingShare.decode(jsonEncode({...base, 'profile': 'secret'})),
        throwsFormatException,
      );
      for (final results in [
        [],
        [
          [
            {'status': 'completed', 'loadKg': -1},
          ],
          [
            {'status': 'completed'},
          ],
        ],
        [
          [
            {'status': 'completed', 'reps': 1.5},
          ],
          [
            {'status': 'completed'},
          ],
        ],
        [
          [
            {'status': 'completed', 'profile': 'secret'},
          ],
          [
            {'status': 'completed'},
          ],
        ],
      ]) {
        expect(
          () => TrainingShare.decode(jsonEncode({...base, 'results': results})),
          throwsFormatException,
        );
      }
    },
  );
  test(
    'encrypted imports are idempotent preserve edits and reject changed profiles',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'training-share-qa',
      );
      Hive.init(directory.path);
      final box = await Hive.openBox<String>(
        'training',
        encryptionCipher: HiveAesCipher(List.generate(32, (i) => i)),
      );
      final db = FakeHiveDBProvider(trainingBox: box),
          repository = TrainingRepository(FakeHiveDBProvider(trainingBox: box));
      final importer = TrainingShareImporter(db, repository),
          share = TrainingShare.routine(fixtureRoutine());
      try {
        final result = await importer.import(
          share,
          profile: db.activeProfileId,
        );
        expect(result.created, isTrue);
        await repository.saveRoutine(
          result.routine.copyWith(name: 'My edited name'),
        );
        final again = await importer.import(
          TrainingShare.decode(share.encode()),
          profile: db.activeProfileId,
        );
        expect(again.created, isFalse);
        expect(again.routine.name, 'My edited name');
        final copy = await importer.import(
          share,
          profile: db.activeProfileId,
          anotherCopy: true,
        );
        expect(copy.created, isTrue);
        expect(copy.routine.id, isNot(result.routine.id));
        expect(repository.sessions, isEmpty);
        db.activeProfileId = 'other';
        expect(
          () => importer.import(share, profile: 'test-profile'),
          throwsStateError,
        );
        repository.dispose();
        final restored = TrainingRepository(
          FakeHiveDBProvider(trainingBox: box),
        );
        await restored.load();
        expect(
          restored.routines.any((r) => r.name == 'My edited name'),
          isTrue,
        );
        restored.dispose();
      } finally {
        await Hive.close();
        await directory.delete(recursive: true);
      }
    },
  );
}
