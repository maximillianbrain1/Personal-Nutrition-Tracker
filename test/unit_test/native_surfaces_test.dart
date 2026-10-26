import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/native_surfaces/native_surfaces.dart';
import 'package:opennutritracker/features/training/domain/training_models.dart';

void main() {
  final now = DateTime(2026, 10, 25, 12);
  TrainingSession session({
    DateTime? deadline,
    TrainingSessionStatus status = TrainingSessionStatus.inProgress,
  }) => TrainingSession(
    id: 'workout',
    startedAt: now.subtract(const Duration(minutes: 10)),
    status: status,
    restEndsAt: deadline ?? now.add(const Duration(seconds: 90)),
  );
  Map<String, dynamic> command() => {
    'id': 'command',
    'profile': surfaceProfileToken('a'),
    'session': 'workout',
    'expected': session().restEndsAt!.millisecondsSinceEpoch,
    'replacement': now.add(const Duration(seconds: 120)).millisecondsSinceEpoch,
  };
  test(
    'snapshot expiry stops at food/calendar boundary and two-hour staleness limit',
    () {
      expect(surfaceExpiry(now, 0), now.add(const Duration(hours: 2)));
      expect(
        surfaceExpiry(DateTime(2026, 10, 25, 23, 30), 240),
        DateTime(2026, 10, 26),
      );
      expect(
        surfaceExpiry(DateTime(2026, 10, 25, 3, 30), 240),
        DateTime(2026, 10, 25, 4),
      );
      expect(
        surfaceExpiry(DateTime(2026, 11, 1, 23, 30), 240),
        DateTime(2026, 11, 2),
      );
    },
  );
  test(
    'rest commands require the exact profile session and saved deadline',
    () {
      expect(matchesRestCommand(session(), command(), 'a', now), isTrue);
      expect(matchesRestCommand(session(), command(), 'b', now), isFalse);
      expect(
        matchesRestCommand(
          session(),
          {...command(), 'session': 'another'},
          'a',
          now,
        ),
        isFalse,
      );
      expect(
        matchesRestCommand(
          session(status: TrainingSessionStatus.completed),
          command(),
          'a',
          now,
        ),
        isFalse,
      );
      expect(
        matchesRestCommand(
          session(status: TrainingSessionStatus.paused),
          command(),
          'a',
          now,
        ),
        isFalse,
      );
    },
  );
  test(
    'deadline comparison makes retries idempotent after save or relaunch',
    () {
      final c = command();
      final changed = session(
        deadline: DateTime.fromMillisecondsSinceEpoch(c['replacement'] as int),
      );
      expect(matchesRestCommand(changed, c, 'a', now), isFalse);
      expect(
        matchesRestCommand(
          session().copyWith(clearRestEndsAt: true),
          {...c, 'replacement': null},
          'a',
          now,
        ),
        isFalse,
      );
    },
  );
  test('malformed and implausible controls cannot mutate a saved timer', () {
    for (final value in [
      double.nan,
      double.infinity,
      '120',
      now.add(const Duration(hours: 1)).millisecondsSinceEpoch,
      now.subtract(const Duration(minutes: 1)).millisecondsSinceEpoch,
    ]) {
      expect(
        matchesRestCommand(
          session(),
          {...command(), 'replacement': value},
          'a',
          now,
        ),
        isFalse,
      );
    }
    expect(
      matchesRestCommand(
        session(),
        {...command(), 'expected': double.nan},
        'a',
        now,
      ),
      isFalse,
    );
    expect(
      matchesRestCommand(
        session(),
        {...command(), 'replacement': null},
        'a',
        now,
      ),
      isTrue,
    );
  });
  test('absolute timer deadline is preserved as time passes/backgrounds', () {
    final saved = session();
    final encoded = saved.toJson();
    final restored = TrainingSession.fromJson(encoded);
    expect(restored.restEndsAt, saved.restEndsAt);
    expect(
      restored.restEndsAt!
          .difference(now.add(const Duration(seconds: 60)))
          .inSeconds,
      30,
    );
    expect(
      restored.restEndsAt!
          .difference(now.add(const Duration(seconds: 100)))
          .inSeconds,
      -10,
    );
  });
}
