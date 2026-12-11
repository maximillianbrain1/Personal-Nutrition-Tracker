import 'dart:async';
import 'package:flutter/material.dart';
import 'package:opennutritracker/features/training/domain/training_models.dart';
import 'package:opennutritracker/generated/l10n.dart';

class TrainingSetRow extends StatefulWidget {
  const TrainingSetRow({
    super.key,
    required this.set,
    required this.exercise,
    required this.index,
    required this.onChanged,
    required this.onDetails,
    required this.multiplier,
    required this.unit,
    this.previous,
    this.enabled = true,
  });
  final TrainingSet set;
  final TrainingExercise exercise;
  final int index;
  final double multiplier;
  final String unit;
  final TrainingSet? previous;
  final bool enabled;
  final Future<void> Function(TrainingSet) onChanged;
  final VoidCallback onDetails;
  @override
  TrainingSetRowState createState() => TrainingSetRowState();
}

class TrainingSetRowState extends State<TrainingSetRow> {
  late final load = TextEditingController(
    text: _format(
      widget.set.loadKg == null ? null : widget.set.loadKg! * widget.multiplier,
    ),
  );
  late final reps = TextEditingController(text: _format(widget.set.reps));
  late final rir = TextEditingController(
    text: _format(widget.set.repsInReserve),
  );
  late final duration = TextEditingController(
    text: _format(widget.set.durationSeconds),
  );
  late final distance = TextEditingController(
    text: _format(widget.set.distanceMeters),
  );
  Timer? _timer;
  final _focus = <TextEditingController, FocusNode>{};
  Future<bool>? _pending;
  int _generation = 0;
  bool _dirty = false, _invalid = false;

