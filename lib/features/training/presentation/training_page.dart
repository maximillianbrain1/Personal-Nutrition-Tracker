import 'package:opennutritracker/features/training_sharing/training_share.dart';
import 'package:opennutritracker/features/training_sharing/training_share_screen.dart';
import 'package:opennutritracker/core/ai/apple_intelligence_service.dart';
import 'package:opennutritracker/core/ai/apple_assist_input_screen.dart';
import 'package:opennutritracker/features/training/domain/workout_text_draft.dart';
import 'package:auto_size_text/auto_size_text.dart';
import 'package:synchronized/synchronized.dart';
import 'package:opennutritracker/features/training/presentation/widgets/exercise_catalog.dart';
import 'package:opennutritracker/features/training/presentation/widgets/training_set_row.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:opennutritracker/core/utils/id_generator.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/training/data/training_repository.dart';
import 'package:opennutritracker/features/training/domain/training_analytics.dart';
import 'package:opennutritracker/features/training/domain/training_models.dart';
import 'package:opennutritracker/features/training/presentation/widgets/muscle_map.dart';
import 'package:opennutritracker/generated/l10n.dart';

String _id() => IdGenerator.getUniqueID();
Widget _sem(String id, Widget child) => Semantics(identifier: id, child: child);
String _number(num? n) => n == null
    ? '—'
    : n == n.roundToDouble()
    ? n.toInt().toString()
    : n.toStringAsFixed(1);
String _label(Enum e) =>
    e.name.replaceAllMapped(RegExp('[A-Z]'), (m) => ' ${m[0]!.toLowerCase()}');

// Wait for the reverse route transition before callers dispose their text
// controllers; Navigator.pop's result completes while fields still render.
Future<T?> _showTrainingDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  final route = DialogRoute<T>(
    context: context,
    builder: builder,
    themes: InheritedTheme.capture(from: context, to: navigator.context),
  );
  final result = await navigator.push(route);
  await route.completed;
  return result;
}

class TrainingPage extends StatefulWidget {
  const TrainingPage({super.key, this.initialSessionId, this.repository});
  final String? initialSessionId;
  final TrainingRepository? repository;
  @override
  State<TrainingPage> createState() => _TrainingPageState();
}

