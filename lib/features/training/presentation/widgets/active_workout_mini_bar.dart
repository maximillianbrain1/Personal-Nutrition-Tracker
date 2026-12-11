import 'dart:async';

import 'package:flutter/material.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/features/training/data/training_repository.dart';
import 'package:opennutritracker/features/training/domain/training_models.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Persistent floating banner mounted above bottom navigation whenever an
/// active (`inProgress` or `paused`) workout session exists.
class ActiveWorkoutMiniBar extends StatefulWidget {
  final TrainingRepository repository;
  final void Function(TrainingSession session) onResume;

  const ActiveWorkoutMiniBar({
    super.key,
    required this.repository,
    required this.onResume,
  });

  @override
  State<ActiveWorkoutMiniBar> createState() => _ActiveWorkoutMiniBarState();
}

class _ActiveWorkoutMiniBarState extends State<ActiveWorkoutMiniBar> {
  Timer? _ticker;

  TrainingSession? get _activeSession => widget.repository.sessions
      .where(
        (s) =>
            s.status == TrainingSessionStatus.inProgress ||
            s.status == TrainingSessionStatus.paused,
      )
      .firstOrNull;

  @override
  void initState() {
    super.initState();
    widget.repository.addListener(_onRepositoryChanged);
    _syncTicker();
  }

  void _onRepositoryChanged() {
    if (!mounted) return;
    _syncTicker();
    setState(() {});
  }

  void _syncTicker() {
    _ticker?.cancel();
    _ticker = null;
    if (_activeSession != null) {
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    widget.repository.removeListener(_onRepositoryChanged);
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = _activeSession;
    if (session == null) return const SizedBox.shrink();
    final s = S.of(context);
    final now = DateTime.now();
    final restSeconds = session.restEndsAt?.difference(now).inSeconds ?? 0;
    final elapsedSeconds = session.durationAt(now).round();
    final statusText = session.status == TrainingSessionStatus.paused
        ? 'Paused · ${_fmtClock(elapsedSeconds)}'
        : restSeconds > 0
        ? '${s.trainingRestTimer} ${_fmtClock(restSeconds)}'
        : 'Elapsed ${_fmtClock(elapsedSeconds)} · ${session.completedSets} ${s.trainingSets}';
    final scheme = Theme.of(context).colorScheme;

    return Semantics(
      identifier: 'active-workout-mini-bar',
      child: Material(
        color: scheme.primaryContainer,
        child: InkWell(
          onTap: () => widget.onResume(session),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: Dimens.spacing16,
              vertical: Dimens.spacing8,
            ),
            child: Row(
              children: [
                Icon(
                  restSeconds > 0
                      ? Icons.timer_rounded
                      : Icons.fitness_center_rounded,
                  size: 20,
                  color: scheme.onPrimaryContainer,
                ),
                const SizedBox(width: Dimens.spacing12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        session.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          color: scheme.onPrimaryContainer,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        statusText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: scheme.onPrimaryContainer.withValues(
                            alpha: 0.85,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                FilledButton.tonal(
                  onPressed: () => widget.onResume(session),
                  child: Text(s.trainingResume),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _fmtClock(int totalSeconds) {
    final clamped = totalSeconds < 0 ? 0 : totalSeconds;
    final mins = clamped ~/ 60;
    final secs = (clamped % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }
}
