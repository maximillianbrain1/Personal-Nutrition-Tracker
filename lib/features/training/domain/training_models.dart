/// Training documents use named enum values and a versioned JSON contract.
/// Historical sessions embed exercise and prescription snapshots.
library;

enum MuscleGroup {
  chest,
  shoulders,
  triceps,
  biceps,
  forearms,
  abs,
  upperBack,
  lats,
  lowerBack,
  glutes,
  quadriceps,
  hamstrings,
  calves,
  adductors,
  neck,
}

enum ExerciseMeasurement {
  weightReps,
  bodyweightReps,
  assistedReps,
  duration,
  distance,
  distanceDuration,
  weightedDuration,
}

enum LoadConvention { total, perDumbbell, addedBodyweight, assistance, none }

enum TrainingSetType { warmup, working, drop, failure }

enum TrainingSetStatus { pending, completed, skipped }

enum TrainingSessionStatus { inProgress, paused, completed, cancelled }

enum TrainingSide { both, left, right }

enum ScheduledWorkoutStatus { planned, completed, skipped }

enum TrainingWeightUnit { kg, lb }

Map<String, dynamic> trainingJsonMap(dynamic value) =>
    Map<String, dynamic>.from(value as Map);
T _enum<T extends Enum>(List<T> values, dynamic raw, T fallback) =>
    values.firstWhere((v) => v.name == raw, orElse: () => fallback);
double? _number(dynamic value) =>
    value == null ? null : (value as num).toDouble();
DateTime? _date(dynamic value) =>
    value == null ? null : DateTime.parse(value as String);
void _checkVersion(Map<String, dynamic> json) {
  if ((json['schemaVersion'] as num? ?? 1) > 1) {
    throw const FormatException('Unsupported training schema version');
  }
}

/// Source-data credit travels with snapshots and reusable template copies.
class TrainingAttribution {
  final String sourceUrl,
      license,
      author,
      translationLicense,
      translationAuthor;
  const TrainingAttribution({
    required this.sourceUrl,
    required this.license,
    required this.author,
    required this.translationLicense,
    required this.translationAuthor,
  });
  Map<String, dynamic> toJson() => {
    'sourceUrl': sourceUrl,
    'license': license,
    'author': author,
    'translationLicense': translationLicense,
    'translationAuthor': translationAuthor,
  };
  factory TrainingAttribution.fromJson(Map<String, dynamic> json) =>
      TrainingAttribution(
        sourceUrl: json['sourceUrl'] as String,
        license: json['license'] as String,
        author: json['author'] as String,
        translationLicense: json['translationLicense'] as String,
        translationAuthor: json['translationAuthor'] as String,
      );
}

class TrainingExercise {
  final String id;
  final String name;
  final String equipment;
  final ExerciseMeasurement measurement;
  final LoadConvention loadConvention;
  final Map<MuscleGroup, double> muscles;
  final String instructions;
  final int version;
  final bool isCustom;
  final bool archived;
  final TrainingAttribution? attribution;
  TrainingExercise({
    required this.id,
    required this.name,
    this.equipment = 'bodyweight',
    this.measurement = ExerciseMeasurement.weightReps,
    this.loadConvention = LoadConvention.total,
    Map<MuscleGroup, double> muscles = const {},
    this.instructions = '',
    this.attribution,
    this.version = 1,
    this.isCustom = false,
    this.archived = false,
  }) : muscles = Map.unmodifiable(muscles);
  TrainingExercise copyWith({
    String? id,
    String? name,
    String? equipment,
    ExerciseMeasurement? measurement,
    LoadConvention? loadConvention,
    Map<MuscleGroup, double>? muscles,
    String? instructions,
    TrainingAttribution? attribution,
    int? version,
    bool? isCustom,
    bool? archived,
  }) => TrainingExercise(
    id: id ?? this.id,
    name: name ?? this.name,
    equipment: equipment ?? this.equipment,
    measurement: measurement ?? this.measurement,
    loadConvention: loadConvention ?? this.loadConvention,
    muscles: muscles ?? this.muscles,
    instructions: instructions ?? this.instructions,
    attribution: attribution ?? this.attribution,
    version: version ?? this.version,
    isCustom: isCustom ?? this.isCustom,
    archived: archived ?? this.archived,
  );
  Map<String, dynamic> toJson() => {
    'schemaVersion': 1,
    'id': id,
    'name': name,
    'equipment': equipment,
    'measurement': measurement.name,
    'loadConvention': loadConvention.name,
    'muscles': muscles.map((k, v) => MapEntry(k.name, v)),
    'instructions': instructions,
    if (attribution != null) 'attribution': attribution!.toJson(),
    'version': version,
    'isCustom': isCustom,
    'archived': archived,
  };
  factory TrainingExercise.fromJson(Map<String, dynamic> json) {
    _checkVersion(json);
    return TrainingExercise(
      id: json['id'] as String,
      name: json['name'] as String,
      equipment: json['equipment'] as String? ?? 'bodyweight',
      measurement: _enum(
        ExerciseMeasurement.values,
        json['measurement'],
        ExerciseMeasurement.weightReps,
      ),
      loadConvention: _enum(
        LoadConvention.values,
        json['loadConvention'],
        LoadConvention.total,
      ),
      muscles: trainingJsonMap(json['muscles'] ?? {}).map(
        (k, v) => MapEntry(MuscleGroup.values.byName(k), (v as num).toDouble()),
      ),
      instructions: json['instructions'] as String? ?? '',
      attribution: json['attribution'] == null
          ? null
          : TrainingAttribution.fromJson(trainingJsonMap(json['attribution'])),
      version: json['version'] as int? ?? 1,
      isCustom: json['isCustom'] as bool? ?? false,
      archived: json['archived'] as bool? ?? false,
    );
  }
}