class _TrainingPageState extends State<TrainingPage> {
  late final TrainingRepository repository;
  int section = 0;
  @override
  void initState() {
    super.initState();
    repository = widget.repository ?? locator<TrainingRepository>();
    if (widget.initialSessionId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        await repository.load();
        if (!mounted) return;
        final sessions = repository.sessions.where(
          (s) => s.id == widget.initialSessionId,
        );
        if (sessions.isNotEmpty) _openSession(sessions.first);
      });
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.toString())));
      }
    }
  }

  Future<void> _openSession(TrainingSession session) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TrainingSessionScreen(
          sessionId: session.id,
          repository: repository,
        ),
      ),
    );
  }

  Future<void> _start([
    TrainingRoutine? routine,
    ScheduledWorkout? scheduled,
  ]) async {
    final active = repository.sessions.where(
      (s) =>
          s.status == TrainingSessionStatus.inProgress ||
          s.status == TrainingSessionStatus.paused,
    );
    if (active.isNotEmpty) {
      await _openSession(active.first);
      return;
    }
    List<TrainingExercise>? chosen;
    if (routine == null) {
      chosen = await showTrainingExercisePicker(
        context,
        repository.exercises,
        multiple: true,
      );
      if (chosen == null || chosen.isEmpty || !mounted) return;
    }
    var session = routine == null
        ? TrainingSession(
            id: _id(),
            name: S.of(context).trainingNewWorkoutName,
            startedAt: DateTime.now(),
            exercises: [
              for (final exercise in chosen!)
                SessionExercise(
                  id: _id(),
                  exercise: exercise,
                  sets: List.generate(
                    3,
                    (_) => TrainingSet(
                      id: _id(),
                      targetRepsMin: 8,
                      targetRepsMax: 12,
                      restSeconds: repository.preferences.defaultRestSeconds,
                    ),
                  ),
                ),
            ],
          )
        : TrainingSession.fromRoutine(
            id: _id(),
            routine: routine,
            startedAt: DateTime.now(),
            newId: _id,
          );
    if (scheduled != null) {
      session = session.copyWith(
        scheduledWorkoutId: scheduled.id,
        programId: scheduled.programId,
      );
    }
    await _run(() async {
      await repository.saveSession(session);
      if (mounted) await _openSession(session);
    });
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: repository,
    builder: (context, _) {
      final s = S.of(context);
      if (repository.isLoading) {
        return const Center(child: CircularProgressIndicator());
      }
      final active = repository.sessions.where(
        (s) =>
            s.status == TrainingSessionStatus.inProgress ||
            s.status == TrainingSessionStatus.paused,
      );
      return Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
            child: Row(
              children: [
                Expanded(
                  child: _sem(
                    'training-start',
                    FilledButton.icon(
                      onPressed: () => _start(),
                      icon: Icon(active.isEmpty ? Icons.add : Icons.play_arrow),
                      label: Text(
                        active.isEmpty ? s.trainingStart : s.trainingResume,
                      ),
                    ),
                  ),
                ),
                _sem(
                  'training-preferences',
                  IconButton(
                    tooltip: s.settingsLabel,
                    onPressed: _preferences,
                    icon: const Icon(Icons.tune),
                  ),
                ),
                _sem(
                  'training-backup',
                  IconButton(
                    tooltip: s.trainingBackup,
                    onPressed: _backup,
                    icon: const Icon(Icons.import_export),
                  ),
                ),
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Wrap(
              spacing: 8,
              children: [
                for (final entry in [
                  s.trainingWorkouts,
                  s.trainingRoutines,
                  s.trainingExercises,
                  s.trainingPrograms,
                  s.trainingProgress,
                ].asMap().entries)
                  _sem(
                    'training-section-${entry.key}',
                    ChoiceChip(
                      label: Text(entry.value),
                      selected: section == entry.key,
                      onSelected: (_) => setState(() => section = entry.key),
                    ),
                  ),
              ],
            ),
          ),
          if (repository.error != null)
            MaterialBanner(
              content: Text(repository.error!),
              actions: [
                TextButton(
                  onPressed: () => repository.load(),
                  child: Text(s.retryLabel),
                ),
              ],
            ),
          Expanded(
            child: Semantics(
              identifier: 'training-content',
              child: switch (section) {
                0 => _workouts(),
                1 => _routines(),
                2 => _exercises(),
                3 => _programs(),
                _ => _progress(),
              },
            ),
          ),
        ],
      );
    },
  );

  Widget _workouts() {
    final s = S.of(context);
    final history =
        repository.sessions
            .where((s) => s.status != TrainingSessionStatus.cancelled)
            .toList()
          ..sort((a, b) => b.startedAt.compareTo(a.startedAt));
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (repository.schedules.any(
          (w) => w.status == ScheduledWorkoutStatus.planned,
        )) ...[
          Text(
            s.trainingScheduled,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          for (final scheduled in repository.schedules.where(
            (w) => w.status == ScheduledWorkoutStatus.planned,
          ))
            Card(
              child: ListTile(
                title: Text(DateFormat.yMMMd().format(scheduled.date)),
                subtitle: Text(
                  repository.routines
                          .where((r) => r.id == scheduled.routineId)
                          .map((r) => r.name)
                          .firstOrNull ??
                      s.trainingRoutines,
                ),
                onTap: () {
                  final routine = repository.routines
                      .where((r) => r.id == scheduled.routineId)
                      .firstOrNull;
                  if (routine != null) _start(routine, scheduled);
                },
                trailing: IconButton(
                  icon: const Icon(Icons.close),
                  tooltip: s.trainingDelete,
                  onPressed: () =>
                      _run(() => repository.deleteSchedule(scheduled.id)),
                ),
              ),
            ),
        ],
        Text(s.trainingWorkouts, style: Theme.of(context).textTheme.titleLarge),
        if (history.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(s.trainingEmpty),
          ),
        for (final workout in history)
          Card(
            child: ListTile(
              leading: Icon(
                workout.status == TrainingSessionStatus.completed
                    ? Icons.check_circle_outline
                    : Icons.play_circle_outline,
              ),
              title: Text(
                workout.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                '${DateFormat.yMMMd().add_Hm().format(workout.startedAt.toLocal())} · ${workout.completedSets} ${s.trainingSets}',
              ),
              onTap: () => _openSession(workout),
              trailing: IconButton(
                tooltip: s.trainingDelete,
                icon: const Icon(Icons.delete_outline),
                onPressed: () async {
                  if (await _confirm(context)) {
                    await _run(() => repository.deleteSession(workout.id));
                  }
                },
              ),
            ),
          ),
      ],
    );
  }

  Future<void> _describeWorkout() async {
    final apple = locator<AppleIntelligenceService>();
    final response = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(
        builder: (_) => AppleAssistInputScreen(
          service: apple,
          task: 'workout',
          title: S.of(context).appleAssistWorkout,
          validate: (result) {
            WorkoutTextItem.decode(result);
          },
        ),
      ),
    );
    if (response == null || !mounted) return;
    final items = WorkoutTextItem.decode(response);
    final exercises = <RoutineExercise>[];
    for (final item in items) {
      if (!mounted) return;
      // Explicit selection prevents a similarly named exercise or load
      // convention being accepted as a fact. Nothing is saved in this loop.
      final exercise = (await showTrainingExercisePicker(
        context,
        repository.exercises,
        title: item.exercise,
      ))?.firstOrNull;
      if (exercise == null || !mounted) return;
      final compatible =
          item.convention != null && item.convention == exercise.loadConvention;
      exercises.add(
        RoutineExercise(
          id: _id(),
          exercise: exercise,
          notes: item.exercise,
          sets: List.generate(
            item.sets,
            (_) => TrainingSet(
              id: _id(),
              targetRepsMin: item.reps,
              targetRepsMax: item.reps,
              targetLoadKg: compatible ? item.loadKg : null,
              notes: compatible || item.loadKg == null
                  ? ''
                  : '${item.exercise}: ${item.loadKg} kg; ${item.convention?.name ?? '?'}',
            ),
          ),
        ),
      );
    }
    if (!mounted) return;
    final draft = TrainingRoutine(
      id: _id(),
      name: S.of(context).appleAssistWorkout,
      exercises: exercises,
      notes: response['_sourceText'] as String,
    );
    await _editRoutine(draft);
  }

  Widget _routines() {
    final s = S.of(context);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _sem(
          'training-new-routine',
          OutlinedButton.icon(
            onPressed: () => _editRoutine(),
            icon: const Icon(Icons.add),
            label: Text(s.trainingNewRoutine),
          ),
        ),
        _sem('training-import-share', OutlinedButton.icon(
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => TrainingShareScreen(importing: true, repository: repository))),
          icon: const Icon(Icons.download), label: Text(s.shareTrainingImport))),
        if (locator.isRegistered<AppleIntelligenceService>())
          FutureBuilder<bool>(
            future: locator<AppleIntelligenceService>().isEnabled(),
            builder: (context, snapshot) => snapshot.data != true
                ? const SizedBox.shrink()
                : _sem(
                    'training-describe-workout',
                    OutlinedButton.icon(
                      onPressed: _describeWorkout,
                      icon: const Icon(Icons.auto_awesome),
                      label: Text(s.appleAssistWorkout),
                    ),
                  ),
          ),
        for (final routine in repository.routines.where((r) => !r.archived))
          Card(
            child: Column(
              children: [
                ListTile(
                  title: Text(
                    routine.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    '${routine.exercises.length} ${s.trainingExercises}',
                  ),
                  onTap: () => _previewRoutine(routine),
                ),
                Wrap(
                  spacing: 4,
                  children: [
                    TextButton.icon(
                      onPressed: () => _start(routine),
                      icon: const Icon(Icons.play_arrow),
                      label: Text(s.trainingStart),
                    ),
                    TextButton(
                      onPressed: () => _editRoutine(routine),
                      child: Text(s.trainingEdit),
                    ),
                    TextButton(
                      onPressed: () => _schedule(routine),
                      child: Text(s.trainingSchedule),
                    ),
                    _sem('training-share-routine-${routine.id}', IconButton(
                      tooltip: s.shareTrainingTitle, onPressed: () => _shareRoutine(routine), icon: const Icon(Icons.ios_share))),
                    IconButton(
                      tooltip: s.trainingDelete,
                      onPressed: () async {
                        if (await _confirm(context)) {
                          await _run(
                            () => repository.deleteRoutine(routine.id),
                          );
                        }
                      },
                      icon: const Icon(Icons.delete_outline),
                    ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }

  Future<void> _shareRoutine(TrainingRoutine routine) => _run(() async {
    final share = TrainingShare.routine(routine);
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => TrainingShareScreen(share: share, repository: repository)));
  });

  Future<void> _previewRoutine(
    TrainingRoutine routine,
  ) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (context) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: .75,
      builder: (context, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.all(20),
        children: [
          Text(routine.name, style: Theme.of(context).textTheme.headlineSmall),
          if (routine.notes.isNotEmpty) Text(routine.notes),
          TrainingMuscleMap(
            sessions: const [],
            targetedExercises: routine.exercises
                .map((e) => e.exercise)
                .toList(),
          ),
          for (final e in routine.exercises)
            ListTile(
              title: Text(e.exercise.name),
              subtitle: Text(
                '${e.sets.length} ${S.of(context).trainingSets} · ${e.sets.map((s) => '${s.targetRepsMin ?? 8}–${s.targetRepsMax ?? 12}').join(' / ')}',
              ),
            ),
        ],
      ),
    ),
  );

  Future<void> _editRoutine([TrainingRoutine? initial]) async {
    final result = await Navigator.of(context).push<TrainingRoutine>(
      MaterialPageRoute(
        builder: (_) =>
            _RoutineEditor(repository: repository, initial: initial),
      ),
    );
    if (result != null) await _run(() => repository.saveRoutine(result));
  }

  Widget _exercises() => TrainingExerciseCatalog(
    exercises: repository.exercises,
    onCreate: _customExercise,
  );

  Future<void> _customExercise() async {
    final name = TextEditingController(),
        equipment = TextEditingController(),
        instructions = TextEditingController();
    var measurement = ExerciseMeasurement.weightReps;
    var convention = LoadConvention.total;
    final muscles = <MuscleGroup, double>{};
    final s = S.of(context);
    final result = await _showTrainingDialog<TrainingExercise>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text(s.trainingNewExercise),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _input('exercise-name', name, s.profileNameLabel),
                  _input('exercise-equipment', equipment, s.trainingEquipment),
                  _enumPicker(
                    'exercise-measurement',
                    s.trainingMeasurement,
                    measurement,
                    ExerciseMeasurement.values,
                    (v) => update(() {
                      measurement = v;
                      convention = v == ExerciseMeasurement.assistedReps
                          ? LoadConvention.assistance
                          : v == ExerciseMeasurement.bodyweightReps
                          ? LoadConvention.addedBodyweight
                          : v == ExerciseMeasurement.duration ||
                                v == ExerciseMeasurement.distance
                          ? LoadConvention.none
                          : LoadConvention.total;
                    }),
                  ),
                  _enumPicker(
                    'exercise-load-convention',
                    s.trainingLoadConvention,
                    convention,
                    LoadConvention.values,
                    (v) => update(() => convention = v),
                  ),
                  _input(
                    'exercise-instructions',
                    instructions,
                    s.trainingInstructions,
                  ),
                  Text(s.trainingTargetedMuscles),
                  for (final muscle in MuscleGroup.values)
                    _sem(
                      'exercise-muscle-${muscle.name}',
                      CheckboxListTile(
                        dense: true,
                        title: Text(trainingMuscleLabel(S.of(context), muscle)),
                        value: muscles.containsKey(muscle),
                        onChanged: (v) => update(() {
                          if (v == true) {
                            muscles[muscle] = 1;
                          } else {
                            muscles.remove(muscle);
                          }
                        }),
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(s.scannerManualEntryCancel),
            ),
            TextButton(
              onPressed: () {
                if (name.text.trim().isEmpty || muscles.isEmpty) return;
                Navigator.pop(
                  context,
                  TrainingExercise(
                    id: _id(),
                    name: name.text.trim(),
                    equipment: equipment.text.trim(),
                    instructions: instructions.text.trim(),
                    measurement: measurement,
                    loadConvention: convention,
                    muscles: muscles,
                    isCustom: true,
                  ),
                );
              },
              child: Text(s.buttonSaveLabel),
            ),
          ],
        ),
      ),
    );
    if (result != null) await _run(() => repository.saveExercise(result));
    name.dispose();
    equipment.dispose();
    instructions.dispose();
  }

  Widget _programs() {
    final s = S.of(context);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _sem(
          'training-new-program',
          OutlinedButton.icon(
            onPressed: _newProgram,
            icon: const Icon(Icons.add),
            label: Text(s.trainingNewProgram),
          ),
        ),
        for (final program in repository.programs.where((p) => !p.archived))
          Card(
            child: Column(
              children: [
                ListTile(
                  title: Text(program.name),
                  subtitle: Text(program.days.map((d) => d.name).join(' → ')),
                  trailing: IconButton(
                    tooltip: s.trainingDelete,
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () async {
                      if (await _confirm(context)) {
                        await _run(() => repository.deleteProgram(program.id));
                      }
                    },
                  ),
                ),
                for (final day in program.days.where((d) => !d.isRestDay))
                  ListTile(
                    title: Text(day.name),
                    trailing: const Icon(Icons.event),
                    onTap: () {
                      final routine = repository.routines
                          .where((r) => r.id == day.routineId)
                          .firstOrNull;
                      if (routine != null) {
                        _schedule(
                          routine,
                          programId: program.id,
                          programDayId: day.id,
                        );
                      }
                    },
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Future<void> _newProgram() async {
    final s = S.of(context), name = TextEditingController();
    final selected = <TrainingRoutine>[];
    final program = await _showTrainingDialog<TrainingProgram>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text(s.trainingNewProgram),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _input('program-name', name, s.profileNameLabel),
                  for (final routine in repository.routines)
                    _sem(
                      'program-routine-${routine.id}',
                      CheckboxListTile(
                        title: Text(routine.name),
                        value: selected.contains(routine),
                        onChanged: (v) => update(() {
                          if (v == true) {
                            selected.add(routine);
                          } else {
                            selected.remove(routine);
                          }
                        }),
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(s.scannerManualEntryCancel),
            ),
            TextButton(
              onPressed: () {
                if (name.text.trim().isEmpty || selected.isEmpty) return;
                Navigator.pop(
                  context,
                  TrainingProgram(
                    id: _id(),
                    name: name.text.trim(),
                    days: selected
                        .map(
                          (r) => ProgramDay(
                            id: _id(),
                            name: r.name,
                            routineId: r.id,
                          ),
                        )
                        .toList(),
                  ),
                );
              },
              child: Text(s.buttonSaveLabel),
            ),
          ],
        ),
      ),
    );
    if (program != null) await _run(() => repository.saveProgram(program));
    name.dispose();
  }

  Future<void> _schedule(
    TrainingRoutine routine, {
    String? programId,
    String? programDayId,
  }) async {
    final day = await showDatePicker(
      context: context,
      initialDate: DateTime.now(),
      firstDate: DateTime.now().subtract(const Duration(days: 365)),
      lastDate: DateTime.now().add(const Duration(days: 3650)),
    );
    if (day != null) {
      await _run(
        () => repository.saveSchedule(
          ScheduledWorkout(
            id: _id(),
            date: day,
            routineId: routine.id,
            programId: programId,
            programDayId: programDayId,
          ),
        ),
      );
    }
  }

  Widget _progress() {
    final s = S.of(context);
    final records = TrainingAnalytics.records(repository.sessions);
    final lb = repository.preferences.weightUnit == TrainingWeightUnit.lb;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        TrainingMuscleMap(sessions: repository.sessions),
        Text(s.trainingRecords, style: Theme.of(context).textTheme.titleLarge),
        if (records.isEmpty)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(s.trainingEmpty),
          ),
        for (final record in records.values)
          Card(
            child: ListTile(
              title: Text(record.exerciseName),
              subtitle: Text(
                '${record.completedSets} ${s.trainingSets} · ${record.bestReps} ${s.trainingReps}\n${s.trainingLoad}: ${_number(record.bestLoadKg == null ? null : record.bestLoadKg! * (lb ? 2.2046226218 : 1))} ${lb ? 'lb' : 'kg'}${record.estimatedOneRepMaxKg == null ? '' : '\n≈ 1RM: ${_number(record.estimatedOneRepMaxKg! * (lb ? 2.2046226218 : 1))} ${lb ? 'lb' : 'kg'}'}',
              ),
            ),
          ),
      ],
    );
  }

  Future<void> _preferences() async {
    final s = S.of(context);
    var unit = repository.preferences.weightUnit;
    final rest = TextEditingController(
      text: _number(repository.preferences.defaultRestSeconds),
    );
    final saved = await _showTrainingDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text(s.settingsLabel),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _enumPicker(
                'training-units',
                s.trainingUnits,
                unit,
                TrainingWeightUnit.values,
                (v) => update(() => unit = v),
              ),
              _input(
                'training-default-rest',
                rest,
                s.trainingRest,
                number: true,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(s.scannerManualEntryCancel),
            ),
            TextButton(
              onPressed: () {
                final seconds = double.tryParse(rest.text);
                if (seconds == null || !seconds.isFinite || seconds < 0) return;
                Navigator.pop(context, true);
              },
              child: Text(s.buttonSaveLabel),
            ),
          ],
        ),
      ),
    );
    if (saved == true) {
      await _run(
        () => repository.savePreferences(
          repository.preferences.copyWith(
            weightUnit: unit,
            defaultRestSeconds: double.parse(rest.text),
          ),
        ),
      );
    }
    rest.dispose();
  }

  Future<void> _backup() async {
    final s = S.of(context);
    final text = TextEditingController(text: repository.exportJson());
    await _showTrainingDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(s.trainingBackup),
        content: SizedBox(
          width: 500,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(s.trainingBackupHint),
                _sem(
                  'training-backup-json',
                  TextField(controller: text, minLines: 6, maxLines: 12),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: text.text));
              if (context.mounted) {
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(SnackBar(content: Text(s.trainingCopied)));
              }
            },
            child: Text(s.trainingCopy),
          ),
          TextButton(
            onPressed: () async {
              await _run(() => repository.importJson(text.text));
            },
            child: Text(s.importAction),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(s.dialogCloseLabel),
          ),
        ],
      ),
    );
    text.dispose();
  }
}