  @override
  void didUpdateWidget(covariant TrainingSetRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_dirty) {
      _sync(
        load,
        widget.set.loadKg == null
            ? null
            : widget.set.loadKg! * widget.multiplier,
      );
      _sync(reps, widget.set.reps);
      _sync(rir, widget.set.repsInReserve);
      _sync(duration, widget.set.durationSeconds);
      _sync(distance, widget.set.distanceMeters);
    }
  }

  void _sync(TextEditingController c, num? value) {
    if (_focus[c]?.hasFocus ?? false) return;
    final text = _format(value);
    if (c.text != text) c.text = text;
  }

  void _edited(String _) {
    _generation++;
    _dirty = true;
    if (_invalid) setState(() => _invalid = false);
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 450), () => _commit());
  }

  Future<bool> flush() async {
    _timer?.cancel();
    final pending = _pending;
    if (pending != null) await pending;
    return _dirty ? _commit() : true;
  }

  Future<bool> _commit({bool toggle = false}) {
    if (_pending != null) {
      return _pending!.then((_) => _commit(toggle: toggle));
    }
    final future = _write(toggle: toggle);
    _pending = future;
    return future.whenComplete(() => _pending = null);
  }

  Future<bool> _write({required bool toggle}) async {
    _timer?.cancel();
    final generation = _generation;
    double? parse(TextEditingController c) => c.text.trim().isEmpty
        ? null
        : double.tryParse(c.text.replaceAll(',', '.').trim());
    final l = parse(load),
        r = parse(reps),
        reserve = parse(rir),
        seconds = parse(duration),
        meters = parse(distance);
    final malformed = [
      load,
      reps,
      rir,
      duration,
      distance,
    ].any((c) => c.text.trim().isNotEmpty && parse(c) == null);
    final status = toggle
        ? (widget.set.status == TrainingSetStatus.completed
              ? TrainingSetStatus.pending
              : TrainingSetStatus.completed)
        : widget.set.status;
    var next = widget.set.copyWith(
      loadKg: l == null ? null : l / widget.multiplier,
      clearLoadKg: l == null,
      reps: r?.toInt(),
      clearReps: r == null,
      repsInReserve:
          widget.set.type == TrainingSetType.failure &&
              status == TrainingSetStatus.completed
          ? 0
          : reserve,
      clearRepsInReserve:
          reserve == null && widget.set.type != TrainingSetType.failure,
      durationSeconds: seconds,
      clearDurationSeconds: seconds == null,
      distanceMeters: meters,
      clearDistanceMeters: meters == null,
      status: status,
      completedAt: status == TrainingSetStatus.completed
          ? widget.set.completedAt ?? DateTime.now()
          : null,
      clearCompletedAt: status != TrainingSetStatus.completed,
    );
    final bad =
        malformed ||
        [
          l,
          r,
          reserve,
          seconds,
          meters,
        ].any((v) => v != null && (!v.isFinite || v < 0)) ||
        (r != null && r != r.truncateToDouble()) ||
        (reserve != null && reserve > 10) ||
        (status == TrainingSetStatus.completed &&
            !next.validFor(widget.exercise.measurement));
    if (bad) {
      if (mounted) setState(() => _invalid = true);
      return false;
    }
    try {
      await widget.onChanged(next);
      if (generation == _generation) _dirty = false;
      return true;
    } catch (_) {
      if (mounted) setState(() => _invalid = true);
      return false;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    for (final node in _focus.values) {
      node.dispose();
    }
    for (final c in [load, reps, rir, duration, distance]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.exercise.measurement, set = widget.set, s = S.of(context);
    final completed = set.status == TrainingSetStatus.completed;
    final weights =
        m == ExerciseMeasurement.weightReps ||
        m == ExerciseMeasurement.assistedReps ||
        m == ExerciseMeasurement.bodyweightReps ||
        m == ExerciseMeasurement.weightedDuration ||
        (m == ExerciseMeasurement.distance &&
            widget.exercise.loadConvention != LoadConvention.none);
    final repetitions =
        m == ExerciseMeasurement.weightReps ||
        m == ExerciseMeasurement.assistedReps ||
        m == ExerciseMeasurement.bodyweightReps;
    final timing =
        m == ExerciseMeasurement.duration ||
        m == ExerciseMeasurement.weightedDuration ||
        m == ExerciseMeasurement.distanceDuration;
    final distanceInput =
        m == ExerciseMeasurement.distance ||
        m == ExerciseMeasurement.distanceDuration;
    final color = Theme.of(context).colorScheme;
    final previous = widget.previous;
    final last = previous == null
        ? '—'
        : repetitions
        ? '${_format(previous.loadKg == null ? null : previous.loadKg! * widget.multiplier)} × ${_format(previous.reps)}'
        : _format(previous.distanceMeters ?? previous.loadKg ?? previous.durationSeconds);
    return Semantics(
      identifier: 'training-set-details-${set.id}',
      child: GestureDetector(
        onLongPress: widget.onDetails,
        child: Column(
          children: [
            TextFieldTapRegion(
              groupId: this,
              child: Container(
                color: completed ? color.primary.withValues(alpha: .12) : null,
                padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 4),
                child: Row(
                children: [
                  SizedBox(
                    width: 32,
                    child: Semantics(
                      identifier: 'training-set-type-${set.id}',
                      child: PopupMenuButton<TrainingSetType>(
                        enabled: widget.enabled,
                        tooltip: s.trainingSetType,
                        onSelected: (type) async {
                          await flush();
                          await widget.onChanged(
                            widget.set.copyWith(type: type),
                          );
                        },
                        itemBuilder: (_) => [
                          for (final type in TrainingSetType.values)
                            PopupMenuItem(
                              value: type,
                              child: Text(switch (type) {
                                TrainingSetType.warmup => s.trainingWarmup,
                                TrainingSetType.working => s.trainingWorking,
                                TrainingSetType.drop => s.trainingDrop,
                                TrainingSetType.failure => s.trainingFailure,
                              }),
                            ),
                        ],
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Text(
                            switch (set.type) {
                              TrainingSetType.warmup => 'W',
                              TrainingSetType.drop => 'D',
                              TrainingSetType.failure => 'F',
                              _ => '${widget.index + 1}',
                            },
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 3,
                    child: Semantics(
                      identifier: 'training-set-previous-${set.id}',
                      child: InkWell(
                        onTap: previous == null || !widget.enabled
                            ? null
                            : () {
                                load.text = _format(
                                  previous.loadKg == null
                                      ? null
                                      : previous.loadKg! * widget.multiplier,
                                );
                                reps.text = _format(previous.reps);
                                rir.text = _format(previous.repsInReserve);
                                duration.text = _format(
                                  previous.durationSeconds,
                                );
                                distance.text = _format(
                                  previous.distanceMeters,
                                );
                                _edited('');
                                flush();
                              },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Text(
                            last,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: color.onSurfaceVariant),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (weights)
                    Expanded(
                      flex: 3,
                      child: _field(
                        load,
                        'load',
                        widget.unit,
                        hint: _format(
                          set.targetLoadKg == null
                              ? null
                              : set.targetLoadKg! * widget.multiplier,
                        ),
                      ),
                    ),
                  if (distanceInput)
                    Expanded(
                      flex: 3,
                      child: _field(distance, 'distance', s.trainingDistance),
                    ),
                  if (repetitions)
                    Expanded(
                      flex: 3,
                      child: _field(
                        reps,
                        'reps',
                        s.trainingReps,
                        hint: set.targetRepsMin == null
                            ? ''
                            : '${set.targetRepsMin}${set.targetRepsMax != set.targetRepsMin ? '–${set.targetRepsMax}' : ''}',
                      ),
                    ),
                  if (timing)
                    Expanded(
                      flex: 3,
                      child: _field(duration, 'duration', s.trainingDuration),
                    ),
                  if (repetitions)
                    Expanded(flex: 2, child: _field(rir, 'rir', 'RIR')),
                  SizedBox(
                    width: 42,
                    child: Semantics(
                      identifier: 'training-set-complete-${set.id}',
                      child: IconButton(
                        tooltip: completed
                            ? s.trainingEdit
                            : s.trainingComplete,
                        onPressed: !widget.enabled
                            ? null
                            : () async {
                                final success = await _commit(toggle: true);
                                if (!success && context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text(s.trainingInvalid)),
                                  );
                                }
                              },
                        icon: Icon(
                          completed
                              ? Icons.check_circle
                              : Icons.radio_button_unchecked,
                          color: completed
                              ? color.primary
                              : color.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            ),
            if (_invalid)
              Text(
                s.trainingInvalid,
                style: TextStyle(color: color.error, fontSize: 12),
              ),
          ],
        ),
      ),
    );
  }

  Widget _field(
    TextEditingController c,
    String name,
    String label, {
    String hint = '',
  }) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 3),
    child: Semantics(
      identifier: 'training-set-$name-${widget.set.id}',
      child: TextField(
        controller: c,
        enabled: widget.enabled,
        focusNode: _focus.putIfAbsent(c, FocusNode.new),
        groupId: this,
        textAlign: TextAlign.center,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        textInputAction: TextInputAction.next,
        style: const TextStyle(fontWeight: FontWeight.w600),
        decoration: InputDecoration(
          semanticCounterText: label,
          hintText: hint,
          isDense: true,
          filled: true,
          contentPadding: const EdgeInsets.symmetric(
            vertical: 12,
            horizontal: 2,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide.none,
          ),
        ),
        onChanged: _edited,
        onEditingComplete: () {
          flush();
          FocusScope.of(context).nextFocus();
        },
        onTapOutside: (_) => flush(),
      ),
    ),
  );

  static String _format(num? v) => v == null
      ? ''
      : v == v.roundToDouble()
      ? v.toInt().toString()
      : v.toStringAsFixed(1);
}

class TrainingSetTableHeader extends StatelessWidget {
  const TrainingSetTableHeader({
    super.key,
    required this.exercise,
    required this.unit,
  });
  final TrainingExercise exercise;
  final String unit;
  @override
  Widget build(BuildContext context) {
    final s = S.of(context), m = exercise.measurement;
    final reps =
        m == ExerciseMeasurement.weightReps ||
        m == ExerciseMeasurement.assistedReps ||
        m == ExerciseMeasurement.bodyweightReps;
    final weights =
        reps ||
        m == ExerciseMeasurement.weightedDuration ||
        (m == ExerciseMeasurement.distance &&
            exercise.loadConvention != LoadConvention.none);
    final distance =
        m == ExerciseMeasurement.distance ||
        m == ExerciseMeasurement.distanceDuration;
    final duration =
        m == ExerciseMeasurement.duration ||
        m == ExerciseMeasurement.weightedDuration ||
        m == ExerciseMeasurement.distanceDuration;
    Widget label(String text) => Text(
      text,
      textAlign: TextAlign.center,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.labelSmall?.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
      child: Row(
        children: [
          SizedBox(width: 32, child: label(s.trainingSetColumn)),
          Expanded(flex: 3, child: label(s.trainingLastTime)),
          if (weights)
            Expanded(
              flex: 3,
              child: label(
                exercise.loadConvention == LoadConvention.assistance
                    ? '−$unit'
                    : exercise.loadConvention == LoadConvention.addedBodyweight
                    ? '+$unit'
                    : unit,
              ),
            ),
          if (distance) Expanded(flex: 3, child: label('m')),
          if (reps) Expanded(flex: 3, child: label(s.trainingReps)),
          if (duration) Expanded(flex: 3, child: label('s')),
          if (reps) Expanded(flex: 2, child: label('RIR')),
          const SizedBox(width: 42),
        ],
      ),
    );
  }
}