class TrainingSet {
  final String id;
  final TrainingSetType type;
  final TrainingSetStatus status;
  final double? loadKg;
  final int? reps;
  final double? durationSeconds;
  final double? distanceMeters;
  final double? rpe;
  final double? repsInReserve;
  final int? targetRepsMin;
  final int? targetRepsMax;
  final double? targetLoadKg;
  final double restSeconds;
  final TrainingSide side;
  final String? parentSetId;
  final DateTime? completedAt;
  final String notes;
  TrainingSet({
    required this.id,
    this.type = TrainingSetType.working,
    this.status = TrainingSetStatus.pending,
    this.loadKg,
    this.reps,
    this.durationSeconds,
    this.distanceMeters,
    this.rpe,
    this.repsInReserve,
    this.targetRepsMin,
    this.targetRepsMax,
    this.targetLoadKg,
    this.restSeconds = 90,
    this.side = TrainingSide.both,
    this.parentSetId,
    this.completedAt,
    this.notes = '',
  });
  TrainingSet copyWith({
    String? id,
    TrainingSetType? type,
    TrainingSetStatus? status,
    double? loadKg,
    bool clearLoadKg = false,
    int? reps,
    bool clearReps = false,
    double? durationSeconds,
    bool clearDurationSeconds = false,
    double? distanceMeters,
    bool clearDistanceMeters = false,
    double? rpe,
    bool clearRpe = false,
    double? repsInReserve,
    bool clearRepsInReserve = false,
    int? targetRepsMin,
    bool clearTargetRepsMin = false,
    int? targetRepsMax,
    bool clearTargetRepsMax = false,
    double? targetLoadKg,
    bool clearTargetLoadKg = false,
    double? restSeconds,
    TrainingSide? side,
    String? parentSetId,
    bool clearParentSetId = false,
    DateTime? completedAt,
    bool clearCompletedAt = false,
    String? notes,
  }) => TrainingSet(
    id: id ?? this.id,
    type: type ?? this.type,
    status: status ?? this.status,
    loadKg: clearLoadKg ? null : loadKg ?? this.loadKg,
    reps: clearReps ? null : reps ?? this.reps,
    durationSeconds: clearDurationSeconds
        ? null
        : durationSeconds ?? this.durationSeconds,
    distanceMeters: clearDistanceMeters
        ? null
        : distanceMeters ?? this.distanceMeters,
    rpe: clearRpe ? null : rpe ?? this.rpe,
    repsInReserve: clearRepsInReserve
        ? null
        : repsInReserve ?? this.repsInReserve,
    targetRepsMin: clearTargetRepsMin
        ? null
        : targetRepsMin ?? this.targetRepsMin,
    targetRepsMax: clearTargetRepsMax
        ? null
        : targetRepsMax ?? this.targetRepsMax,
    targetLoadKg: clearTargetLoadKg ? null : targetLoadKg ?? this.targetLoadKg,
    restSeconds: restSeconds ?? this.restSeconds,
    side: side ?? this.side,
    parentSetId: clearParentSetId ? null : parentSetId ?? this.parentSetId,
    completedAt: clearCompletedAt ? null : completedAt ?? this.completedAt,
    notes: notes ?? this.notes,
  );
  Map<String, dynamic> toJson() => {
    'schemaVersion': 1,
    'id': id,
    'type': type.name,
    'status': status.name,
    'loadKg': loadKg,
    'reps': reps,
    'durationSeconds': durationSeconds,
    'distanceMeters': distanceMeters,
    'rpe': rpe,
    'repsInReserve': repsInReserve,
    'targetRepsMin': targetRepsMin,
    'targetRepsMax': targetRepsMax,
    'targetLoadKg': targetLoadKg,
    'restSeconds': restSeconds,
    'side': side.name,
    'parentSetId': parentSetId,
    'completedAt': completedAt?.toIso8601String(),
    'notes': notes,
  };
  factory TrainingSet.fromJson(Map<String, dynamic> json) {
    _checkVersion(json);
    return TrainingSet(
      id: json['id'] as String,
      type: _enum(
        TrainingSetType.values,
        json['type'],
        TrainingSetType.working,
      ),
      status: _enum(
        TrainingSetStatus.values,
        json['status'],
        TrainingSetStatus.pending,
      ),
      loadKg: _number(json['loadKg']),
      reps: json['reps'] as int?,
      durationSeconds: _number(json['durationSeconds']),
      distanceMeters: _number(json['distanceMeters']),
      rpe: _number(json['rpe']),
      repsInReserve: _number(json['repsInReserve']),
      targetRepsMin: json['targetRepsMin'] as int?,
      targetRepsMax: json['targetRepsMax'] as int?,
      targetLoadKg: _number(json['targetLoadKg']),
      restSeconds: _number(json['restSeconds']) ?? 90,
      side: _enum(TrainingSide.values, json['side'], TrainingSide.both),
      parentSetId: json['parentSetId'] as String?,
      completedAt: _date(json['completedAt']),
      notes: json['notes'] as String? ?? '',
    );
  }