Widget _input(
  String id,
  TextEditingController controller,
  String label, {
  bool number = false,
}) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 6),
  child: _sem(
    'training-$id',
    TextField(
      controller: controller,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
      keyboardType: number
          ? const TextInputType.numberWithOptions(decimal: true)
          : TextInputType.text,
    ),
  ),
);
Widget _enumPicker<T extends Enum>(
  String id,
  String label,
  T value,
  List<T> values,
  ValueChanged<T> changed,
) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 6),
  child: _sem(
    'training-$id',
    DropdownButtonFormField<T>(
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
      items: values
          .map(
            (v) => DropdownMenuItem(
              value: v,
              child: Text(
                _label(v),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          )
          .toList(),
      onChanged: (v) {
        if (v != null) changed(v);
      },
    ),
  ),
);
Future<bool> _confirm(BuildContext context) async =>
    await _showTrainingDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        content: Text(S.of(context).trainingDeleteConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(S.of(context).scannerManualEntryCancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(S.of(context).trainingDelete),
          ),
        ],
      ),
    ) ??
    false;

class TrainingSessionScreen extends StatefulWidget {
  const TrainingSessionScreen({
    super.key,
    required this.sessionId,
    required this.repository,
  });
  final String sessionId;
  final TrainingRepository repository;
  @override
  State<TrainingSessionScreen> createState() => _TrainingSessionScreenState();
}

