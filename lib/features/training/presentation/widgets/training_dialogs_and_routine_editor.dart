part of '../training_page.dart';

Future<TrainingExercise?> _pickExercise(
  BuildContext context,
  TrainingRepository repository,
) async => (await showTrainingExercisePicker(
  context,
  repository.exercises,
))?.firstOrNull;

Future<String?> _textDialog(
  BuildContext context,
  String title,
  String value,
) async {
  final controller = TextEditingController(text: value);
  final result = await _showTrainingDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: _input('text-value', controller, title),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(S.of(context).scannerManualEntryCancel),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, controller.text),
          child: Text(S.of(context).buttonSaveLabel),
        ),
      ],
    ),
  );
  controller.dispose();
  return result;
}

Future<(TrainingSet, bool)?> _setDialog(
  BuildContext context,
  TrainingSet before,
  TrainingExercise exercise, {
  required double multiplier,
  required String unit,
  bool prescription = false,
}) async {
  final s = S.of(context);
  final load = TextEditingController(
    text: _number(
      (prescription
                  ? before.targetLoadKg
                  : before.loadKg ?? before.targetLoadKg) ==
              null
          ? null
          : (prescription
                    ? before.targetLoadKg!
                    : before.loadKg ?? before.targetLoadKg!) *
                multiplier,
    ).replaceAll('—', ''),
  );
  final reps = TextEditingController(
    text: (before.reps ?? before.targetRepsMin)?.toString() ?? '',
  );
  final min = TextEditingController(
        text: before.targetRepsMin?.toString() ?? '8',
      ),
      max = TextEditingController(
        text: before.targetRepsMax?.toString() ?? '12',
      );
  final duration = TextEditingController(
        text: before.durationSeconds?.toString() ?? '',
      ),
      distance = TextEditingController(
        text: before.distanceMeters?.toString() ?? '',
      );
  final rir = TextEditingController(
    text: before.repsInReserve?.toString() ?? '',
  );
  final effort = TextEditingController(text: before.rpe?.toString() ?? ''),
      rest = TextEditingController(text: _number(before.restSeconds)),
      notes = TextEditingController(text: before.notes);
  var type = before.type, side = before.side;
  String? error;
  final result = await _showTrainingDialog<(TrainingSet, bool)>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) {
        void submit(TrainingSetStatus status) {
          double? number(TextEditingController c) => c.text.trim().isEmpty
              ? null
              : double.tryParse(c.text.replaceAll(',', '.'));
          final l = number(load),
              r = int.tryParse(reps.text),
              d = number(duration),
              dist = number(distance),
              e = number(effort),
              reserve = number(rir),
              seconds = number(rest),
              minimum = int.tryParse(min.text),
              maximum = int.tryParse(max.text);
          final values = [l, d, dist, e, reserve, seconds];
          final malformed = [
            load,
            duration,
            distance,
            effort,
            rir,
            rest,
          ].any((c) => c.text.trim().isNotEmpty && number(c) == null);
          if (malformed ||
              values.any((v) => v != null && (!v.isFinite || v < 0)) ||
              seconds == null ||
              (r != null && r < 0) ||
              (reps.text.isNotEmpty && r == null) ||
              (e != null && (e < 1 || e > 10)) ||
              (reserve != null && reserve > 10) ||
              minimum == null ||
              maximum == null ||
              minimum < 0 ||
              maximum < minimum) {
            update(() => error = s.trainingInvalid);
            return;
          }
          final next = before.copyWith(
            type: type,
            status: status,
            loadKg: l == null ? null : l / multiplier,
            clearLoadKg: l == null,
            reps: r,
            clearReps: r == null,
            durationSeconds: d,
            clearDurationSeconds: d == null,
            distanceMeters: dist,
            clearDistanceMeters: dist == null,
            rpe: e,
            clearRpe: e == null,
            repsInReserve: reserve,
            clearRepsInReserve: reserve == null,
            restSeconds: seconds,
            targetRepsMin: minimum,
            targetRepsMax: maximum,
            targetLoadKg: prescription && l != null
                ? l / multiplier
                : before.targetLoadKg,
            clearTargetLoadKg: prescription && l == null,
            side: side,
            notes: notes.text,
            completedAt: status == TrainingSetStatus.completed
                ? before.completedAt ?? DateTime.now()
                : null,
            clearCompletedAt: status != TrainingSetStatus.completed,
          );
          if (!prescription &&
              status == TrainingSetStatus.completed &&
              !next.validFor(exercise.measurement)) {
            update(() => error = s.trainingInvalid);
            return;
          }
          Navigator.pop(context, (next, false));
        }

        return AlertDialog(
          title: Text(prescription ? s.trainingTargets : s.trainingEdit),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (error != null)
                    Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  _enumPicker(
                    'set-type',
                    s.trainingSetType,
                    type,
                    TrainingSetType.values,
                    (v) => update(() => type = v),
                  ),
                  if (exercise.measurement == ExerciseMeasurement.weightReps ||
                      exercise.measurement ==
                          ExerciseMeasurement.assistedReps ||
                      exercise.measurement ==
                          ExerciseMeasurement.bodyweightReps)
                    _input(
                      'set-load',
                      load,
                      '${s.trainingLoad} ($unit)',
                      number: true,
                    ),
                  if (!prescription &&
                      exercise.measurement != ExerciseMeasurement.duration &&
                      exercise.measurement != ExerciseMeasurement.distance &&
                      exercise.measurement !=
                          ExerciseMeasurement.weightedDuration &&
                      exercise.measurement !=
                          ExerciseMeasurement.distanceDuration)
                    _input('set-reps', reps, s.trainingReps, number: true),
                  if (exercise.measurement == ExerciseMeasurement.duration ||
                      exercise.measurement ==
                          ExerciseMeasurement.weightedDuration ||
                      exercise.measurement ==
                          ExerciseMeasurement.distanceDuration)
                    _input(
                      'set-duration',
                      duration,
                      s.trainingDuration,
                      number: true,
                    ),
                  if (exercise.measurement == ExerciseMeasurement.distance ||
                      exercise.measurement ==
                          ExerciseMeasurement.distanceDuration)
                    _input(
                      'set-distance',
                      distance,
                      s.trainingDistance,
                      number: true,
                    ),
                  _input(
                    'set-target-min',
                    min,
                    s.trainingTargetMin,
                    number: true,
                  ),
                  _input(
                    'set-target-max',
                    max,
                    s.trainingTargetMax,
                    number: true,
                  ),
                  if (!prescription)
                    _input(
                      'set-effort',
                      effort,
                      s.trainingEffort,
                      number: true,
                    ),
                  if (!prescription)
                    _input('set-rir', rir, s.trainingRir, number: true),
                  _input('set-rest', rest, s.trainingRest, number: true),
                  _enumPicker(
                    'set-side',
                    s.trainingSide,
                    side,
                    TrainingSide.values,
                    (v) => update(() => side = v),
                  ),
                  _input('set-notes', notes, s.trainingNotes),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, (before, true)),
              child: Text(s.trainingDelete),
            ),
            if (!prescription)
              TextButton(
                onPressed: () => submit(TrainingSetStatus.skipped),
                child: Text(s.trainingSkip),
              ),
            TextButton(
              onPressed: () => submit(
                prescription ? TrainingSetStatus.pending : before.status,
              ),
              child: Text(s.buttonSaveLabel),
            ),
            if (!prescription)
              FilledButton(
                onPressed: () => submit(TrainingSetStatus.completed),
                child: Text(s.trainingComplete),
              ),
          ],
        );
      },
    ),
  );
  for (final c in [
    load,
    reps,
    min,
    max,
    duration,
    distance,
    effort,
    rir,
    rest,
    notes,
  ]) {
    c.dispose();
  }
  return result;
}