  /// Actual zero remains distinguishable from an unrecorded value.
  bool get isWorking =>
      type != TrainingSetType.warmup && status == TrainingSetStatus.completed;
  bool validFor(ExerciseMeasurement measurement) {
    if (loadKg != null && (!loadKg!.isFinite || loadKg! < 0)) return false;
    if (reps != null && reps! < 0) return false;
    if (rpe != null && (!rpe!.isFinite || rpe! < 1 || rpe! > 10)) return false;
    if (repsInReserve != null &&
        (!repsInReserve!.isFinite ||
            repsInReserve! < 0 ||
            repsInReserve! > 10)) {
      return false;
    }
    return switch (measurement) {
      ExerciseMeasurement.weightReps ||
      ExerciseMeasurement.assistedReps => reps != null && loadKg != null,
      ExerciseMeasurement.bodyweightReps => reps != null,
      ExerciseMeasurement.duration =>
        durationSeconds != null &&
            durationSeconds!.isFinite &&
            durationSeconds! > 0,
      ExerciseMeasurement.weightedDuration =>
        durationSeconds != null &&
            durationSeconds!.isFinite &&
            durationSeconds! > 0 &&
            loadKg != null,
      ExerciseMeasurement.distanceDuration =>
        distanceMeters != null &&
            distanceMeters!.isFinite &&
            distanceMeters! > 0 &&
            durationSeconds != null &&
            durationSeconds!.isFinite &&
            durationSeconds! > 0,
      ExerciseMeasurement.distance =>
        distanceMeters != null &&
            distanceMeters!.isFinite &&
            distanceMeters! > 0,
    };
  }
}

class RoutineExercise {
  final String id;
  final TrainingExercise exercise;
  final List<TrainingSet> sets;
  final String notes;
  final String? groupId;
  RoutineExercise({
    required this.id,
    required this.exercise,
    List<TrainingSet> sets = const [],
    this.notes = '',
    this.groupId,
  }) : sets = List.unmodifiable(sets);
  RoutineExercise copyWith({
    String? id,
    TrainingExercise? exercise,
    List<TrainingSet>? sets,
    String? notes,
    String? groupId,
    bool clearGroupId = false,
  }) => RoutineExercise(
    id: id ?? this.id,
    exercise: exercise ?? this.exercise,
    sets: sets ?? this.sets,
    notes: notes ?? this.notes,
    groupId: clearGroupId ? null : groupId ?? this.groupId,
  );
  Map<String, dynamic> toJson() => {
    'schemaVersion': 1,
    'id': id,
    'exercise': exercise.toJson(),
    'sets': sets.map((e) => e.toJson()).toList(),
    'notes': notes,
    'groupId': groupId,
  };
  factory RoutineExercise.fromJson(Map<String, dynamic> json) {
    _checkVersion(json);
    return RoutineExercise(
      id: json['id'] as String,
      exercise: TrainingExercise.fromJson(trainingJsonMap(json['exercise'])),
      sets: (json['sets'] as List? ?? [])
          .map((e) => TrainingSet.fromJson(trainingJsonMap(e)))
          .toList(),
      notes: json['notes'] as String? ?? '',
      groupId: json['groupId'] as String?,
    );
  }
}