class _TrainingSessionScreenState extends State<TrainingSessionScreen> {
  final _writes = Lock();
  final _rowKeys = <String, GlobalKey<TrainingSetRowState>>{};
  bool saving = false, _allowPop = false;
  List<TrainingSession>? _cachedSessions;
  String? _cachedSessionId;
  Map<String, SessionExercise> _previousByExercise = const {};
  TrainingSession? get session => widget.repository.sessions
      .where((s) => s.id == widget.sessionId)
      .firstOrNull;
  bool get active => session?.status == TrainingSessionStatus.inProgress;
  double get multiplier =>
      widget.repository.preferences.weightUnit == TrainingWeightUnit.lb
      ? 2.2046226218
      : 1;
  String get unit => widget.repository.preferences.weightUnit.name;

  Map<String, SessionExercise> _previousFor(
    List<TrainingSession> allSessions,
    String currentId,
  ) {
    if (!identical(allSessions, _cachedSessions) ||
        currentId != _cachedSessionId) {
      _cachedSessions = allSessions;
      _cachedSessionId = currentId;
      _previousByExercise = TrainingAnalytics.previousExercises(
        allSessions,
        excludingSessionId: currentId,
      );
    }
    return _previousByExercise;
  }

  Future<bool> _mutate(TrainingSession Function(TrainingSession) change) =>
      _writes.synchronized(() async {
        final before = session;
        if (before == null) return false;
        if (mounted) setState(() => saving = true);
        try {
          final next = change(before);
          await widget.repository.saveSession(
            next.copyWith(revision: before.revision + 1),
          );
          return true;
        } catch (_) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(S.of(context).trainingInvalid)),
            );
          }
          return false;
        } finally {
          if (mounted) setState(() => saving = false);
        }
      });
  Future<void> _save(TrainingSession next) async {
    await _mutate((_) => next);
  }

  Future<bool> _flushRows() async {
    FocusManager.instance.primaryFocus?.unfocus();
    var valid = true;
    for (final key in _rowKeys.values.toList()) {
      if (key.currentState != null && !await key.currentState!.flush()) {
        valid = false;
      }
    }
    await _writes.synchronized(() {});
    return valid;
  }

  Future<void> _leave() async {
    await _flushRows();
    if (!mounted) return;
    setState(() => _allowPop = true);
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _writeSet(
    String exerciseId,
    String setId,
    TrainingSet value,
  ) async {
    final success = await _mutate((current) {
      final exercises = current.exercises.toList();
      final index = exercises.indexWhere((e) => e.id == exerciseId);
      if (index < 0) return current;
      final e = exercises[index], sets = exercises[index].sets.toList();
      final setIndex = sets.indexWhere((s) => s.id == setId);
      if (setIndex < 0) return current;
      final wasCompleted = sets[setIndex].status == TrainingSetStatus.completed;
      sets[setIndex] = value;
      exercises[index] = e.copyWith(sets: sets);
      var next = current.copyWith(exercises: exercises);
      if (!wasCompleted &&
          value.status == TrainingSetStatus.completed &&
          current.status == TrainingSessionStatus.inProgress &&
          value.restSeconds > 0) {
        next = next.copyWith(
          restEndsAt: DateTime.now().add(
            Duration(milliseconds: (value.restSeconds * 1000).round()),
          ),
        );
      }
      return next;
    });
    if (!success) throw StateError('Could not save set');
  }

  Future<void> _addExercise() async {
    await _flushRows();
    if (!mounted) return;
    final chosen = await showTrainingExercisePicker(
      context,
      widget.repository.exercises,
      multiple: true,
    );
    if (chosen == null || chosen.isEmpty) return;
    await _mutate(
      (current) => current.copyWith(
        exercises: [
          ...current.exercises,
          for (final exercise in chosen)
            SessionExercise(
              id: _id(),
              exercise: exercise,
              sets: List.generate(
                3,
                (_) => TrainingSet(
                  id: _id(),
                  targetRepsMin: 8,
                  targetRepsMax: 12,
                  restSeconds: widget.repository.preferences.defaultRestSeconds,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _exerciseAction(String id, String action) async {
    await _flushRows();
    final before = session?.exercises.where((e) => e.id == id).firstOrNull;
    if (before == null || !mounted) return;
    if (action == 'info') {
      await showTrainingExerciseInfo(context, before.exercise);
      return;
    }
    TrainingExercise? replacement;
    String? group;
    double? rest;
    if (action == 'substitute') {
      replacement = await _pickExercise(context, widget.repository);
      if (replacement == null || !mounted) return;
    }
    if (action == 'group') {
      group = await _textDialog(
        context,
        S.of(context).trainingSuperset,
        before.groupId ?? '',
      );
      if (group == null || !mounted) return;
    }
    if (action == 'rest') {
      final text = await _textDialog(
        context,
        S.of(context).trainingRest,
        _number(before.sets.firstOrNull?.restSeconds ?? 90),
      );
      if (text == null) return;
      rest = double.tryParse(text.replaceAll(',', '.'));
      if (rest == null || !rest.isFinite || rest < 0 || rest > 86400) return;
    }
    await _mutate((current) {
      final exercises = current.exercises.toList();
      final index = exercises.indexWhere((e) => e.id == id);
      if (index < 0) return current;
      final e = exercises[index];
      if (action == 'delete') {
        exercises.removeAt(index);
      } else if (action == 'up' || action == 'down') {
        final target = action == 'up' ? index - 1 : index + 1;
        if (target >= 0 && target < exercises.length) {
          exercises.insert(target, exercises.removeAt(index));
        }
      } else if (replacement != null) {
        exercises[index] = SessionExercise(
          id: id,
          exercise: replacement,
          groupId: e.groupId,
          substitutedForExerciseId: e.exercise.id,
          sets: e.sets
              .map(
                (s) => TrainingSet(
                  id: s.id,
                  type: s.type,
                  targetRepsMin: s.targetRepsMin,
                  targetRepsMax: s.targetRepsMax,
                  restSeconds: s.restSeconds,
                ),
              )
              .toList(),
        );
      } else if (group != null) {
        exercises[index] = e.copyWith(
          groupId: group,
          clearGroupId: group.isEmpty,
        );
      } else if (rest != null) {
        exercises[index] = e.copyWith(
          sets: e.sets.map((s) => s.copyWith(restSeconds: rest)).toList(),
        );
      }
      return current.copyWith(exercises: exercises);
    });
  }

  Future<void> _editSet(int exerciseIndex, int setIndex) async {
    await _flushRows();
    if (!mounted || session == null) return;
    final current = session!,
        e = session!.exercises[exerciseIndex],
        before = session!.exercises[exerciseIndex].sets[setIndex];
    final result = await _setDialog(
      context,
      before,
      e.exercise,
      multiplier: multiplier,
      unit: unit,
    );
    if (result == null) return;
    if (result.$2) {
      await _mutate(
        (latest) => latest.copyWith(
          exercises: [
            for (final item in latest.exercises)
              if (item.id == e.id)
                item.copyWith(
                  sets: item.sets.where((s) => s.id != before.id).toList(),
                )
              else
                item,
          ],
        ),
      );
    } else {
      await _writeSet(
        current.exercises[exerciseIndex].id,
        before.id,
        result.$1,
      );
    }
  }

  Future<void> _menu(String action) async {
    await _flushRows();
    if (!mounted) return;
    if (action == 'edit') {
      await _editDetails();
    } else if (action == 'share') {
      final current = session;
      if (current != null) {
        try {
          final share = TrainingShare.workout(current);
          await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => TrainingShareScreen(share: share, repository: widget.repository)));
        } on Exception {
          if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(S.of(context).shareTrainingInvalid)));
        }
      }
    } else if (action == 'routine') {
      await _saveRoutine();
    } else if (action == 'health') {
      await _health();
    } else if (action == 'pause') {
      final now = DateTime.now();
      await _mutate(
        (current) => current.status == TrainingSessionStatus.inProgress
            ? current.copyWith(
                status: TrainingSessionStatus.paused,
                pausedAt: now,
                clearRestEndsAt: true,
              )
            : current.copyWith(
                status: TrainingSessionStatus.inProgress,
                pausedSeconds:
                    current.pausedSeconds +
                    (current.pausedAt == null
                        ? 0
                        : now.difference(current.pausedAt!).inMilliseconds /
                              1000),
                clearPausedAt: true,
              ),
      );
    } else if (action == 'cancel' && await _confirm(context)) {
      await _mutate(
        (current) => current.copyWith(
          status: TrainingSessionStatus.cancelled,
          endedAt: DateTime.now(),
          clearRestEndsAt: true,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.repository,
    builder: (context, _) {
      final allSessions = widget.repository.sessions;
      final current = allSessions
          .where((s) => s.id == widget.sessionId)
          .firstOrNull;
      final s = S.of(context);
      if (current == null) {
        return Scaffold(
          appBar: AppBar(),
          body: Center(child: Text(s.trainingEmpty)),
        );
      }
      final previousMap = _previousFor(allSessions, current.id);
      final liveSetIds = {
        for (final e in current.exercises)
          for (final set in e.sets) set.id,
      };
      _rowKeys.removeWhere((id, _) => !liveSetIds.contains(id));
      final isLive =
          current.status == TrainingSessionStatus.inProgress ||
          current.status == TrainingSessionStatus.paused;
      var volume = 0.0;
      for (final e in current.exercises) {
        if (e.exercise.loadConvention == LoadConvention.assistance) continue;
        for (final set in e.sets.where(
          (s) => s.status == TrainingSetStatus.completed,
        )) {
          volume +=
              (set.loadKg ?? 0) *
              (set.reps ?? 0) *
              (e.exercise.loadConvention == LoadConvention.perDumbbell &&
                      set.side == TrainingSide.both
                  ? 2
                  : 1);
        }
      }
      return PopScope(
        canPop: _allowPop,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _leave();
        },
        child: Scaffold(
          appBar: AppBar(
            leading: _sem(
              'training-logbook-back',
              IconButton(
                onPressed: _leave,
                icon: const Icon(Icons.keyboard_arrow_down),
              ),
            ),
            title: Text(
              current.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            actions: [
              if (isLive)
                _sem(
                  'training-session-finish',
                  TextButton(
                    onPressed: saving ? null : _finish,
                    child: Text(
                      s.trainingFinish,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              _sem(
                'training-session-menu',
                PopupMenuButton<String>(
                  enabled: !saving,
                  onSelected: (v) => _menu(v),
                  itemBuilder: (_) => [
                    PopupMenuItem(value: 'share', child: Text(s.shareTrainingTitle)),
                    PopupMenuItem(value: 'edit', child: Text(s.trainingEdit)),
                    PopupMenuItem(
                      value: 'routine',
                      child: Text(s.trainingSaveRoutine),
                    ),
                    if (isLive)
                      PopupMenuItem(
                        value: 'pause',
                        child: Text(
                          active ? s.trainingPause : s.trainingResume,
                        ),
                      ),
                    if (isLive)
                      PopupMenuItem(
                        value: 'cancel',
                        child: Text(s.trainingCancelWorkout),
                      ),
                    if (!isLive)
                      PopupMenuItem(
                        value: 'health',
                        child: Text(s.trainingLinkHealth),
                      ),
                  ],
                ),
              ),
            ],
          ),
          body: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                child: Row(
                  children: [
                    _metric(s.trainingSets, '${current.completedSets}'),
                    _metric(
                      s.trainingVolume,
                      '${_number(volume * multiplier)} $unit',
                    ),
                    _SessionDurationMetric(
                      label: s.trainingDurationHeader,
                      session: current,
                    ),
                  ],
                ),
              ),
              SizedBox(
                height: 2,
                child: saving
                    ? const LinearProgressIndicator(minHeight: 2)
                    : null,
              ),
              const Divider(height: 1),
              Expanded(
                child: current.exercises.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(32),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.fitness_center, size: 48),
                              const SizedBox(height: 16),
                              Text(
                                s.trainingLogbookEmpty,
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 16),
                              _sem(
                                'training-empty-add-exercise',
                                FilledButton.icon(
                                  onPressed: _addExercise,
                                  icon: const Icon(Icons.add),
                                  label: Text(s.trainingAddExercise),
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
                        itemCount: current.exercises.length,
                        itemBuilder: (context, index) => _exercise(
                          index,
                          current.exercises[index],
                          current,
                          previousMap[current.exercises[index].exercise.id],
                        ),
                      ),
              ),
              if (isLive && current.restEndsAt != null)
                _RestTimerBanner(
                  restEndsAt: current.restEndsAt!,
                  restLabel: s.trainingRestTimer,
                  skipLabel: s.trainingSkipRest,
                  onSkip: () => _mutate(
                    (c) => c.copyWith(clearRestEndsAt: true),
                  ),
                ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: SizedBox(
                    width: double.infinity,
                    child: isLive
                        ? _sem(
                            'training-session-add-exercise',
                            OutlinedButton.icon(
                              onPressed:
                                  current.status == TrainingSessionStatus.paused
                                  ? null
                                  : _addExercise,
                              icon: const Icon(Icons.add),
                              label: Text(s.trainingAddExercise),
                            ),
                          )
                        : _sem(
                            'training-session-repeat',
                            FilledButton.icon(
                              onPressed: _repeat,
                              icon: const Icon(Icons.replay),
                              label: Text(s.trainingRepeat),
                            ),
                          ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );

  Widget _metric(String label, String value) => Expanded(
    child: Column(
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.labelSmall,
        ),
        const SizedBox(height: 4),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
      ],
    ),
  );

  Widget _exercise(
    int index,
    SessionExercise exercise,
    TrainingSession current,
    SessionExercise? previous,
  ) {
    final s = S.of(context);
    final lastSets =
        previous?.sets
            .where((s) => s.status == TrainingSetStatus.completed)
            .toList() ??
        [];
    final enabled = current.status != TrainingSessionStatus.paused;
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 4, 0),
            child: Row(
              children: [
                Expanded(
                  child: AutoSizeText(
                    exercise.exercise.name,
                    maxLines: 2,
                    minFontSize: 15,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                _sem(
                  'training-exercise-rest-${exercise.id}',
                  IconButton(
                    tooltip: s.trainingRest,
                    onPressed: () => _exerciseAction(exercise.id, 'rest'),
                    icon: const Icon(Icons.timer_outlined, size: 20),
                  ),
                ),
                _sem(
                  'training-exercise-menu-${exercise.id}',
                  PopupMenuButton<String>(
                    onSelected: (v) => _exerciseAction(exercise.id, v),
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: 'info',
                        child: Text(s.trainingInstructions),
                      ),
                      PopupMenuItem(
                        value: 'substitute',
                        child: Text(s.trainingSubstitute),
                      ),
                      PopupMenuItem(
                        value: 'group',
                        child: Text(s.trainingSuperset),
                      ),
                      PopupMenuItem(value: 'up', child: Text(s.trainingMoveUp)),
                      PopupMenuItem(
                        value: 'down',
                        child: Text(s.trainingMoveDown),
                      ),
                      PopupMenuItem(
                        value: 'delete',
                        child: Text(s.trainingDelete),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (exercise.groupId?.isNotEmpty == true)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  '${s.trainingSuperset}: ${exercise.groupId}',
                  style: Theme.of(context).textTheme.labelSmall,
                ),
              ),
            ),
          TrainingSetTableHeader(exercise: exercise.exercise, unit: unit),
          for (final entry in exercise.sets.asMap().entries)
            TrainingSetRow(
              key: _rowKeys.putIfAbsent(
                entry.value.id,
                () => GlobalKey<TrainingSetRowState>(),
              ),
              set: entry.value,
              exercise: exercise.exercise,
              index: entry.key,
              previous: entry.key < lastSets.length
                  ? lastSets[entry.key]
                  : null,
              enabled: enabled,
              multiplier: multiplier,
              unit: unit,
              onDetails: () => _editSet(index, entry.key),
              onChanged: (value) =>
                  _writeSet(exercise.id, entry.value.id, value),
            ),
          Row(
            children: [
              Expanded(
                child: _sem(
                  'training-add-set-${exercise.id}',
                  TextButton.icon(
                    onPressed: !enabled
                        ? null
                        : () async {
                            await _flushRows();
                            await _mutate(
                              (c) => c.copyWith(
                                exercises: [
                                  for (final e in c.exercises)
                                    if (e.id != exercise.id)
                                      e
                                    else
                                      e.copyWith(
                                        sets: [
                                          ...e.sets,
                                          TrainingSet(
                                            id: _id(),
                                            targetLoadKg:
                                                e.sets.lastOrNull?.targetLoadKg,
                                            targetRepsMin:
                                                e
                                                    .sets
                                                    .lastOrNull
                                                    ?.targetRepsMin ??
                                                8,
                                            targetRepsMax:
                                                e
                                                    .sets
                                                    .lastOrNull
                                                    ?.targetRepsMax ??
                                                12,
                                            restSeconds:
                                                e
                                                    .sets
                                                    .lastOrNull
                                                    ?.restSeconds ??
                                                widget
                                                    .repository
                                                    .preferences
                                                    .defaultRestSeconds,
                                          ),
                                        ],
                                      ),
                                ],
                              ),
                            );
                          },
                    icon: const Icon(Icons.add),
                    label: Text(s.trainingAddSet),
                  ),
                ),
              ),
              _sem(
                'training-superset-${exercise.id}',
                TextButton.icon(
                  onPressed: !enabled
                      ? null
                      : () => _exerciseAction(exercise.id, 'group'),
                  icon: const Icon(Icons.link),
                  label: Text(s.trainingSuperset),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _editDetails() async {
    final s = S.of(context), current = session!;
    final name = TextEditingController(text: current.name),
        notes = TextEditingController(text: current.notes),
        credit = TextEditingController(text: _number(current.creditedKcal));
    final save = await _showTrainingDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(s.trainingEdit),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _input('session-name', name, s.profileNameLabel),
              _input('session-notes', notes, s.trainingNotes),
              _input('session-credit', credit, s.trainingCredit, number: true),
              Text(s.trainingCreditHint),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(s.scannerManualEntryCancel),
          ),
          TextButton(
            onPressed: () {
              final kcal = double.tryParse(credit.text);
              if (name.text.trim().isNotEmpty &&
                  kcal != null &&
                  kcal.isFinite &&
                  kcal >= 0) {
                Navigator.pop(context, true);
              }
            },
            child: Text(s.buttonSaveLabel),
          ),
        ],
      ),
    );
    if (save == true) {
      await _save(
        current.copyWith(
          name: name.text.trim(),
          notes: notes.text,
          creditedKcal: double.parse(credit.text),
        ),
      );
    }
    name.dispose();
    notes.dispose();
    credit.dispose();
  }

  Future<void> _finish() async {
    if (!await _flushRows() || !mounted) return;
    final current = session!;
    if (current.completedSets == 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(S.of(context).trainingNoCompleted)),
      );
      return;
    }
    final now = DateTime.now();
    await _save(
      current.copyWith(
        status: TrainingSessionStatus.completed,
        endedAt: now,
        pausedSeconds:
            current.pausedSeconds +
            (current.pausedAt == null
                ? 0
                : now.difference(current.pausedAt!).inMilliseconds / 1000),
        clearPausedAt: true,
        clearRestEndsAt: true,
      ),
    );
  }

  Future<void> _saveRoutine() async {
    final current = session!;
    final name = await _textDialog(
      context,
      S.of(context).trainingSaveRoutine,
      current.name,
    );
    if (name == null || name.trim().isEmpty) return;
    await widget.repository.saveRoutine(
      TrainingRoutine(
        id: _id(),
        name: name.trim(),
        notes: current.notes,
        exercises: current.exercises
            .map(
              (e) => RoutineExercise(
                id: _id(),
                exercise: e.exercise,
                notes: e.notes,
                groupId: e.groupId,
                sets: e.sets
                    .map(
                      (s) => TrainingSet(
                        id: _id(),
                        type: s.type,
                        targetLoadKg: s.targetLoadKg ?? s.loadKg,
                        targetRepsMin: s.targetRepsMin ?? s.reps,
                        targetRepsMax: s.targetRepsMax ?? s.reps,
                        restSeconds: s.restSeconds,
                        side: s.side,
                      ),
                    )
                    .toList(),
              ),
            )
            .toList(),
      ),
    );
  }

  Future<void> _repeat() async {
    final current = session!;
    final routine = TrainingRoutine(
      id: current.routineId ?? _id(),
      name: current.name,
      exercises: current.exercises
          .map(
            (e) => RoutineExercise(
              id: _id(),
              exercise: e.exercise,
              groupId: e.groupId,
              notes: e.notes,
              sets: e.sets
                  .map(
                    (s) => TrainingSet(
                      id: _id(),
                      type: s.type,
                      targetLoadKg: s.loadKg ?? s.targetLoadKg,
                      targetRepsMin: s.targetRepsMin ?? s.reps,
                      targetRepsMax: s.targetRepsMax ?? s.reps,
                      restSeconds: s.restSeconds,
                      side: s.side,
                    ),
                  )
                  .toList(),
            ),
          )
          .toList(),
    );
    final existing = widget.repository.sessions
        .where(
          (s) =>
              s.status == TrainingSessionStatus.inProgress ||
              s.status == TrainingSessionStatus.paused,
        )
        .firstOrNull;
    final next =
        existing ??
        TrainingSession.fromRoutine(
          id: _id(),
          routine: routine,
          startedAt: DateTime.now(),
          newId: _id,
        );
    if (existing == null) await widget.repository.saveSession(next);
    if (mounted) {
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => TrainingSessionScreen(
            sessionId: next.id,
            repository: widget.repository,
          ),
        ),
      );
    }
  }

  Future<void> _health() async {
    final candidates = await widget.repository.healthCandidates(session!);
    if (!mounted) return;
    final s = S.of(context);
    final activityId = await _showTrainingDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(s.trainingLinkHealth),
        content: SizedBox(
          width: 420,
          child: candidates.isEmpty
              ? Text(s.trainingNoHealth)
              : ListView(
                  shrinkWrap: true,
                  children: [
                    for (final a in candidates)
                      ListTile(
                        title: Text(a.physicalActivityEntity.getName(context)),
                        subtitle: Text(
                          '${DateFormat.yMMMd().add_Hm().format(a.date)} · ${_number(a.sourceReportedKcal ?? a.burnedKcal)} kcal',
                        ),
                        onTap: () => Navigator.pop(context, a.id),
                      ),
                  ],
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(s.dialogCloseLabel),
          ),
        ],
      ),
    );
    if (activityId != null) {
      try {
        await widget.repository.linkHealthWorkout(session!.id, activityId);
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(e.toString())));
        }
      }
    }
  }
}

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

class _RestTimerBanner extends StatefulWidget {
  const _RestTimerBanner({
    required this.restEndsAt,
    required this.restLabel,
    required this.skipLabel,
    required this.onSkip,
  });

  final DateTime restEndsAt;
  final String restLabel;
  final String skipLabel;
  final VoidCallback onSkip;

  @override
  State<_RestTimerBanner> createState() => _RestTimerBannerState();
}

class _RestTimerBannerState extends State<_RestTimerBanner> {
  Timer? _ticker;

  int get _remaining => widget.restEndsAt.difference(DateTime.now()).inSeconds;

  @override
  void initState() {
    super.initState();
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant _RestTimerBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.restEndsAt != widget.restEndsAt) {
      _syncTicker();
    }
  }

  void _syncTicker() {
    _ticker?.cancel();
    _ticker = null;
    if (_remaining > 0) {
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        if (_remaining <= 0) {
          _ticker?.cancel();
          _ticker = null;
        }
        setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final remaining = _remaining;
    if (remaining <= 0) return const SizedBox.shrink();
    return Material(
      color: Theme.of(context).colorScheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
        child: Row(
          children: [
            const Icon(Icons.timer_outlined, size: 18),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '${widget.restLabel}: ${remaining ~/ 60}:${(remaining % 60).toString().padLeft(2, '0')}',
              ),
            ),
            _sem(
              'training-skip-rest',
              TextButton(
                onPressed: widget.onSkip,
                child: Text(widget.skipLabel),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
