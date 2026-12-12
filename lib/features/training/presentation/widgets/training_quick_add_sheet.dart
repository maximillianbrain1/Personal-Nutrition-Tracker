import 'package:flutter/material.dart';
import 'package:opennutritracker/core/presentation/widgets/app_card.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/id_generator.dart';
import 'package:opennutritracker/features/training/data/training_repository.dart';
import 'package:opennutritracker/features/training/domain/training_models.dart';
import 'package:opennutritracker/features/training/presentation/training_page.dart';
import 'package:opennutritracker/features/training/presentation/widgets/exercise_catalog.dart';
import 'package:opennutritracker/generated/l10n.dart';

enum ActiveWorkoutResolution { finish, discard, cancel }

/// Prompts the user to finish or discard an existing active workout so a brand
/// new workout can start immediately in place without backing out.
Future<bool> resolveAndCloseActiveWorkout(
  BuildContext context, {
  required TrainingRepository repository,
}) async {
  final active = repository.sessions
      .where(
        (s) =>
            s.status == TrainingSessionStatus.inProgress ||
            s.status == TrainingSessionStatus.paused,
      )
      .firstOrNull;
  if (active == null) return true;

  final s = S.of(context);
  final canFinish = active.completedSets > 0;
  final choice = await showDialog<ActiveWorkoutResolution>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(s.trainingSwitchActiveTitle),
      content: Text(
        '${active.name} (${active.completedSets} ${s.trainingSets})\n\n'
        '${s.trainingSwitchActiveBody}',
      ),
      actions: [
        TextButton(
          onPressed: () =>
              Navigator.of(dialogContext).pop(ActiveWorkoutResolution.cancel),
          child: Text(s.scannerManualEntryCancel),
        ),
        Semantics(
          identifier: 'training-switch-discard',
          child: OutlinedButton(
            onPressed: () => Navigator.of(
              dialogContext,
            ).pop(ActiveWorkoutResolution.discard),
            child: Text(s.trainingDiscardAndStartNew),
          ),
        ),
        if (canFinish)
          Semantics(
            identifier: 'training-switch-finish',
            child: FilledButton(
              onPressed: () => Navigator.of(
                dialogContext,
              ).pop(ActiveWorkoutResolution.finish),
              child: Text(s.trainingFinishAndStartNew),
            ),
          ),
      ],
    ),
  );

  if (choice == null || choice == ActiveWorkoutResolution.cancel) {
    return false;
  }

  final now = DateTime.now();
  if (choice == ActiveWorkoutResolution.finish) {
    await repository.saveSession(
      active.copyWith(
        status: TrainingSessionStatus.completed,
        endedAt: now,
        pausedSeconds:
            active.pausedSeconds +
            (active.pausedAt == null
                ? 0
                : now.difference(active.pausedAt!).inMilliseconds / 1000),
        clearPausedAt: true,
        clearRestEndsAt: true,
      ),
    );
  } else {
    await repository.saveSession(
      active.copyWith(
        status: TrainingSessionStatus.cancelled,
        endedAt: now,
        clearPausedAt: true,
        clearRestEndsAt: true,
      ),
    );
  }
  return true;
}

/// Opens the ergonomic Workout Quick-Action Bottom Sheet.
///
/// Works from:
/// - The global `+` FAB when on the Training tab
/// - The `+ New` button on [TrainingPage]
/// - The `+ New` button directly inside [TrainingSessionScreen] (with
///   [replaceCurrentRoute] = true so the user switches into a new workout
///   without going back!)
/// - The Workout row in [AddItemBottomSheet]
Future<void> showTrainingQuickAddSheet(
  BuildContext context, {
  required TrainingRepository repository,
  bool replaceCurrentRoute = false,
  String? currentSessionId,
  VoidCallback? onOpenFoodSheet,
}) async {
  await repository.ensureLoaded();
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) => TrainingQuickAddSheet(
      hostContext: context,
      repository: repository,
      replaceCurrentRoute: replaceCurrentRoute,
      currentSessionId: currentSessionId,
      onOpenFoodSheet: onOpenFoodSheet,
    ),
  );
}