class SessionExercise {
  final String id;
  final TrainingExercise exercise;
  final List<TrainingSet> sets;
  final String notes;
  final String? groupId;
  final String? substitutedForExerciseId;
  SessionExercise({
    required this.id,
    required this.exercise,
    List<TrainingSet> sets = const [],
    this.notes = '',
    this.groupId,
    this.substitutedForExerciseId,
  }) : sets = List.unmodifiable(sets);
  SessionExercise copyWith({
    String? id,
    TrainingExercise? exercise,
    List<TrainingSet>? sets,
    String? notes,
    String? groupId,
    bool clearGroupId = false,
    String? substitutedForExerciseId,
    bool clearSubstitutedForExerciseId = false,
  }) => SessionExercise(
    id: id ?? this.id,
    exercise: exercise ?? this.exercise,
    sets: sets ?? this.sets,
    notes: notes ?? this.notes,
    groupId: clearGroupId ? null : groupId ?? this.groupId,
    substitutedForExerciseId: clearSubstitutedForExerciseId
        ? null
        : substitutedForExerciseId ?? this.substitutedForExerciseId,
  );
  Map<String, dynamic> toJson() => {
    'schemaVersion': 1,
    'id': id,
    'exercise': exercise.toJson(),
    'sets': sets.map((e) => e.toJson()).toList(),
    'notes': notes,
    'groupId': groupId,
    'substitutedForExerciseId': substitutedForExerciseId,
  };
  factory SessionExercise.fromJson(Map<String, dynamic> json) {
    _checkVersion(json);
    return SessionExercise(
      id: json['id'] as String,
      exercise: TrainingExercise.fromJson(trainingJsonMap(json['exercise'])),
      sets: (json['sets'] as List? ?? [])
          .map((e) => TrainingSet.fromJson(trainingJsonMap(e)))
          .toList(),
      notes: json['notes'] as String? ?? '',
      groupId: json['groupId'] as String?,
      substitutedForExerciseId: json['substitutedForExerciseId'] as String?,
    );
  }
}

class TrainingRoutine {
  final String id;
  final String name;
  final List<RoutineExercise> exercises;
  final int revision;
  final String notes;
  final double progressionIncrementKg;
  final bool archived;
  TrainingRoutine({
    required this.id,
    required this.name,
    List<RoutineExercise> exercises = const [],
    this.revision = 1,
    this.notes = '',
    this.progressionIncrementKg = 2.5,
    this.archived = false,
  }) : exercises = List.unmodifiable(exercises);
  TrainingRoutine copyWith({
    String? id,
    String? name,
    List<RoutineExercise>? exercises,
    int? revision,
    String? notes,
    double? progressionIncrementKg,
    bool? archived,
  }) => TrainingRoutine(
    id: id ?? this.id,
    name: name ?? this.name,
    exercises: exercises ?? this.exercises,
    revision: revision ?? this.revision,
    notes: notes ?? this.notes,
    progressionIncrementKg:
        progressionIncrementKg ?? this.progressionIncrementKg,
    archived: archived ?? this.archived,
  );
  Map<String, dynamic> toJson() => {
    'schemaVersion': 1,
    'id': id,
    'name': name,
    'exercises': exercises.map((e) => e.toJson()).toList(),
    'revision': revision,
    'notes': notes,
    'progressionIncrementKg': progressionIncrementKg,
    'archived': archived,
  };
  factory TrainingRoutine.fromJson(Map<String, dynamic> json) {
    _checkVersion(json);
    return TrainingRoutine(
      id: json['id'] as String,
      name: json['name'] as String,
      exercises: (json['exercises'] as List? ?? [])
          .map((e) => RoutineExercise.fromJson(trainingJsonMap(e)))
          .toList(),
      revision: json['revision'] as int? ?? 1,
      notes: json['notes'] as String? ?? '',
      progressionIncrementKg: _number(json['progressionIncrementKg']) ?? 2.5,
      archived: json['archived'] as bool? ?? false,
    );
  }
}

