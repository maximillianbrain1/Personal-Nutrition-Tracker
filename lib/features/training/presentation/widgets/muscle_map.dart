import 'package:auto_size_text/auto_size_text.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:opennutritracker/core/presentation/widgets/app_card.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/features/training/domain/training_analytics.dart';
import 'package:opennutritracker/features/training/domain/training_models.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// A local vector diagram. The same paths drive painting and pointer hits;
/// the muscle buttons expose equivalent keyboard and screen-reader actions.
class TrainingMuscleMap extends StatelessWidget {
  const TrainingMuscleMap({
    super.key,
    required this.sessions,
    this.now,
    this.targetedExercises,
  });

  final List<TrainingSession> sessions;
  final DateTime? now;
  final List<TrainingExercise>? targetedExercises;

  @override
  Widget build(BuildContext context) {
    final strings = S.of(context);
    final clock = now ?? DateTime.now();
    final loads = TrainingAnalytics.muscleLoads(sessions, now: clock);
    final targeted = <MuscleGroup>{
      for (final exercise in targetedExercises ?? <TrainingExercise>[])
        ...exercise.muscles.entries
            .where((entry) => entry.value > 0)
            .map((entry) => entry.key),
    };
    final preview = targetedExercises != null;
    final colors = Theme.of(context).colorScheme;
    final palette = Theme.of(context).brightness == Brightness.dark
        ? AppPalette.dark
        : AppPalette.light;
    void select(MuscleGroup muscle) =>
        _showDetails(context, muscle, loads[muscle], clock, targetedExercises);
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: colors.primary,
                  border: Border.all(color: palette.border, width: 1.5),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: AutoSizeText(
                  preview
                      ? strings.trainingTargetedMuscles
                      : strings.trainingMuscleMap,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                  maxLines: 1,
                  minFontSize: 13,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final back in [false, true])
                  Expanded(
                    child: Column(
                      children: [
                        Text(
                          back ? strings.trainingBack : strings.trainingFront,
                        ),
                        const SizedBox(height: 8),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 180),
                          child: AspectRatio(
                            aspectRatio: 180 / 400,
                            child: LayoutBuilder(
                              builder: (context, constraints) {
                                return Semantics(
                                  identifier: back
                                      ? 'training-muscle-map-back'
                                      : 'training-muscle-map-front',
                                  label: back
                                      ? strings.trainingBack
                                      : strings.trainingFront,
                                  child: GestureDetector(
                                    onTapUp: (details) {
                                      final point = Offset(
                                        details.localPosition.dx /
                                            constraints.maxWidth *
                                            180,
                                        details.localPosition.dy /
                                            constraints.maxHeight *
                                            400,
                                      );
                                      for (final region in _regions(
                                        back,
                                      ).reversed) {
                                        if (region.path.contains(point)) {
                                          select(region.muscle);
                                          break;
                                        }
                                      }
                                    },
                                    child: CustomPaint(
                                      painter: _MusclePainter(
                                        back: back,
                                        loads: loads,
                                        targeted: preview ? targeted : null,
                                        colors: colors,
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
            if (!preview) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 12,
                runSpacing: 6,
                children: [
                  for (var level = 0; level < 3; level++)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _levelIcon(level),
                          size: 15,
                          color: _levelColor(colors, level),
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            _levelLabel(strings, level),
                            style: Theme.of(context).textTheme.labelSmall,
                          ),
                        ),
                      ],
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                strings.trainingRecoveryExplanation,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final muscle in MuscleGroup.values)
                  Semantics(
                    identifier: 'training-muscle-${muscle.name}',
                    child: ActionChip(
                      avatar: Icon(
                        preview
                            ? targeted.contains(muscle)
                                  ? Icons.check_circle_outline
                                  : Icons.circle_outlined
                            : _levelIcon(loads[muscle]?.level ?? 0),
                        size: 16,
                        color: preview
                            ? targeted.contains(muscle)
                                  ? colors.primary
                                  : colors.outline
                            : _levelColor(colors, loads[muscle]?.level ?? 0),
                      ),
                      label: Text(trainingMuscleLabel(strings, muscle)),
                      tooltip: preview
                          ? trainingMuscleLabel(strings, muscle)
                          : '${trainingMuscleLabel(strings, muscle)}: '
                                '${_levelLabel(strings, loads[muscle]?.level ?? 0)}',
                      onPressed: () => select(muscle),
                    ),
                  ),
              ],
            ),
          ],
        ),
    );
  }

  void _showDetails(
    BuildContext context,
    MuscleGroup muscle,
    MuscleLoad? load,
    DateTime clock,
    List<TrainingExercise>? targets,
  ) {
    final strings = S.of(context);
    final palette = Theme.of(context).brightness == Brightness.dark
        ? AppPalette.dark
        : AppPalette.light;
    final targetContributors = targets
        ?.where((exercise) => (exercise.muscles[muscle] ?? 0) > 0)
        .toList();
    final etaHours = load?.estimatedHoursToLowLoad() ?? 0;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.85,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  trainingMuscleLabel(strings, muscle),
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 16),
                if (targetContributors == null) ...[
                  Text(
                    '${strings.trainingWeeklyVolume}: '
                    '${_number(load?.workingSets ?? 0)} '
                    '${strings.trainingWorkingSets}'
                    '${(load?.reps ?? 0) > 0 ? ' (${load!.reps} ${strings.trainingReps})' : ''}',
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '${strings.trainingRecoveryEstimate}: '
                    '${_levelLabel(strings, load?.level ?? 0)}',
                  ),
                  Text(
                    '${strings.trainingLoadPoints}: '
                    '${_number(load?.recentLoad ?? 0)}',
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${strings.trainingRecoveryEta}: '
                    '${etaHours <= 0 ? strings.trainingRecoveredNow : '~${_number(etaHours)} ${strings.wellnessHours}'}',
                  ),
                  const SizedBox(height: 8),
                  Text(
                    load?.lastTrainedAt == null
                        ? strings.trainingNoRecentTraining
                        : '${strings.trainingLastTrained}: '
                              '${_number(clock.difference(load!.lastTrainedAt!).inMinutes.clamp(0, 10000000) / 60)} '
                              '${strings.trainingHoursAgo}',
                  ),
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(Dimens.spacing12),
                    decoration: BoxDecoration(
                      color: palette.surfaceMuted,
                      borderRadius: Dimens.borderRadiusS,
                      border: Border.all(color: palette.border, width: 1.5),
                    ),
                    child: Text(
                      'Load = Σ (activation × effort × 0.5^(Δt / 48h)) = ${_number(load?.recentLoad ?? 0)}\n'
                      'effort = clamp(1 − 0.1×RIR, 0.5, 1.0) or RPE÷10\n'
                      'ETA (< 2.0 pts) = 48h × log₂(Load ÷ 2.0)',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontFamily: 'monospace',
                        color: palette.textStrong,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    strings.trainingRecoveryExplanation,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
                const SizedBox(height: 20),
                Text(
                  strings.trainingContributingExercises,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                if (targetContributors != null)
                  for (final exercise in targetContributors)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Text(exercise.name),
                    )
                else
                  for (final contribution
                      in load?.contributions ?? <MuscleContribution>[])
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(Dimens.spacing12),
                      decoration: BoxDecoration(
                        color: palette.surface,
                        borderRadius: Dimens.borderRadiusS,
                        border: Border.all(color: palette.border, width: 1.5),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${contribution.exerciseName} · '
                            '${_number(contribution.sets)} '
                            '${strings.trainingWorkingSets}',
                            style: Theme.of(context).textTheme.titleSmall
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${contribution.sessionName.isEmpty ? '' : '${contribution.sessionName} · '}'
                            '${DateFormat.MMMd().add_Hm().format(contribution.lastTrainedAt.toLocal())} · '
                            '${(contribution.coefficient * 100).round()}% activation'
                            '${contribution.tonnageKg > 0 ? ' · ${_number(contribution.tonnageKg)} kg vol' : ''}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          if (contribution.setSummaries.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                for (final pill in contribution.setSummaries)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: palette.surfaceMuted,
                                      borderRadius: Dimens.borderRadiusS,
                                      border: Border.all(
                                        color: palette.border,
                                        width: 1,
                                      ),
                                    ),
                                    child: Text(
                                      pill,
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelSmall
                                          ?.copyWith(color: palette.textStrong),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String _number(num value) => value.toStringAsFixed(value % 1 == 0 ? 0 : 1);

String trainingMuscleLabel(S strings, MuscleGroup muscle) => switch (muscle) {
  MuscleGroup.chest => strings.trainingMuscleChest,
  MuscleGroup.shoulders => strings.trainingMuscleShoulders,
  MuscleGroup.triceps => strings.trainingMuscleTriceps,
  MuscleGroup.biceps => strings.trainingMuscleBiceps,
  MuscleGroup.forearms => strings.trainingMuscleForearms,
  MuscleGroup.abs => strings.trainingMuscleAbs,
  MuscleGroup.upperBack => strings.trainingMuscleUpperBack,
  MuscleGroup.lats => strings.trainingMuscleLats,
  MuscleGroup.lowerBack => strings.trainingMuscleLowerBack,
  MuscleGroup.glutes => strings.trainingMuscleGlutes,
  MuscleGroup.quadriceps => strings.trainingMuscleQuadriceps,
  MuscleGroup.hamstrings => strings.trainingMuscleHamstrings,
  MuscleGroup.calves => strings.trainingMuscleCalves,
  MuscleGroup.adductors => strings.trainingMuscleAdductors,
  MuscleGroup.neck => strings.trainingMuscleNeck,
};

String _levelLabel(S strings, int level) => switch (level) {
  2 => strings.trainingHighLoad,
  1 => strings.trainingRecentLoad,
  _ => strings.trainingLowLoad,
};

IconData _levelIcon(int level) => switch (level) {
  2 => Icons.keyboard_double_arrow_up,
  1 => Icons.remove,
  _ => Icons.circle_outlined,
};

Color _levelColor(ColorScheme colors, int level) => switch (level) {
  2 => colors.error,
  1 => colors.tertiary,
  _ => colors.outline,
};

class _MuscleRegion {
  const _MuscleRegion(this.muscle, this.path);
  final MuscleGroup muscle;
  final Path path;
}

Path _polygon(List<Offset> points) => Path()..addPolygon(points, true);

Path _oval(double x, double y, double width, double height) =>
    Path()..addOval(Rect.fromLTWH(x, y, width, height));

List<_MuscleRegion> _regions(bool back) {
  final result = <_MuscleRegion>[];
  void pair(MuscleGroup muscle, List<Offset> points) {
    result.add(_MuscleRegion(muscle, _polygon(points)));
    result.add(
      _MuscleRegion(
        muscle,
        _polygon(points.map((p) => Offset(180 - p.dx, p.dy)).toList()),
      ),
    );
  }

  pair(MuscleGroup.shoulders, const [
    Offset(58, 64),
    Offset(72, 66),
    Offset(63, 91),
    Offset(45, 98),
    Offset(43, 84),
    Offset(48, 71),
  ]);
  pair(MuscleGroup.forearms, const [
    Offset(34, 139),
    Offset(47, 143),
    Offset(38, 178),
    Offset(29, 196),
    Offset(22, 191),
    Offset(27, 162),
  ]);
  if (back) {
    result.add(
      _MuscleRegion(
        MuscleGroup.upperBack,
        _polygon(const [
          Offset(80, 53),
          Offset(100, 53),
          Offset(105, 65),
          Offset(118, 74),
          Offset(108, 110),
          Offset(90, 124),
          Offset(72, 110),
          Offset(62, 74),
          Offset(75, 65),
        ]),
      ),
    );
    pair(MuscleGroup.lats, const [
      Offset(64, 95),
      Offset(72, 115),
      Offset(88, 129),
      Offset(83, 161),
      Offset(67, 151),
      Offset(61, 126),
    ]);
    pair(MuscleGroup.triceps, const [
      Offset(45, 100),
      Offset(60, 95),
      Offset(54, 125),
      Offset(47, 139),
      Offset(35, 135),
      Offset(39, 117),
    ]);
    result.add(
      _MuscleRegion(
        MuscleGroup.lowerBack,
        _polygon(const [
          Offset(88, 128),
          Offset(92, 128),
          Offset(96, 160),
          Offset(109, 176),
          Offset(90, 187),
          Offset(71, 176),
          Offset(84, 160),
        ]),
      ),
    );
    pair(MuscleGroup.glutes, const [
      Offset(69, 178),
      Offset(87, 187),
      Offset(87, 218),
      Offset(74, 225),
      Offset(58, 217),
      Offset(59, 194),
    ]);
    pair(MuscleGroup.hamstrings, const [
      Offset(59, 225),
      Offset(75, 232),
      Offset(86, 224),
      Offset(82, 260),
      Offset(74, 290),
      Offset(58, 286),
      Offset(55, 254),
    ]);
  } else {
    pair(MuscleGroup.chest, const [
      Offset(73, 70),
      Offset(87, 74),
      Offset(87, 110),
      Offset(74, 114),
      Offset(61, 104),
      Offset(64, 86),
    ]);
    pair(MuscleGroup.biceps, const [
      Offset(46, 102),
      Offset(59, 98),
      Offset(55, 121),
      Offset(46, 138),
      Offset(35, 135),
      Offset(40, 116),
    ]);
    result.add(
      _MuscleRegion(
        MuscleGroup.abs,
        _polygon(const [
          Offset(75, 119),
          Offset(105, 119),
          Offset(110, 143),
          Offset(105, 168),
          Offset(90, 182),
          Offset(75, 168),
          Offset(70, 143),
        ]),
      ),
    );
    pair(MuscleGroup.quadriceps, const [
      Offset(62, 196),
      Offset(87, 205),
      Offset(84, 249),
      Offset(76, 285),
      Offset(60, 286),
      Offset(55, 255),
      Offset(56, 221),
    ]);
  }
  pair(MuscleGroup.calves, const [
    Offset(60, 303),
    Offset(75, 303),
    Offset(77, 326),
    Offset(70, 350),
    Offset(69, 372),
    Offset(59, 372),
    Offset(55, 333),
  ]);
  return result;
}

Path _bodyOutline() => Path()
  ..moveTo(79, 49)
  ..lineTo(78, 59)
  ..quadraticBezierTo(57, 60, 46, 69)
  ..quadraticBezierTo(34, 79, 36, 101)
  ..lineTo(27, 141)
  ..lineTo(16, 187)
  ..lineTo(14, 207)
  ..quadraticBezierTo(20, 220, 28, 207)
  ..lineTo(37, 186)
  ..lineTo(51, 147)
  ..lineTo(60, 117)
  ..lineTo(63, 151)
  ..lineTo(57, 181)
  ..quadraticBezierTo(48, 203, 49, 238)
  ..lineTo(53, 284)
  ..lineTo(51, 305)
  ..lineTo(51, 337)
  ..lineTo(56, 375)
  ..lineTo(50, 388)
  ..quadraticBezierTo(48, 397, 64, 395)
  ..lineTo(74, 392)
  ..lineTo(75, 373)
  ..lineTo(80, 340)
  ..lineTo(81, 302)
  ..lineTo(85, 278)
  ..lineTo(90, 237)
  ..lineTo(95, 278)
  ..lineTo(99, 302)
  ..lineTo(100, 340)
  ..lineTo(105, 373)
  ..lineTo(106, 392)
  ..lineTo(116, 395)
  ..quadraticBezierTo(132, 397, 130, 388)
  ..lineTo(124, 375)
  ..lineTo(129, 337)
  ..lineTo(129, 305)
  ..lineTo(127, 284)
  ..lineTo(131, 238)
  ..quadraticBezierTo(132, 203, 123, 181)
  ..lineTo(117, 151)
  ..lineTo(120, 117)
  ..lineTo(129, 147)
  ..lineTo(143, 186)
  ..lineTo(152, 207)
  ..quadraticBezierTo(160, 220, 166, 207)
  ..lineTo(164, 187)
  ..lineTo(153, 141)
  ..lineTo(144, 101)
  ..quadraticBezierTo(146, 79, 134, 69)
  ..quadraticBezierTo(123, 60, 102, 59)
  ..lineTo(101, 49)
  ..close();

class _MusclePainter extends CustomPainter {
  const _MusclePainter({
    required this.back,
    required this.loads,
    required this.targeted,
    required this.colors,
  });
  final bool back;
  final Map<MuscleGroup, MuscleLoad> loads;
  final Set<MuscleGroup>? targeted;
  final ColorScheme colors;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 180, size.height / 400);
    final base = Paint()..color = colors.surfaceContainerHighest;
    final border = Paint()
      ..color = colors.onSurface
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    canvas.drawPath(_bodyOutline(), base);
    canvas.drawPath(_bodyOutline(), border);
    canvas.drawPath(_oval(71, 6, 38, 45), base);
    canvas.drawPath(_oval(71, 6, 38, 45), border);
    for (final region in _regions(back)) {
      final level = loads[region.muscle]?.level ?? 0;
      final color = targeted == null
          ? (loads[region.muscle]?.recentLoad ?? 0) > 0
                ? _levelColor(
                    colors,
                    level,
                  ).withValues(alpha: level == 0 ? .30 : .75)
                : colors.surfaceContainerHighest
          : targeted!.contains(region.muscle)
          ? colors.primary.withValues(alpha: .75)
          : colors.surfaceContainerHighest;
      canvas.drawPath(region.path, Paint()..color = color);
      canvas.drawPath(region.path, border);
      // High load is also hatched, so the diagram does not rely on hue alone.
      if (targeted == null && level == 2) {
        canvas.save();
        canvas.clipPath(region.path);
        final hatch = Paint()
          ..color = colors.onError.withValues(alpha: .55)
          ..strokeWidth = 1;
        for (var y = 0.0; y < 440; y += 8) {
          canvas.drawLine(Offset(0, y), Offset(180, y - 60), hatch);
        }
        canvas.restore();
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MusclePainter oldDelegate) {
    if (back != oldDelegate.back || colors != oldDelegate.colors) return true;
    if (!setEquals(targeted, oldDelegate.targeted)) return true;
    if (loads.length != oldDelegate.loads.length) return true;
    for (final entry in loads.entries) {
      final prev = oldDelegate.loads[entry.key];
      if (prev == null ||
          prev.level != entry.value.level ||
          (prev.recentLoad > 0) != (entry.value.recentLoad > 0)) {
        return true;
      }
    }
    return false;
  }
}
