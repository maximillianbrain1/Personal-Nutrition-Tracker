part of 'training_page.dart';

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

  Future<void> _startNewFromSession() async {
    await _flushRows();
    if (!mounted) return;
    await showTrainingQuickAddSheet(
      context,
      repository: widget.repository,
      replaceCurrentRoute: true,
      currentSessionId: session?.id,
    );
  }

  Future<void> _menu(String action) async {
    await _flushRows();
    if (!mounted) return;
    if (action == 'new') {
      await showTrainingQuickAddSheet(
        context,
        repository: widget.repository,
        replaceCurrentRoute: true,
        currentSessionId: session?.id,
      );
      return;
    }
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
              _sem(
                'training-session-new-workout',
                IconButton(
                  tooltip: s.trainingNewWorkout,
                  onPressed: saving ? null : _startNewFromSession,
                  icon: const Icon(Icons.add_box_outlined),
                ),
              ),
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
                    PopupMenuItem(
                      value: 'new',
                      child: Text(s.trainingNewWorkout),
                    ),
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
                  onAdjust: (deltaSeconds) => _mutate((c) {
                    final baseEnd = c.restEndsAt;
                    if (baseEnd == null) return c;
                    final next = baseEnd.add(Duration(seconds: deltaSeconds));
                    if (!next.isAfter(DateTime.now())) {
                      return c.copyWith(clearRestEndsAt: true);
                    }
                    return c.copyWith(restEndsAt: next);
                  }),
                  onSkip: () => _mutate(
                    (c) => c.copyWith(clearRestEndsAt: true),
                  ),
                ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: isLive
                      ? SizedBox(
                          width: double.infinity,
                          child: _sem(
                            'training-session-add-exercise',
                            OutlinedButton.icon(
                              onPressed:
                                  current.status == TrainingSessionStatus.paused
                                  ? null
                                  : _addExercise,
                              icon: const Icon(Icons.add),
                              label: Text(s.trainingAddExercise),
                            ),
                          ),
                        )
                      : Row(
                          children: [
                            Expanded(
                              child: _sem(
                                'training-session-repeat',
                                FilledButton.icon(
                                  onPressed: _repeat,
                                  icon: const Icon(Icons.replay),
                                  label: Text(
                                    s.trainingRepeat,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _sem(
                                'training-session-bottom-new-workout',
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size(64, 52),
                                  ),
                                  onPressed: _startNewFromSession,
                                  icon: const Icon(Icons.add_rounded),
                                  label: Text(
                                    s.trainingNewWorkout,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                            ),
                          ],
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
    final resolved = await resolveAndCloseActiveWorkout(
      context,
      repository: widget.repository,
    );
    if (!resolved || !mounted) return;
    final next = TrainingSession.fromRoutine(
      id: _id(),
      routine: routine,
      startedAt: DateTime.now(),
      newId: _id,
    );
    await widget.repository.saveSession(next);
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
      } catch (e, stackTrace) {
        _trainingLog.warning('Health workout link failed', e, stackTrace);
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(_friendlyTrainingError(context, e))));
        }
      }
    }
  }
}