class _RoutineEditor extends StatefulWidget {
  const _RoutineEditor({required this.repository, this.initial});
  final TrainingRepository repository;
  final TrainingRoutine? initial;
  @override
  State<_RoutineEditor> createState() => _RoutineEditorState();
}

class _RoutineEditorState extends State<_RoutineEditor> {
  late final TextEditingController name, notes, increment;
  late List<RoutineExercise> exercises;
  @override
  void initState() {
    super.initState();
    name = TextEditingController(text: widget.initial?.name ?? '');
    notes = TextEditingController(text: widget.initial?.notes ?? '');
    increment = TextEditingController(
      text: _number(widget.initial?.progressionIncrementKg ?? 2.5),
    );
    exercises = widget.initial?.exercises.toList() ?? [];
  }

  @override
  void dispose() {
    name.dispose();
    notes.dispose();
    increment.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context),
        lb = widget.repository.preferences.weightUnit == TrainingWeightUnit.lb;
    return Scaffold(
      appBar: AppBar(
        title: Text(s.trainingRoutines),
        actions: [
          _sem(
            'training-routine-save',
            TextButton(
              onPressed: () {
                final step = double.tryParse(increment.text);
                if (name.text.trim().isEmpty ||
                    exercises.isEmpty ||
                    step == null ||
                    !step.isFinite ||
                    step <= 0) {
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(SnackBar(content: Text(s.trainingInvalid)));
                  return;
                }
                Navigator.pop(
                  context,
                  TrainingRoutine(
                    id: widget.initial?.id ?? _id(),
                    name: name.text.trim(),
                    notes: notes.text,
                    revision: (widget.initial?.revision ?? 0) + 1,
                    exercises: exercises,
                    progressionIncrementKg: step,
                  ),
                );
              },
              child: Text(s.buttonSaveLabel),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _input('routine-name', name, s.profileNameLabel),
          _input('routine-notes', notes, s.trainingNotes),
          _input(
            'routine-increment',
            increment,
            s.trainingIncrement,
            number: true,
          ),
          for (final entry in exercises.asMap().entries)
            Card(
              child: Column(
                children: [
                  ListTile(
                    title: Text(entry.value.exercise.name),
                    trailing: _sem(
                      'training-routine-remove-${entry.value.id}',
                      IconButton(
                        icon: const Icon(Icons.delete_outline),
                        tooltip: s.trainingDelete,
                        onPressed: () =>
                            setState(() => exercises.removeAt(entry.key)),
                      ),
                    ),
                  ),
                  for (final set in entry.value.sets.asMap().entries)
                    _sem(
                      'training-routine-target-${set.value.id}',
                      ListTile(
                        title: Text(
                          '${set.key + 1}. ${s.trainingTargets}: ${set.value.targetRepsMin ?? '—'}–${set.value.targetRepsMax ?? '—'} · ${_number(set.value.targetLoadKg == null ? null : set.value.targetLoadKg! * (lb ? 2.2046226218 : 1))} ${lb ? 'lb' : 'kg'}',
                        ),
                        onTap: () async {
                          final result = await _setDialog(
                            context,
                            set.value,
                            entry.value.exercise,
                            multiplier: lb ? 2.2046226218 : 1,
                            unit: lb ? 'lb' : 'kg',
                            prescription: true,
                          );
                          if (result == null) return;
                          final sets = entry.value.sets.toList();
                          if (result.$2) {
                            sets.removeAt(set.key);
                          } else {
                            sets[set.key] = result.$1;
                          }
                          setState(
                            () => exercises[entry.key] = entry.value.copyWith(
                              sets: sets,
                            ),
                          );
                        },
                      ),
                    ),
                  Wrap(
                    children: [
                      _sem(
                        'training-routine-add-set-${entry.value.id}',
                        TextButton(
                          onPressed: () => setState(
                            () => exercises[entry.key] = entry.value.copyWith(
                              sets: [
                                ...entry.value.sets,
                                TrainingSet(
                                  id: _id(),
                                  targetRepsMin: 8,
                                  targetRepsMax: 12,
                                  restSeconds: widget
                                      .repository
                                      .preferences
                                      .defaultRestSeconds,
                                ),
                              ],
                            ),
                          ),
                          child: Text(s.trainingAddSet),
                        ),
                      ),
                      _sem(
                        'training-routine-group-${entry.value.id}',
                        TextButton(
                          onPressed: () async {
                            final group = await _textDialog(
                              context,
                              s.trainingSuperset,
                              entry.value.groupId ?? '',
                            );
                            if (group != null) {
                              setState(
                                () =>
                                    exercises[entry.key] = entry.value.copyWith(
                                      groupId: group,
                                      clearGroupId: group.isEmpty,
                                    ),
                              );
                            }
                          },
                          child: Text(s.trainingSuperset),
                        ),
                      ),
                      _sem(
                        'training-routine-up-${entry.value.id}',
                        IconButton(
                          tooltip: s.trainingMoveUp,
                          onPressed: entry.key == 0
                              ? null
                              : () => setState(() {
                                  final item = exercises.removeAt(entry.key);
                                  exercises.insert(entry.key - 1, item);
                                }),
                          icon: const Icon(Icons.arrow_upward),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          _sem(
            'training-routine-add-exercise',
            OutlinedButton.icon(
              onPressed: () async {
                final exercise = await _pickExercise(
                  context,
                  widget.repository,
                );
                if (exercise != null) {
                  setState(
                    () => exercises.add(
                      RoutineExercise(
                        id: _id(),
                        exercise: exercise,
                        sets: List.generate(
                          3,
                          (_) => TrainingSet(
                            id: _id(),
                            targetRepsMin: 8,
                            targetRepsMax: 12,
                            restSeconds: widget
                                .repository
                                .preferences
                                .defaultRestSeconds,
                          ),
                        ),
                      ),
                    ),
                  );
                }
              },
              icon: const Icon(Icons.add),
              label: Text(s.trainingAddExercise),
            ),
          ),
        ],
      ),
    );
  }
}

class _SessionDurationMetric extends StatefulWidget {
  const _SessionDurationMetric({required this.label, required this.session});

  final String label;
  final TrainingSession session;

  @override
  State<_SessionDurationMetric> createState() => _SessionDurationMetricState();
}

class _SessionDurationMetricState extends State<_SessionDurationMetric> {
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant _SessionDurationMetric oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session.status != widget.session.status) {
      _syncTicker();
    }
  }

  void _syncTicker() {
    _ticker?.cancel();
    _ticker = null;
    if (widget.session.status == TrainingSessionStatus.inProgress) {
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Expanded(
    child: Column(
      children: [
        Text(
          widget.label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.labelSmall,
        ),
        const SizedBox(height: 4),
        Text(
          '${_number(widget.session.durationAt(DateTime.now()) / 60)} min',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
      ],
    ),
  );
}

