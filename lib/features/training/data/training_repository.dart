import 'dart:async';
import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/dbo/physical_activity_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/domain/entity/physical_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/utils/calc/calorie_goal_calc.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/calc/macro_calc.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/features/training/domain/training_catalog.dart';
import 'package:opennutritracker/features/training/domain/training_models.dart';
import 'package:synchronized/synchronized.dart';

/// Profile-scoped encrypted training documents. A durable after-image journal
/// makes diary projections replayable without incrementing calorie goals twice.
class TrainingRepository extends ChangeNotifier {
  final HiveDBProvider _db;
  final VoidCallback? onDiaryChanged;
  final Future<double?> Function(DateTime)? fixedCalorieTarget;
  final _lock = Lock();
  Map<String, dynamic> _state = _empty();
  String? _loadedProfile;
  String? _lastPersistedRaw;
  List<TrainingSession>? _sessionsCache;
  List<TrainingExercise>? _customExercisesCache;
  List<TrainingExercise>? _exercisesCache;
  List<TrainingRoutine>? _routinesCache;
  List<TrainingProgram>? _programsCache;
  List<ScheduledWorkout>? _schedulesCache;
  TrainingPreferences? _preferencesCache;
  bool isLoading = false;
  String? error;
  StreamSubscription<BoxEvent>? _changes;

  void _setState(Map<String, dynamic> next, {String? persistedRaw}) {
    _state = next;
    _lastPersistedRaw = persistedRaw;
    _sessionsCache = null;
    _customExercisesCache = null;
    _exercisesCache = null;
    _routinesCache = null;
    _programsCache = null;
    _schedulesCache = null;
    _preferencesCache = null;
  }

  bool get isLoaded => _loadedProfile == _db.activeProfileId;

  TrainingRepository(this._db, {this.onDiaryChanged,this.fixedCalorieTarget}) {
    _db.addListener(_profileChanged);
  }

  static Map<String, dynamic> _empty() => {
    'schemaVersion': 1,
    'sessions': <dynamic>[],
    'routines': <dynamic>[],
    'customExercises': <dynamic>[],
    'programs': <dynamic>[],
    'schedules': <dynamic>[],
    'preferences': TrainingPreferences().toJson(),
    'ignoredHealthIds': <String>[],
  };

  List<T> _read<T>(String key, T Function(Map<String, dynamic>) parse) =>
      (_state[key] as List? ?? [])
          .map((e) => parse(Map<String, dynamic>.from(e as Map)))
          .toList(growable: false);

  List<TrainingSession> get sessions => _sessionsCache ??= List.unmodifiable(
    _read('sessions', TrainingSession.fromJson)
      ..sort((a, b) => b.startedAt.compareTo(a.startedAt)),
  );
  List<TrainingExercise> get customExercises => _customExercisesCache ??=
      List.unmodifiable(_read('customExercises', TrainingExercise.fromJson));
  List<TrainingExercise> get exercises => _exercisesCache ??= List.unmodifiable(
    {
      for (final e in TrainingCatalog.exercises) e.id: e,
      for (final e in TrainingCatalog.bundledExercises) e.id: e,
      for (final e in customExercises) e.id: e,
    }.values.where((e) => !e.archived),
  );
  List<TrainingRoutine> get routines => _routinesCache ??= List.unmodifiable(
    {
      for (final r in TrainingCatalog.routines) r.id: r,
      for (final r in _read('routines', TrainingRoutine.fromJson)) r.id: r,
    }.values.where((r) => !r.archived),
  );
  List<TrainingProgram> get programs => _programsCache ??= List.unmodifiable(
    _read('programs', TrainingProgram.fromJson).where((p) => !p.archived),
  );
  List<ScheduledWorkout> get schedules => _schedulesCache ??=
      List.unmodifiable(_read('schedules', ScheduledWorkout.fromJson));
  TrainingPreferences get preferences =>
      _preferencesCache ??= TrainingPreferences.fromJson(
        Map<String, dynamic>.from(_state['preferences'] as Map),
      );