class TrainingQuickAddSheet extends StatelessWidget {
  final BuildContext hostContext;
  final TrainingRepository repository;
  final bool replaceCurrentRoute;
  final String? currentSessionId;
  final VoidCallback? onOpenFoodSheet;

  const TrainingQuickAddSheet({
    super.key,
    required this.hostContext,
    required this.repository,
    this.replaceCurrentRoute = false,
    this.currentSessionId,
    this.onOpenFoodSheet,
  });

  String _newId() => IdGenerator.getUniqueID();

  TrainingSession? get _activeSession => repository.sessions
      .where(
        (s) =>
            s.status == TrainingSessionStatus.inProgress ||
            s.status == TrainingSessionStatus.paused,
      )
      .firstOrNull;

  Future<void> _openSession(TrainingSession session) async {
    if (!hostContext.mounted) return;
    final route = MaterialPageRoute<void>(
      builder: (_) =>
          TrainingSessionScreen(sessionId: session.id, repository: repository),
    );
    if (replaceCurrentRoute) {
      await Navigator.of(hostContext).pushReplacement(route);
    } else {
      await Navigator.of(hostContext).push(route);
    }
  }

  Future<void> _launchNewSession(
    BuildContext sheetContext, {
    TrainingRoutine? routine,
    bool pickExercises = false,
  }) async {
    final s = S.of(hostContext);
    Navigator.of(sheetContext).pop();
    if (!hostContext.mounted) return;

    List<TrainingExercise>? chosen;
    if (pickExercises) {
      chosen = await showTrainingExercisePicker(
        hostContext,
        repository.exercises,
        multiple: true,
      );
      if (chosen == null || chosen.isEmpty || !hostContext.mounted) return;
    }

    final resolved = await resolveAndCloseActiveWorkout(
      hostContext,
      repository: repository,
    );
    if (!resolved || !hostContext.mounted) return;

    final now = DateTime.now();
    final session = routine != null
        ? TrainingSession.fromRoutine(
            id: _newId(),
            routine: routine,
            startedAt: now,
            newId: _newId,
          )
        : TrainingSession(
            id: _newId(),
            name: s.trainingNewWorkoutName,
            startedAt: now,
            exercises: [
              for (final exercise in chosen ?? const <TrainingExercise>[])
                SessionExercise(
                  id: _newId(),
                  exercise: exercise,
                  sets: List.generate(
                    3,
                    (_) => TrainingSet(
                      id: _newId(),
                      targetRepsMin: 8,
                      targetRepsMax: 12,
                      restSeconds: repository.preferences.defaultRestSeconds,
                    ),
                  ),
                ),
            ],
          );

    await repository.saveSession(session);
    await _openSession(session);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    final scheme = Theme.of(context).colorScheme;
    final active = _activeSession;
    final routines = repository.routines.where((r) => !r.archived).toList();

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            Dimens.spacing16,
            Dimens.spacing16,
            Dimens.spacing16,
            Dimens.spacing24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: scheme.primary,
                      border: Border.all(color: palette.border, width: 1.5),
                    ),
                  ),
                  const SizedBox(width: Dimens.spacing8),
                  Expanded(
                    child: Text(
                      s.trainingNewWorkout.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: s.dialogCloseLabel,
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: Dimens.spacing12),
              if (active != null && active.id != currentSessionId) ...[
                AppCard(
                  color: scheme.primary.withValues(alpha: isDark ? 0.18 : 0.12),
                  padding: const EdgeInsets.all(Dimens.spacing12),
                  child: Row(
                    children: [
                      const Icon(Icons.play_circle_fill_rounded, size: 24),
                      const SizedBox(width: Dimens.spacing12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              active.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w800),
                            ),
                            Text(
                              '${active.completedSets} ${s.trainingSets}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: Dimens.spacing8),
                      Semantics(
                        identifier: 'training-quick-resume',
                        child: FilledButton(
                          onPressed: () {
                            Navigator.of(context).pop();
                            _openSession(active);
                          },
                          child: Text(s.trainingResume),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: Dimens.spacing12),
              ],
              Semantics(
                identifier: 'training-quick-empty-workout',
                child: AppCard(
                  padding: EdgeInsets.zero,
                  onTap: () => _launchNewSession(context),
                  child: ListTile(
                    leading: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: scheme.primary,
                        borderRadius: Dimens.borderRadiusS,
                        border: Border.all(color: palette.border, width: 1.5),
                      ),
                      child: Icon(
                        Icons.bolt_rounded,
                        color: scheme.onPrimary,
                        size: 22,
                      ),
                    ),
                    title: Text(
                      s.trainingEmptyWorkout,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    subtitle: Text(s.trainingEmptyWorkoutSubtitle),
                    trailing: const Icon(Icons.arrow_forward_rounded),
                  ),
                ),
              ),
              const SizedBox(height: Dimens.spacing12),
              Semantics(
                identifier: 'training-quick-pick-exercises',
                child: AppCard(
                  padding: EdgeInsets.zero,
                  onTap: () => _launchNewSession(context, pickExercises: true),
                  child: ListTile(
                    leading: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: palette.surfaceMuted,
                        borderRadius: Dimens.borderRadiusS,
                        border: Border.all(color: palette.border, width: 1.5),
                      ),
                      child: Icon(
                        Icons.checklist_rounded,
                        color: palette.textStrong,
                        size: 22,
                      ),
                    ),
                    title: Text(
                      s.trainingPickExercisesStart,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    subtitle: Text(s.trainingPickExercisesSubtitle),
                    trailing: const Icon(Icons.arrow_forward_rounded),
                  ),
                ),
              ),
              if (routines.isNotEmpty) ...[
                const SizedBox(height: Dimens.spacing16),
                Text(
                  s.trainingQuickFromRoutine.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    letterSpacing: 0.9,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: Dimens.spacing8),
                for (final routine in routines.take(6))
                  Padding(
                    padding: const EdgeInsets.only(bottom: Dimens.spacing8),
                    child: Semantics(
                      identifier: 'training-quick-routine-${routine.id}',
                      child: AppCard(
                        padding: EdgeInsets.zero,
                        onTap: () =>
                            _launchNewSession(context, routine: routine),
                        child: ListTile(
                          dense: true,
                          leading: const Icon(Icons.fitness_center_rounded),
                          title: Text(
                            routine.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleSmall
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                          subtitle: Text(
                            '${routine.exercises.length} ${s.trainingExercises}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: const Icon(Icons.play_arrow_rounded),
                        ),
                      ),
                    ),
                  ),
              ],
              if (!replaceCurrentRoute || onOpenFoodSheet != null) ...[
                const SizedBox(height: Dimens.spacing8),
                const Divider(),
                const SizedBox(height: Dimens.spacing8),
                Wrap(
                  spacing: Dimens.spacing8,
                  runSpacing: Dimens.spacing8,
                  children: [
                    if (!replaceCurrentRoute)
                      Semantics(
                        identifier: 'training-quick-new-routine',
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            Navigator.of(context).pop();
                            if (!hostContext.mounted) return;
                            await openTrainingRoutineEditor(
                              hostContext,
                              repository,
                            );
                          },
                          icon: const Icon(Icons.post_add_rounded, size: 18),
                          label: Text(s.trainingNewRoutine),
                        ),
                      ),
                    if (onOpenFoodSheet != null)
                      Semantics(
                        identifier: 'training-quick-open-food',
                        child: OutlinedButton.icon(
                          onPressed: () {
                            Navigator.of(context).pop();
                            onOpenFoodSheet!();
                          },
                          icon: const Icon(Icons.restaurant_rounded, size: 18),
                          label: Text(s.trainingQuickLogFood),
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