class HealthWorkoutLink {
  final String platform;
  final String externalId;
  final String? sourceAppName;
  final DateTime? start;
  final DateTime? end;
  final double? reportedKcal;
  HealthWorkoutLink({
    required this.platform,
    required this.externalId,
    this.sourceAppName,
    this.start,
    this.end,
    this.reportedKcal,
  });
  HealthWorkoutLink copyWith({
    String? platform,
    String? externalId,
    String? sourceAppName,
    bool clearSourceAppName = false,
    DateTime? start,
    bool clearStart = false,
    DateTime? end,
    bool clearEnd = false,
    double? reportedKcal,
    bool clearReportedKcal = false,
  }) => HealthWorkoutLink(
    platform: platform ?? this.platform,
    externalId: externalId ?? this.externalId,
    sourceAppName: clearSourceAppName
        ? null
        : sourceAppName ?? this.sourceAppName,
    start: clearStart ? null : start ?? this.start,
    end: clearEnd ? null : end ?? this.end,
    reportedKcal: clearReportedKcal ? null : reportedKcal ?? this.reportedKcal,
  );
  Map<String, dynamic> toJson() => {
    'schemaVersion': 1,
    'platform': platform,
    'externalId': externalId,
    'sourceAppName': sourceAppName,
    'start': start?.toIso8601String(),
    'end': end?.toIso8601String(),
    'reportedKcal': reportedKcal,
  };
  factory HealthWorkoutLink.fromJson(Map<String, dynamic> json) {
    _checkVersion(json);
    return HealthWorkoutLink(
      platform: json['platform'] as String,
      externalId: json['externalId'] as String,
      sourceAppName: json['sourceAppName'] as String?,
      start: _date(json['start']),
      end: _date(json['end']),
      reportedKcal: _number(json['reportedKcal']),
    );
  }
}