  void _profileChanged() {
    _loadedProfile = null;
    _setState(_empty());
    notifyListeners();
    unawaited(load());
  }

  Future<void> load() => _lock.synchronized(_load);

  Future<void> ensureLoaded() => _lock.synchronized(() async {
    if (_loadedProfile == _db.activeProfileId && error == null) return;
    await _load();
  });

  Future<void> _load() async {
    isLoading = true;
    error = null;
    try {
      final profile = _db.activeProfileId;
      final box = _db.trainingBox;
      final raw = box.get('state');
      final next = raw == null ? _empty() : _decode(raw);
      final replayed = await _replay(box, next);
      if (profile != _db.activeProfileId) return;
      _setState(next, persistedRaw: replayed ? box.get('state') : raw);
      _loadedProfile = profile;
      await _changes?.cancel();
      _changes = box.watch(key: 'state').listen((event) {
        // A profile wipe must also discard in-memory history immediately.
        if (event.deleted) {
          _setState(_empty());
          notifyListeners();
        }
      });
    } catch (e) {
      error = e.toString();
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  static Map<String, dynamic> _decode(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is! Map || decoded['schemaVersion'] != 1) {
      throw const FormatException('Unsupported training backup version');
    }
    return Map<String, dynamic>.from(decoded);
  }

  Future<void> _mutate(
    void Function(Map<String, dynamic>) change, {
    bool project = false,
    bool Function(Map<String, dynamic> before, Map<String, dynamic> after)?
    shouldProject,
    List<String> removeActivityIds = const [],
  }) {
    // Capture the initiating profile before a save can wait behind another
    // operation. The lock must never redirect queued work to a new profile.
    final profile = _db.activeProfileId;
    return _lock.synchronized(() async {
      if (profile != _db.activeProfileId) {
        throw StateError('Profile changed; reopen Training before saving');
      }
      if (_loadedProfile != _db.activeProfileId) await _load();
      if (error != null) throw StateError(error!);
      if (profile != _db.activeProfileId) {
        throw StateError('Profile changed; reopen Training before saving');
      }
      final box = _db.trainingBox;
      final persisted = box.get('state');
      if (persisted != null && persisted != _lastPersistedRaw) {
        final pending = _decode(persisted);
        final replayed = await _replay(box, pending);
        _setState(pending, persistedRaw: replayed ? box.get('state') : persisted);
      }
      final next = _decode(jsonEncode(_state));
      change(next);
      _validate(next);
      final needsProject = project || (shouldProject?.call(_state, next) ?? false);
      if (needsProject) {
        next['projection'] = await _projection(next, removeActivityIds);
      }
      if (profile != _db.activeProfileId) {
        throw StateError('Profile changed; reopen Training before saving');
      }
      // Journal and source documents are persisted in one Hive write.
      final encoded = jsonEncode(next);
      await box.put('state', encoded);
      if (needsProject) {
        // Replay the durable JSON representation on both normal saves and crash
        // recovery. DBO.toJson can retain nested DBO objects until JSON encoding.
        final committed = _decode(box.get('state')!);
        await _replay(box, committed);
        if (profile == _db.activeProfileId) {
          _setState(committed, persistedRaw: box.get('state'));
        }
      } else if (profile == _db.activeProfileId) {
        _setState(next, persistedRaw: encoded);
      }
      notifyListeners();
    });
  }

  static void _upsert(
    Map<String, dynamic> state,
    String key,
    String id,
    Map<String, dynamic> value,
  ) {
    final rows = List<dynamic>.from(state[key] as List);
    rows.removeWhere((e) => e['id'] == id);
    rows.add(value);
    state[key] = rows;
  }

  Future<void> saveSession(TrainingSession session) => _mutate(
    (next) {
      var value = session;
      if (value.creditedKcal < 0 || !value.creditedKcal.isFinite) {
        throw ArgumentError('Calorie credit must be finite and non-negative');
      }
      final active = (next['sessions'] as List).any(
        (e) =>
            e['id'] != value.id &&
            (e['status'] == 'inProgress' || e['status'] == 'paused'),
      );
      if (active &&
          (value.status == TrainingSessionStatus.inProgress ||
              value.status == TrainingSessionStatus.paused)) {
        throw StateError('Finish or cancel the active workout first');
      }
      final offset = _db.appConfigBox.get('ConfigKey');
      final boundary =
          (offset?.dayStartOffsetHours ?? 0) * 60 +
          (offset?.dayStartOffsetMinutes ?? 0);
      value = value.copyWith(
        activityId: value.activityId ?? 'training:${value.id}',
        logicalDay:
            value.logicalDay ??
            DayBoundaryCalc.logicalDayOfMinutes(value.startedAt, boundary),
      );
      _upsert(next, 'sessions', value.id, value.toJson());
      if (value.scheduledWorkoutId != null) {
        final planned = (next['schedules'] as List).firstWhereOrNull(
          (e) => e['id'] == value.scheduledWorkoutId,
        );
        if (planned != null) {
          planned['sessionId'] = value.id;
          planned['status'] = value.status == TrainingSessionStatus.completed
              ? 'completed'
              : 'planned';
        }
      }
    },
    shouldProject: (before, _) {
      if (session.status == TrainingSessionStatus.completed) return true;
      final old = (before['sessions'] as List).firstWhereOrNull(
        (e) => e['id'] == session.id,
      );
      return old != null && old['status'] == 'completed';
    },
  );

  Future<void> deleteSession(String id) => _mutate(
    (next) {
      final old = (next['sessions'] as List).firstWhereOrNull(
        (e) => e['id'] == id,
      );
      if (old != null) {
        next['ignoredHealthIds'] = {
          ...(next['ignoredHealthIds'] as List? ?? []).cast<String>(),
          for (final link in old['healthLinks'] as List? ?? [])
            link['externalId'] as String,
        }.toList();
      }
      (next['sessions'] as List).removeWhere((e) => e['id'] == id);
      for (final schedule in next['schedules'] as List) {
        if (schedule['sessionId'] == id) {
          schedule['sessionId'] = null;
          schedule['status'] = 'planned';
        }
      }
    },
    shouldProject: (before, _) {
      final old = (before['sessions'] as List).firstWhereOrNull(
        (e) => e['id'] == id,
      );
      return old != null && old['status'] == 'completed';
    },
  );

  Future<void> saveRoutine(TrainingRoutine value) =>
      _mutate((next) => _upsert(next, 'routines', value.id, value.toJson()));
  Future<void> deleteRoutine(String id) {
    final routine = routines.firstWhere((e) => e.id == id);
    return saveRoutine(routine.copyWith(archived: true));
  }

  Future<void> saveExercise(TrainingExercise value) => _mutate(
    (next) => _upsert(
      next,
      'customExercises',
      value.id,
      value.copyWith(isCustom: true).toJson(),
    ),
  );
  Future<void> saveProgram(TrainingProgram value) =>
      _mutate((next) => _upsert(next, 'programs', value.id, value.toJson()));
  Future<void> deleteProgram(String id) => _mutate((next) {
    (next['programs'] as List).removeWhere((e) => e['id'] == id);
  });
  Future<void> saveSchedule(ScheduledWorkout value) =>
      _mutate((next) => _upsert(next, 'schedules', value.id, value.toJson()));
  Future<void> deleteSchedule(String id) => _mutate((next) {
    (next['schedules'] as List).removeWhere((e) => e['id'] == id);
  });
  Future<void> savePreferences(TrainingPreferences value) =>
      _mutate((next) => next['preferences'] = value.toJson());

  /// Flat, explicit local backup; never passed to household sharing.
  Map<String, String> exportCsv() {
    String csv(List<List<Object?>> rows) => rows
        .map(
          (row) => row
              .map(
                (value) =>
                    '"${(value ?? '').toString().replaceAll('"', '""')}"',
              )
              .join(','),
        )
        .join('\r\n');
    return {
      'training_sets.csv': csv([
        [
          'session_id',
          'exercise_id',
          'set_id',
          'status',
          'load_kg',
          'reps',
          'rir',
          'rpe',
          'rest_seconds',
          'completed_at',
        ],
        for (final session in sessions)
          for (final exercise in session.exercises)
            for (final set in exercise.sets)
              [
                session.id,
                exercise.exercise.id,
                set.id,
                set.status.name,
                set.loadKg,
                set.reps,
                set.repsInReserve,
                set.rpe,
                set.restSeconds,
                set.completedAt?.toIso8601String(),
              ],
      ]),
    };
  }

  String exportJson() {
    if (_loadedProfile != _db.activeProfileId || error != null) {
      throw StateError('Load training data before exporting');
    }
    final export = Map<String, dynamic>.from(_state)..remove('projection');
    return const JsonEncoder.withIndent('  ').convert(export);
  }

  /// Same-ID identical imports are no-ops; divergent revisions are rejected
  /// instead of silently rewriting completed history or severing references.
  Future<void> importJson(String raw) {
    final incoming = _decode(raw)..remove('projection');
    _validate(incoming);
    return _mutate((next) {
      for (final key in [
        'sessions',
        'routines',
        'customExercises',
        'programs',
        'schedules',
      ]) {
        final rows = List<dynamic>.from(next[key] as List);
        for (final row in incoming[key] as List? ?? []) {
          final old = rows.firstWhereOrNull((e) => e['id'] == row['id']);
          if (old != null && !const DeepCollectionEquality().equals(old, row)) {
            throw FormatException('Conflicting training record: ${row['id']}');
          }
          if (old == null) rows.add(row);
        }
        next[key] = rows;
      }
      next['ignoredHealthIds'] = {
        ...(next['ignoredHealthIds'] as List? ?? []).cast<String>(),
        ...(incoming['ignoredHealthIds'] as List? ?? []).cast<String>(),
      }.toList();
      if (incoming['preferences'] != null) {
        next['preferences'] = incoming['preferences'];
      }
    }, project: true);
  }

  Future<List<UserActivityEntity>> healthCandidates(
    TrainingSession session,
  ) async {
    final end = session.endedAt ?? DateTime.now();
    return _db.userActivityBox.values
        .where(
          (a) =>
              a.externalId != null &&
              a.trainingSessionId == null &&
              (a.physicalActivityDBO.code == '02050' ||
                  a.physicalActivityDBO.code == '02055') &&
              a.date.isBefore(end.add(const Duration(minutes: 15))) &&
              a.date
                  .add(Duration(seconds: (a.duration * 60).round()))
                  .isAfter(
                    session.startedAt.subtract(const Duration(minutes: 15)),
                  ),
        )
        .map(UserActivityEntity.fromUserActivityDBO)
        .toList();
  }

  Future<void> linkHealthWorkout(String sessionId, String activityId) async {
    final source = _db.userActivityBox.values.firstWhere(
      (a) => a.id == activityId,
    );
    if (source.externalId == null || source.trainingSessionId != null) {
      throw StateError('This health workout is already linked or unavailable');
    }
    await _mutate(
      (next) {
        final row = (next['sessions'] as List).firstWhere(
          (e) => e['id'] == sessionId,
        );
        final session = TrainingSession.fromJson(
          Map<String, dynamic>.from(row),
        );
        final linked = session.copyWith(
          reportedKcal: source.sourceReportedKcal ?? source.burnedKcal,
          healthLinks: [
            ...session.healthLinks,
            HealthWorkoutLink(
              platform: 'health',
              externalId: source.externalId!,
              start: source.date,
              end: source.date.add(
                Duration(seconds: (source.duration * 60).round()),
              ),
              reportedKcal: source.sourceReportedKcal ?? source.burnedKcal,
            ),
          ],
        );
        _upsert(next, 'sessions', sessionId, linked.toJson());
      },
      project: true,
      removeActivityIds: [activityId],
    );
  }

  static void _validate(Map<String, dynamic> state) {
    Never invalid(String message) => throw FormatException(message);
    void finite(
      double? value,
      String label, {
      double minimum = 0,
      double? maximum,
    }) {
      if (value != null &&
          (!value.isFinite ||
              value < minimum ||
              maximum != null && value > maximum)) {
        invalid('Invalid $label');
      }
    }

    void identity(String id) {
      if (id.trim().isEmpty) invalid('Training ID cannot be empty');
    }

    void unique(Iterable<String> ids, String label) {
      final seen = <String>{};
      for (final id in ids) {
        identity(id);
        if (!seen.add(id)) invalid('Duplicate $label ID');
      }
    }

    void enumValue(Map row, String key, Iterable<Enum> values) {
      final value = row[key];
      if (value != null && !values.any((e) => e.name == value)) {
        invalid('Unknown training $key');
      }
    }

    void validateExercise(TrainingExercise exercise) {
      identity(exercise.id);
      if (exercise.name.trim().isEmpty || exercise.version < 1) {
        invalid('Invalid exercise definition');
      }
      for (final weight in exercise.muscles.values) {
        finite(weight, 'muscle contribution', maximum: 1);
      }
      final measurement = exercise.measurement;
      final convention = exercise.loadConvention;
      if (measurement == ExerciseMeasurement.assistedReps &&
              convention != LoadConvention.assistance ||
          measurement == ExerciseMeasurement.bodyweightReps &&
              convention != LoadConvention.addedBodyweight &&
              convention != LoadConvention.none ||
          measurement == ExerciseMeasurement.weightReps &&
              convention != LoadConvention.total &&
              convention != LoadConvention.perDumbbell) {
        invalid('Incompatible exercise measurement and load convention');
      }
    }

    void validateSets(List<TrainingSet> sets, TrainingExercise exercise) {
      unique(sets.map((s) => s.id), 'set');
      final ids = sets.map((s) => s.id).toSet();
      for (final set in sets) {
        finite(set.loadKg, 'set load');
        finite(set.targetLoadKg, 'target load');
        finite(set.durationSeconds, 'set duration');
        finite(set.distanceMeters, 'set distance');
        finite(set.restSeconds, 'rest duration');
        finite(set.rpe, 'effort', minimum: 1, maximum: 10);
        finite(set.repsInReserve, 'reps in reserve', maximum: 10);
        if (set.reps != null && set.reps! < 0 ||
            set.targetRepsMin != null && set.targetRepsMin! < 0 ||
            set.targetRepsMax != null && set.targetRepsMax! < 0 ||
            set.targetRepsMin != null &&
                set.targetRepsMax != null &&
                set.targetRepsMin! > set.targetRepsMax!) {
          invalid('Invalid repetition count or target range');
        }
        if (set.parentSetId != null &&
            (!ids.contains(set.parentSetId) || set.parentSetId == set.id)) {
          invalid('Invalid parent set reference');
        }
        final visited = <String>{set.id};
        var parent = set.parentSetId;
        while (parent != null) {
          if (!visited.add(parent)) invalid('Circular parent set reference');
          parent = sets.firstWhere((s) => s.id == parent).parentSetId;
        }
        if (set.status == TrainingSetStatus.completed &&
            !set.validFor(exercise.measurement)) {
          invalid('Completed set is missing valid measurements');
        }
      }
    }

    // Reject unknown enum values before model parsing can apply compatibility
    // defaults. Missing optional fields still receive their version-1 defaults.
    void checkNested(dynamic value) {
      if (value is List) {
        for (final child in value) {
          checkNested(child);
        }
      } else if (value is Map) {
        if (value['schemaVersion'] != null && value['schemaVersion'] != 1) {
          invalid('Unsupported nested training schema version');
        }
        enumValue(value, 'measurement', ExerciseMeasurement.values);
        enumValue(value, 'loadConvention', LoadConvention.values);
        enumValue(value, 'side', TrainingSide.values);
        enumValue(value, 'weightUnit', TrainingWeightUnit.values);
        if (value.containsKey('targetRepsMin') || value.containsKey('loadKg')) {
          enumValue(value, 'type', TrainingSetType.values);
          enumValue(value, 'status', TrainingSetStatus.values);
        } else if (value.containsKey('startedAt')) {
          enumValue(value, 'status', TrainingSessionStatus.values);
        } else if (value.containsKey('routineId') &&
            value.containsKey('date')) {
          enumValue(value, 'status', ScheduledWorkoutStatus.values);
        }
        for (final child in value.values) {
          checkNested(child);
        }
      }
    }

    checkNested(state);
    for (final key in [
      'sessions',
      'routines',
      'customExercises',
      'programs',
      'schedules',
    ]) {
      if (state[key] is! List) invalid('Missing training dataset: $key');
      final ids = <String>[];
      for (final row in state[key] as List) {
        if (row is! Map || row['id'] is! String) {
          invalid('Invalid training record in $key');
        }
        ids.add(row['id'] as String);
      }
      unique(ids, key);
    }
    final sessions = (state['sessions'] as List)
        .map(
          (e) => TrainingSession.fromJson(Map<String, dynamic>.from(e as Map)),
        )
        .toList();
    if (sessions.where((s) => s.isActive).length > 1) {
      invalid('Backup contains multiple active workouts');
    }
    unique(sessions.map((s) => s.activityId).whereType<String>(), 'activity');
    final links = <String>{};
    for (final session in sessions) {
      finite(session.creditedKcal, 'workout calorie credit');
      finite(session.reportedKcal, 'reported workout energy');
      finite(session.bodyWeightKg, 'body weight', minimum: .01);
      finite(session.pausedSeconds, 'paused duration');
      if (session.revision < 1 ||
          session.routineRevision < 1 ||
          session.timezoneOffsetMinutes.abs() > 24 * 60 ||
          session.endedAt != null &&
              session.endedAt!.isBefore(session.startedAt) ||
          session.pausedAt != null &&
              session.pausedAt!.isBefore(session.startedAt) ||
          session.status == TrainingSessionStatus.completed &&
              session.endedAt == null ||
          session.status == TrainingSessionStatus.paused &&
              session.pausedAt == null) {
        invalid('Invalid workout status or timing');
      }
      if (session.endedAt != null &&
          session.pausedSeconds >
              session.endedAt!.difference(session.startedAt).inMilliseconds /
                  1000) {
        invalid('Paused duration exceeds workout duration');
      }
      unique(session.exercises.map((e) => e.id), 'performed exercise');
      for (final exercise in session.exercises) {
        validateExercise(exercise.exercise);
        validateSets(exercise.sets, exercise.exercise);
        for (final set in exercise.sets) {
          if (set.completedAt != null &&
                  set.completedAt!.isBefore(session.startedAt) ||
              set.completedAt != null &&
                  session.endedAt != null &&
                  set.completedAt!.isAfter(session.endedAt!)) {
            invalid('Set completion falls outside the workout');
          }
        }
      }
      for (final link in session.healthLinks) {
        identity(link.externalId);
        if (link.platform.trim().isEmpty || !links.add(link.externalId)) {
          invalid('Health workout linked more than once or missing platform');
        }
        finite(link.reportedKcal, 'health workout energy');
        if (link.start != null &&
            link.end != null &&
            link.end!.isBefore(link.start!)) {
          invalid('Invalid health workout timing');
        }
      }
    }
    for (final row in state['routines'] as List) {
      final routine = TrainingRoutine.fromJson(Map<String, dynamic>.from(row));
      if (routine.name.trim().isEmpty ||
          routine.revision < 1 ||
          !routine.progressionIncrementKg.isFinite ||
          routine.progressionIncrementKg <= 0) {
        invalid('Invalid routine name, revision or progression increment');
      }
      unique(routine.exercises.map((e) => e.id), 'routine exercise');
      for (final exercise in routine.exercises) {
        validateExercise(exercise.exercise);
        validateSets(exercise.sets, exercise.exercise);
      }
    }
    for (final row in state['customExercises'] as List) {
      validateExercise(
        TrainingExercise.fromJson(Map<String, dynamic>.from(row)),
      );
    }
    for (final row in state['programs'] as List) {
      final program = TrainingProgram.fromJson(Map<String, dynamic>.from(row));
      if (program.name.trim().isEmpty || program.revision < 1) {
        invalid('Invalid program');
      }
      unique(program.days.map((d) => d.id), 'program day');
      for (final day in program.days) {
        if (day.name.trim().isEmpty ||
            !day.isRestDay && (day.routineId?.trim().isEmpty ?? true)) {
          invalid('Program workout days require a routine');
        }
      }
    }
    for (final row in state['schedules'] as List) {
      final schedule = ScheduledWorkout.fromJson(
        Map<String, dynamic>.from(row),
      );
      identity(schedule.routineId);
      if (schedule.status == ScheduledWorkoutStatus.completed &&
          schedule.sessionId == null) {
        invalid('Completed schedule requires its workout');
      }
    }
    final preferences = TrainingPreferences.fromJson(
      Map<String, dynamic>.from(state['preferences'] as Map),
    );
    finite(preferences.defaultRestSeconds, 'default rest duration');
    finite(preferences.recoveryHours, 'recovery half-life', minimum: .01);
    if (preferences.recoveryModelVersion != 1) {
      invalid('Unsupported recovery model version');
    }
  }

  Future<Map<String, dynamic>> _projection(
    Map<String, dynamic> next,
    List<String> removeActivityIds,
  ) async {
    final config = ConfigEntity.fromConfigDBO(
      await ConfigDataSource(_db).getConfig(),
    );
    final boundary = config.dayStartOffsetTotalMinutes;
    final existing = _db.userActivityBox.values.toList();
    final after = <UserActivityDBO>[];
    for (final row in next['sessions'] as List) {
      final session = TrainingSession.fromJson(Map<String, dynamic>.from(row));
      if (session.status != TrainingSessionStatus.completed) continue;
      after.add(
        UserActivityDBO(
          session.activityId ?? 'training:${session.id}',
          session.durationSeconds / 60,
          session.creditedKcal,
          session.startedAt,
          PhysicalActivityDBO.fromPhysicalActivityEntity(
            PhysicalActivityEntity.customNamed(session.name),
          ),
          userKcal: session.creditedKcal,
          trainingSessionId: session.id,
          externalId: session.healthLinks.firstOrNull?.externalId,
          sourceReportedKcal: session.reportedKcal,
        ),
      );
    }
    final removed = existing
        .where(
          (a) =>
              a.trainingSessionId != null || removeActivityIds.contains(a.id),
        )
        .toList();
    final deltas = <String, double>{};
    final days = <String, DateTime>{};
    void delta(UserActivityDBO a, double sign) {
      final day = DayBoundaryCalc.logicalDayOfMinutes(a.date, boundary);
      final key = day.toParsedDay();
      days[key] = day;
      deltas[key] = (deltas[key] ?? 0) + sign * a.burnedKcal;
    }

    for (final a in removed) {
      delta(a, -1);
    }
    for (final a in after) {
      delta(a, 1);
    }
    final tracked = <Map<String, dynamic>>[];
    for (final entry in deltas.entries) {
      final stored = _db.trackedDayBox.get(entry.key);
      TrackedDayDBO day;
      if (stored == null) {
        final user = _db.userBox.get('UserKey');
        if (user == null) {
          throw StateError('Complete profile setup before logging training');
        }
        final otherEnergy = existing
            .where(
              (a) =>
                  !removed.contains(a) &&
                  DayBoundaryCalc.logicalDayOfMinutes(
                        a.date,
                        boundary,
                      ).toParsedDay() ==
                      entry.key,
            )
            .fold<double>(0, (sum, a) => sum + a.burnedKcal);
        final total = CalorieGoalCalc.getTotalKcalGoal(
          UserEntity.fromUserDBO(user),
          otherEnergy +
              after
                  .where(
                    (a) =>
                        DayBoundaryCalc.logicalDayOfMinutes(
                          a.date,
                          boundary,
                        ).toParsedDay() ==
                        entry.key,
                  )
                  .fold<double>(0, (sum, a) => sum + a.burnedKcal),
          kcalUserAdjustment: config.userKcalAdjustment,
          caloriesTaperEnabled: user.caloriesTaperEnabled,
        );
        day = TrackedDayDBO(
          day: days[entry.key]!,
          calorieGoal: total,
          caloriesTracked: 0,
          carbsGoal: MacroCalc.getTotalCarbsGoal(
            total,
            userCarbsGoal: config.userCarbGoalPct,
          ),
          fatGoal: MacroCalc.getTotalFatsGoal(
            total,
            userFatsGoal: config.userFatGoalPct,
          ),
          proteinGoal: MacroCalc.getTotalProteinsGoal(
            total,
            userProteinsGoal: config.userProteinGoalPct,
          ),
        );
      } else {
        day = TrackedDayDBO.fromJson(stored.toJson());
        day.calorieGoal += entry.value;
        day.carbsGoal =
            (day.carbsGoal ?? 0) +
            MacroCalc.getTotalCarbsGoal(
              entry.value,
              userCarbsGoal: config.userCarbGoalPct,
            );
        day.fatGoal =
            (day.fatGoal ?? 0) +
            MacroCalc.getTotalFatsGoal(
              entry.value,
              userFatsGoal: config.userFatGoalPct,
            );
        day.proteinGoal =
            (day.proteinGoal ?? 0) +
            MacroCalc.getTotalProteinsGoal(
              entry.value,
              userProteinsGoal: config.userProteinGoalPct,
            );
      }
      final fixed = await fixedCalorieTarget?.call(day.day);
      if (fixed != null) {
        day.calorieGoal = fixed;
        day.carbsGoal = MacroCalc.getTotalCarbsGoal(fixed,userCarbsGoal:config.userCarbGoalPct);
        day.fatGoal = MacroCalc.getTotalFatsGoal(fixed,userFatsGoal:config.userFatGoalPct);
        day.proteinGoal = MacroCalc.getTotalProteinsGoal(fixed,userProteinsGoal:config.userProteinGoalPct);
      }
      tracked.add(day.toJson());
    }
    return {
      'removeIds': removed.map((a) => a.id).toList(),
      'activities': after.map((a) => a.toJson()).toList(),
      'days': tracked,
    };
  }

  Future<bool> _replay(Box<String> box, Map<String, dynamic> state) async {
    final journal = state['projection'] as Map?;
    if (journal == null) return false;
    final activities = _db.userActivityBox;
    final tracked = _db.trackedDayBox;
    final ids = (journal['removeIds'] as List).cast<String>().toSet();
    ids.addAll((journal['activities'] as List).map((a) => a['id'] as String));
    final deletes = activities.keys
        .where((key) => ids.contains(activities.get(key)?.id))
        .toList();
    await activities.deleteAll(deletes);
    for (final row in journal['activities'] as List) {
      final activity = UserActivityDBO.fromJson(Map<String, dynamic>.from(row));
      await activities.put('training:${activity.trainingSessionId}', activity);
    }
    for (final row in journal['days'] as List) {
      final day = TrackedDayDBO.fromJson(Map<String, dynamic>.from(row));
      await tracked.put(day.day.toParsedDay(), day);
    }
    state.remove('projection');
    await box.put('state', jsonEncode(state));
    // Publish only after activities, day totals and the recovery journal agree.
    // Ordinary set edits before completion have no diary records to refresh.
    if (ids.isNotEmpty || (journal['days'] as List).isNotEmpty) {
      onDiaryChanged?.call();
    }
    return true;
  }

  @override
  void dispose() {
    _db.removeListener(_profileChanged);
    unawaited(_changes?.cancel());
    super.dispose();
  }
}
