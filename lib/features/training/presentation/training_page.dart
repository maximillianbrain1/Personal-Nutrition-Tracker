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
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/utils/notification_service.dart';
import 'package:intl/intl.dart';
import 'package:opennutritracker/core/utils/id_generator.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/training/data/training_repository.dart';
import 'package:opennutritracker/features/training/domain/training_analytics.dart';
import 'package:opennutritracker/features/training/domain/training_models.dart';
import 'package:opennutritracker/features/training/presentation/widgets/muscle_map.dart';
import 'package:opennutritracker/features/training/presentation/widgets/training_progress_dashboard.dart';
import 'package:opennutritracker/features/training/presentation/widgets/training_quick_add_sheet.dart';
import 'package:opennutritracker/generated/l10n.dart';

part 'training_session_screen.dart';
part 'widgets/training_dialogs_and_routine_editor.dart';
part 'widgets/training_rest_timer_banner.dart';

String _id() => IdGenerator.getUniqueID();
Widget _sem(String id, Widget child) => Semantics(identifier: id, child: child);
String _number(num? n) => n == null
    ? '—'
    : n == n.roundToDouble()
    ? n.toInt().toString()
    : n.toStringAsFixed(1);

final _trainingLog = Logger('TrainingPage');

String _friendlyTrainingError(BuildContext context, Object error) {
  if (error is FormatException && error.message.trim().isNotEmpty) {
    return error.message;
  }
  return S.of(context).trainingInvalid;
}

String _label(Enum e) {
  final words = e.name
      .replaceAllMapped(RegExp('[A-Z]'), (m) => ' ${m[0]!.toLowerCase()}')
      .trim();
  if (words.isEmpty) return e.name;
  return words[0].toUpperCase() + words.substring(1);
}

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

Future<void> openTrainingRoutineEditor(
  BuildContext context,
  TrainingRepository repository, [
  TrainingRoutine? initial,
]) async {
  final result = await Navigator.of(context).push<TrainingRoutine>(
    MaterialPageRoute(
      builder: (_) => _RoutineEditor(repository: repository, initial: initial),
    ),
  );
  if (result != null) {
    await repository.saveRoutine(result);
  }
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
    } catch (error, stackTrace) {
      _trainingLog.warning('Training operation failed', error, stackTrace);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_friendlyTrainingError(context, error))),
        );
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
    if (routine == null && scheduled == null) {
      if (active.isNotEmpty) {
        await _openSession(active.first);
      } else {
        await showTrainingQuickAddSheet(context, repository: repository);
      }
      return;
    }
    if (active.isNotEmpty) {
      final resolved = await resolveAndCloseActiveWorkout(
        context,
        repository: repository,
      );
      if (!resolved || !mounted) return;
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
            padding: const EdgeInsets.fromLTRB(16, 10, 8, 2),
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
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ),
                if (active.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  _sem(
                    'training-new-workout',
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(52, 52),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                      ),
                      onPressed: () => showTrainingQuickAddSheet(
                        context,
                        repository: repository,
                      ),
                      icon: const Icon(Icons.add_rounded, size: 20),
                      label: Text(
                        s.trainingNewWorkout,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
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

  Widget _progress() => TrainingProgressDashboard(
    repository: repository,
    onOpenSession: _openSession,
  );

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