class TrainingSession {
  final String id;
  final String name;
  final DateTime startedAt;
  final TrainingSessionStatus status;
  final DateTime? endedAt;
  final DateTime? logicalDay;
  final DateTime? restEndsAt;
  final DateTime? pausedAt;
  final int timezoneOffsetMinutes;
  final List<SessionExercise> exercises;
  final String? routineId;
  final String? programId;
  final String? scheduledWorkoutId;
  final String? activityId;
  final int routineRevision;
  final int revision;
  final double pausedSeconds;
  final double? bodyWeightKg;
  final double? reportedKcal;
  final double creditedKcal;
  final String notes;
  final List<HealthWorkoutLink> healthLinks;
  TrainingSession({
    required this.id,
    this.name = 'Workout',
    required this.startedAt,
    this.status = TrainingSessionStatus.inProgress,
    this.endedAt,
    this.logicalDay,
    this.restEndsAt,
    this.pausedAt,
    this.timezoneOffsetMinutes = 0,
    List<SessionExercise> exercises = const [],
    this.routineId,
    this.programId,
    this.scheduledWorkoutId,
    this.activityId,
    this.routineRevision = 1,
    this.revision = 1,
    this.pausedSeconds = 0,
    this.bodyWeightKg,
    this.reportedKcal,
    this.creditedKcal = 0,
    this.notes = '',
    List<HealthWorkoutLink> healthLinks = const [],
  }) : exercises = List.unmodifiable(exercises),
       healthLinks = List.unmodifiable(healthLinks);
  TrainingSession copyWith({
    String? id,
    String? name,
    DateTime? startedAt,
    TrainingSessionStatus? status,
    DateTime? endedAt,
    bool clearEndedAt = false,
    DateTime? logicalDay,
    bool clearLogicalDay = false,
    DateTime? restEndsAt,
    bool clearRestEndsAt = false,
    DateTime? pausedAt,
    bool clearPausedAt = false,
    int? timezoneOffsetMinutes,
    List<SessionExercise>? exercises,
    String? routineId,
    bool clearRoutineId = false,
    String? programId,
    bool clearProgramId = false,
    String? scheduledWorkoutId,
    bool clearScheduledWorkoutId = false,
    String? activityId,
    bool clearActivityId = false,
    int? routineRevision,
    int? revision,
    double? pausedSeconds,
    double? bodyWeightKg,
    bool clearBodyWeightKg = false,
    double? reportedKcal,
    bool clearReportedKcal = false,
    double? creditedKcal,
    String? notes,
    List<HealthWorkoutLink>? healthLinks,
  }) => TrainingSession(
    id: id ?? this.id,
    name: name ?? this.name,
    startedAt: startedAt ?? this.startedAt,
    status: status ?? this.status,
    endedAt: clearEndedAt ? null : endedAt ?? this.endedAt,
    logicalDay: clearLogicalDay ? null : logicalDay ?? this.logicalDay,
    restEndsAt: clearRestEndsAt ? null : restEndsAt ?? this.restEndsAt,
    pausedAt: clearPausedAt ? null : pausedAt ?? this.pausedAt,
    timezoneOffsetMinutes: timezoneOffsetMinutes ?? this.timezoneOffsetMinutes,
    exercises: exercises ?? this.exercises,
    routineId: clearRoutineId ? null : routineId ?? this.routineId,
    programId: clearProgramId ? null : programId ?? this.programId,
    scheduledWorkoutId: clearScheduledWorkoutId
        ? null
        : scheduledWorkoutId ?? this.scheduledWorkoutId,
    activityId: clearActivityId ? null : activityId ?? this.activityId,
    routineRevision: routineRevision ?? this.routineRevision,
    revision: revision ?? this.revision,
    pausedSeconds: pausedSeconds ?? this.pausedSeconds,
    bodyWeightKg: clearBodyWeightKg ? null : bodyWeightKg ?? this.bodyWeightKg,
    reportedKcal: clearReportedKcal ? null : reportedKcal ?? this.reportedKcal,
    creditedKcal: creditedKcal ?? this.creditedKcal,
    notes: notes ?? this.notes,
    healthLinks: healthLinks ?? this.healthLinks,
  );
  Map<String, dynamic> toJson() => {
    'schemaVersion': 1,
    'id': id,
    'name': name,
    'startedAt': startedAt.toIso8601String(),
    'status': status.name,
    'endedAt': endedAt?.toIso8601String(),
    'logicalDay': logicalDay?.toIso8601String(),
    'restEndsAt': restEndsAt?.toIso8601String(),
    'pausedAt': pausedAt?.toIso8601String(),
    'timezoneOffsetMinutes': timezoneOffsetMinutes,
    'exercises': exercises.map((e) => e.toJson()).toList(),
    'routineId': routineId,
    'programId': programId,
    'scheduledWorkoutId': scheduledWorkoutId,
    'activityId': activityId,
    'routineRevision': routineRevision,
    'revision': revision,
    'pausedSeconds': pausedSeconds,
    'bodyWeightKg': bodyWeightKg,
    'reportedKcal': reportedKcal,
    'creditedKcal': creditedKcal,
    'notes': notes,
    'healthLinks': healthLinks.map((e) => e.toJson()).toList(),
  };
  factory TrainingSession.fromJson(Map<String, dynamic> json) {
    _checkVersion(json);
    return TrainingSession(
      id: json['id'] as String,
      name: json['name'] as String? ?? 'Workout',
      startedAt: DateTime.parse(json['startedAt'] as String),
      status: _enum(
        TrainingSessionStatus.values,
        json['status'],
        TrainingSessionStatus.inProgress,
      ),
      endedAt: _date(json['endedAt']),
      logicalDay: _date(json['logicalDay']),
      restEndsAt: _date(json['restEndsAt']),
      pausedAt: _date(json['pausedAt']),
      timezoneOffsetMinutes: json['timezoneOffsetMinutes'] as int? ?? 0,
      exercises: (json['exercises'] as List? ?? [])
          .map((e) => SessionExercise.fromJson(trainingJsonMap(e)))
          .toList(),
      routineId: json['routineId'] as String?,
      programId: json['programId'] as String?,
      scheduledWorkoutId: json['scheduledWorkoutId'] as String?,
      activityId: json['activityId'] as String?,
      routineRevision: json['routineRevision'] as int? ?? 1,
      revision: json['revision'] as int? ?? 1,
      pausedSeconds: _number(json['pausedSeconds']) ?? 0,
      bodyWeightKg: _number(json['bodyWeightKg']),
      reportedKcal: _number(json['reportedKcal']),
      creditedKcal: _number(json['creditedKcal']) ?? 0,
      notes: json['notes'] as String? ?? '',
      healthLinks: (json['healthLinks'] as List? ?? [])
          .map((e) => HealthWorkoutLink.fromJson(trainingJsonMap(e)))
          .toList(),
    );
  }

  int get completedSets => exercises.fold(
    0,
    (sum, e) =>
        sum +
        e.sets.where((s) => s.status == TrainingSetStatus.completed).length,
  );
  double get durationSeconds => durationAt(DateTime.now());
  double durationAt(DateTime now) {
    final end = endedAt ?? pausedAt ?? now;
    return (end.difference(startedAt).inMilliseconds / 1000 - pausedSeconds)
        .clamp(0, double.infinity)
        .toDouble();
  }

  bool get isActive =>
      status == TrainingSessionStatus.inProgress ||
      status == TrainingSessionStatus.paused;
  factory TrainingSession.fromRoutine({
    required String id,
    required TrainingRoutine routine,
    required DateTime startedAt,
    required String Function() newId,
  }) => TrainingSession(
    id: id,
    name: routine.name,
    startedAt: startedAt,
    timezoneOffsetMinutes: startedAt.timeZoneOffset.inMinutes,
    routineId: routine.id,
    routineRevision: routine.revision,
    exercises: routine.exercises
        .map(
          (e) => SessionExercise(
            id: newId(),
            exercise: TrainingExercise.fromJson(e.exercise.toJson()),
            notes: e.notes,
            groupId: e.groupId,
            sets: e.sets
                .map(
                  (s) => TrainingSet(
                    id: newId(),
                    type: s.type,
                    targetRepsMin: s.targetRepsMin ?? s.reps,
                    targetRepsMax: s.targetRepsMax ?? s.reps,
                    targetLoadKg: s.targetLoadKg ?? s.loadKg,
                    restSeconds: s.restSeconds,
                    side: s.side,
                    notes: s.notes,
                    durationSeconds: s.durationSeconds,
                    distanceMeters: s.distanceMeters,
                    rpe: s.rpe,
                    repsInReserve: s.repsInReserve,
                  ),
                )
                .toList(),
          ),
        )
        .toList(),
  );
}

class ProgramDay {
  final String id;
  final String name;
  final String? routineId;
  final bool isRestDay;
  ProgramDay({
    required this.id,
    required this.name,
    this.routineId,
    this.isRestDay = false,
  });
  ProgramDay copyWith({
    String? id,
    String? name,
    String? routineId,
    bool clearRoutineId = false,
    bool? isRestDay,
  }) => ProgramDay(
    id: id ?? this.id,
    name: name ?? this.name,
    routineId: clearRoutineId ? null : routineId ?? this.routineId,
    isRestDay: isRestDay ?? this.isRestDay,
  );
  Map<String, dynamic> toJson() => {
    'schemaVersion': 1,
    'id': id,
    'name': name,
    'routineId': routineId,
    'isRestDay': isRestDay,
  };
  factory ProgramDay.fromJson(Map<String, dynamic> json) {
    _checkVersion(json);
    return ProgramDay(
      id: json['id'] as String,
      name: json['name'] as String,
      routineId: json['routineId'] as String?,
      isRestDay: json['isRestDay'] as bool? ?? false,
    );
  }
}

class TrainingProgram {
  final String id;
  final String name;
  final List<ProgramDay> days;
  final int revision;
  final String notes;
  final bool archived;
  TrainingProgram({
    required this.id,
    required this.name,
    List<ProgramDay> days = const [],
    this.revision = 1,
    this.notes = '',
    this.archived = false,
  }) : days = List.unmodifiable(days);
  TrainingProgram copyWith({
    String? id,
    String? name,
    List<ProgramDay>? days,
    int? revision,
    String? notes,
    bool? archived,
  }) => TrainingProgram(
    id: id ?? this.id,
    name: name ?? this.name,
    days: days ?? this.days,
    revision: revision ?? this.revision,
    notes: notes ?? this.notes,
    archived: archived ?? this.archived,
  );
  Map<String, dynamic> toJson() => {
    'schemaVersion': 1,
    'id': id,
    'name': name,
    'days': days.map((e) => e.toJson()).toList(),
    'revision': revision,
    'notes': notes,
    'archived': archived,
  };
  factory TrainingProgram.fromJson(Map<String, dynamic> json) {
    _checkVersion(json);
    return TrainingProgram(
      id: json['id'] as String,
      name: json['name'] as String,
      days: (json['days'] as List? ?? [])
          .map((e) => ProgramDay.fromJson(trainingJsonMap(e)))
          .toList(),
      revision: json['revision'] as int? ?? 1,
      notes: json['notes'] as String? ?? '',
      archived: json['archived'] as bool? ?? false,
    );
  }
}

class ScheduledWorkout {
  final String id;
  final DateTime date;
  final String routineId;
  final String? programId;
  final String? programDayId;
  final String? sessionId;
  final ScheduledWorkoutStatus status;
  ScheduledWorkout({
    required this.id,
    required this.date,
    required this.routineId,
    this.programId,
    this.programDayId,
    this.sessionId,
    this.status = ScheduledWorkoutStatus.planned,
  });
  ScheduledWorkout copyWith({
    String? id,
    DateTime? date,
    String? routineId,
    String? programId,
    bool clearProgramId = false,
    String? programDayId,
    bool clearProgramDayId = false,
    String? sessionId,
    bool clearSessionId = false,
    ScheduledWorkoutStatus? status,
  }) => ScheduledWorkout(
    id: id ?? this.id,
    date: date ?? this.date,
    routineId: routineId ?? this.routineId,
    programId: clearProgramId ? null : programId ?? this.programId,
    programDayId: clearProgramDayId ? null : programDayId ?? this.programDayId,
    sessionId: clearSessionId ? null : sessionId ?? this.sessionId,
    status: status ?? this.status,
  );
  Map<String, dynamic> toJson() => {
    'schemaVersion': 1,
    'id': id,
    'date': date.toIso8601String(),
    'routineId': routineId,
    'programId': programId,
    'programDayId': programDayId,
    'sessionId': sessionId,
    'status': status.name,
  };
  factory ScheduledWorkout.fromJson(Map<String, dynamic> json) {
    _checkVersion(json);
    return ScheduledWorkout(
      id: json['id'] as String,
      date: DateTime.parse(json['date'] as String),
      routineId: json['routineId'] as String,
      programId: json['programId'] as String?,
      programDayId: json['programDayId'] as String?,
      sessionId: json['sessionId'] as String?,
      status: _enum(
        ScheduledWorkoutStatus.values,
        json['status'],
        ScheduledWorkoutStatus.planned,
      ),
    );
  }
}

class TrainingPreferences {
  final TrainingWeightUnit weightUnit;
  final double defaultRestSeconds;
  final double recoveryHours;
  final bool creditWorkoutCalories;
  final List<String> equipment;
  final int recoveryModelVersion;
  TrainingPreferences({
    this.weightUnit = TrainingWeightUnit.kg,
    this.defaultRestSeconds = 90,
    this.recoveryHours = 48,
    this.creditWorkoutCalories = false,
    List<String> equipment = const [],
    this.recoveryModelVersion = 1,
  }) : equipment = List.unmodifiable(equipment);
  TrainingPreferences copyWith({
    TrainingWeightUnit? weightUnit,
    double? defaultRestSeconds,
    double? recoveryHours,
    bool? creditWorkoutCalories,
    List<String>? equipment,
    int? recoveryModelVersion,
  }) => TrainingPreferences(
    weightUnit: weightUnit ?? this.weightUnit,
    defaultRestSeconds: defaultRestSeconds ?? this.defaultRestSeconds,
    recoveryHours: recoveryHours ?? this.recoveryHours,
    creditWorkoutCalories: creditWorkoutCalories ?? this.creditWorkoutCalories,
    equipment: equipment ?? this.equipment,
    recoveryModelVersion: recoveryModelVersion ?? this.recoveryModelVersion,
  );
  Map<String, dynamic> toJson() => {
    'schemaVersion': 1,
    'weightUnit': weightUnit.name,
    'defaultRestSeconds': defaultRestSeconds,
    'recoveryHours': recoveryHours,
    'creditWorkoutCalories': creditWorkoutCalories,
    'equipment': equipment,
    'recoveryModelVersion': recoveryModelVersion,
  };
  factory TrainingPreferences.fromJson(Map<String, dynamic> json) {
    _checkVersion(json);
    return TrainingPreferences(
      weightUnit: _enum(
        TrainingWeightUnit.values,
        json['weightUnit'],
        TrainingWeightUnit.kg,
      ),
      defaultRestSeconds: _number(json['defaultRestSeconds']) ?? 90,
      recoveryHours: _number(json['recoveryHours']) ?? 48,
      creditWorkoutCalories: json['creditWorkoutCalories'] as bool? ?? false,
      equipment: (json['equipment'] as List? ?? []).cast<String>(),
      recoveryModelVersion: json['recoveryModelVersion'] as int? ?? 1,
    );
  }
}
