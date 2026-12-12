import 'package:auto_size_text/auto_size_text.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/app_card.dart';
import 'package:opennutritracker/core/presentation/widgets/section_group.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/calc/body_health_calc.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/body_tracking/tracking_repository.dart';
import 'package:opennutritracker/features/body_tracking/tracking_screen.dart';
import 'package:opennutritracker/features/training/data/training_repository.dart';
import 'package:opennutritracker/features/training/domain/training_analytics.dart';
import 'package:opennutritracker/features/training/domain/training_models.dart';
import 'package:opennutritracker/features/training/presentation/widgets/muscle_map.dart';
import 'package:opennutritracker/generated/l10n.dart';

String _fmtNum(num? n) => n == null
    ? '—'
    : n == n.roundToDouble()
    ? n.toInt().toString()
    : n.toStringAsFixed(1);

/// Reusable Neo-Brutalist Body Composition & General Health Biometrics panel.
///
/// Combines [UserEntity] profile measurements with optional tape & body-fat
/// records from [TrackingRepository], exposing both live ratios and a 1-tap
/// formula breakdown sheet showing every substituted equation.
class BodyHealthMetricsCard extends StatelessWidget {
  final UserEntity? injectedUser;
  final TrackingRepository? injectedTracking;

  const BodyHealthMetricsCard({
    super.key,
    this.injectedUser,
    this.injectedTracking,
  });

  double? _latestMeasurement(TrackingRepository? repo, String name) {
    if (repo == null) return null;
    final matches = repo.records
        .where((r) => r.isMeasurement && r.name == name)
        .toList();
    if (matches.isEmpty) return null;
    matches.sort((a, b) => b.date.compareTo(a.date));
    return name == 'bodyFat'
        ? matches.first.value
        : matches.first.canonicalValue;
  }

  Future<UserEntity?> _resolveUser() async {
    if (injectedUser != null) return injectedUser;
    if (!locator.isRegistered<GetUserUsecase>()) return null;
    try {
      return await locator<GetUserUsecase>().getUserData();
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final tracking =
        injectedTracking ??
        (locator.isRegistered<TrackingRepository>()
            ? locator<TrackingRepository>()
            : null);

    Widget buildWithUser(UserEntity? user) {
      if (user == null) return const SizedBox.shrink();
      final s = S.of(context);
      final isDark = Theme.of(context).brightness == Brightness.dark;
      final palette = isDark ? AppPalette.dark : AppPalette.light;
      final snap = BodyHealthCalc.compute(
        user,
        bodyFatPct: _latestMeasurement(tracking, 'bodyFat'),
        waistCm: _latestMeasurement(tracking, 'waist'),
        hipsCm: _latestMeasurement(tracking, 'hips'),
      );

      final whtrStatus = switch (snap.waistToHeightBand) {
        WaistToHeightBand.lean => 'Lean (<0.40)',
        WaistToHeightBand.optimal => 'Optimal (<0.50)',
        WaistToHeightBand.elevated => 'Elevated (0.50–0.59)',
        WaistToHeightBand.high => 'High (≥0.60)',
        null => s.trainingLogBodyMeasurements,
      };
      final whrStatus = switch (snap.waistToHipBand) {
        WaistToHipBand.lowRisk => 'Low risk',
        WaistToHipBand.moderateRisk => 'Moderate',
        WaistToHipBand.highRisk => 'Elevated',
        null => s.trainingLogBodyMeasurements,
      };

      return AppCard(
        padding: const EdgeInsets.all(Dimens.spacing16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primary,
                    border: Border.all(color: palette.border, width: 1.5),
                  ),
                ),
                const SizedBox(width: Dimens.spacing8),
                Expanded(
                  child: AutoSizeText(
                    s.trainingBodyMetricsTitle,
                    maxLines: 1,
                    minFontSize: 13,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: Dimens.spacing12),
            LayoutBuilder(
              builder: (context, constraints) {
                final twoCols = constraints.maxWidth >= 300;
                final tileWidth = twoCols
                    ? (constraints.maxWidth - Dimens.spacing8) / 2
                    : constraints.maxWidth;
                final cells = <(String, String, String)>[
                  (
                    s.trainingBmrLabel,
                    '${snap.bmrKcal.round()} kcal',
                    'Mifflin-St Jeor · TDEE ${snap.tdeeKcal.round()} kcal',
                  ),
                  (
                    s.trainingLeanMassLabel,
                    '${snap.effectiveLeanMassKg.toStringAsFixed(1)} kg',
                    snap.usesMeasuredBodyFat
                        ? 'BF ${snap.bodyFatPct!.toStringAsFixed(1)}% · Fat ${snap.fatMassKg!.toStringAsFixed(1)} kg'
                        : 'Boer 1984 est. (log BF% to refine)',
                  ),
                  (
                    s.trainingFfmiLabel,
                    snap.normalizedFfmi == null
                        ? '—'
                        : snap.normalizedFfmi!.toStringAsFixed(1),
                    'Raw FFMI ${(snap.ffmi ?? 0).toStringAsFixed(1)} kg/m²',
                  ),
                  (
                    s.trainingPonderalLabel,
                    '${snap.ponderalIndex.toStringAsFixed(1)} kg/m³',
                    'BMI ${snap.bmi.toStringAsFixed(1)} · ${snap.healthyWeightRange.minKg.round()}–${snap.healthyWeightRange.maxKg.round()} kg WHO',
                  ),
                  (
                    s.trainingWhtrLabel,
                    snap.waistToHeightRatio == null
                        ? '—'
                        : snap.waistToHeightRatio!.toStringAsFixed(2),
                    whtrStatus,
                  ),
                  (
                    s.trainingWhrLabel,
                    snap.waistToHipRatio == null
                        ? '—'
                        : snap.waistToHipRatio!.toStringAsFixed(2),
                    whrStatus,
                  ),
                  (
                    s.trainingEnergyCompLabel,
                    '${(snap.workoutCompensationMultiplier * 100).round()}% net',
                    '${snap.workoutCompensationPct.round()}% compensated (Careau DLW)',
                  ),
                  (
                    s.proteinLabel,
                    '${snap.proteinTrainingMinG.round()}–${snap.proteinTrainingMaxG.round()} g',
                    '1.6–2.2 g/kg hypertrophy band',
                  ),
                ];

                return Wrap(
                  spacing: Dimens.spacing8,
                  runSpacing: Dimens.spacing8,
                  children: [
                    for (final cell in cells)
                      SizedBox(
                        width: tileWidth,
                        child: _BrutalistMetricTile(
                          label: cell.$1,
                          value: cell.$2,
                          sublabel: cell.$3,
                          palette: palette,
                        ),
                      ),
                  ],
                );
              },
            ),
            const SizedBox(height: Dimens.spacing12),
            Wrap(
              spacing: Dimens.spacing8,
              runSpacing: Dimens.spacing8,
              children: [
                Semantics(
                  identifier: 'progress-body-formulas-btn',
                  child: OutlinedButton.icon(
                    onPressed: () =>
                        _showBodyFormulasSheet(context, user, snap, palette),
                    icon: const Icon(Icons.functions_rounded, size: 18),
                    label: Text(s.trainingHowCalculated),
                  ),
                ),
                if (tracking != null)
                  Semantics(
                    identifier: 'progress-log-measurements-btn',
                    child: OutlinedButton.icon(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => TrackingScreen(
                            repository: tracking,
                            measurements: true,
                          ),
                        ),
                      ),
                      icon: const Icon(Icons.straighten_rounded, size: 18),
                      label: Text(s.trainingLogBodyMeasurements),
                    ),
                  ),
              ],
            ),
          ],
        ),
      );
    }

    final content = FutureBuilder<UserEntity?>(
      future: _resolveUser(),
      builder: (context, snapshot) => buildWithUser(snapshot.data),
    );

    if (tracking == null) return content;
    return ListenableBuilder(listenable: tracking, builder: (_, _) => content);
  }

  void _showBodyFormulasSheet(
    BuildContext context,
    UserEntity user,
    BodyHealthSnapshot snap,
    AppPalette palette,
  ) {
    final s = S.of(context);
    final breakdowns = BodyHealthCalc.formulaBreakdowns(user, snap);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.85,
          ),
          child: ListView(
            padding: const EdgeInsets.all(Dimens.spacing20),
            children: [
              Text(
                s.trainingHowCalculated.toUpperCase(),
                style: Theme.of(
                  sheetContext,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: Dimens.spacing12),
              for (final item in breakdowns)
                Padding(
                  padding: const EdgeInsets.only(bottom: Dimens.spacing12),
                  child: Container(
                    padding: const EdgeInsets.all(Dimens.spacing12),
                    decoration: BoxDecoration(
                      color: palette.surface,
                      borderRadius: Dimens.borderRadiusM,
                      border: Border.all(
                        color: palette.border,
                        width: Dimens.hairline,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.$1,
                          style: Theme.of(sheetContext).textTheme.titleSmall
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 6),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(Dimens.spacing8),
                          decoration: BoxDecoration(
                            color: palette.surfaceMuted,
                            borderRadius: Dimens.borderRadiusS,
                            border: Border.all(color: palette.border, width: 1),
                          ),
                          child: Text(
                            item.$2,
                            style: Theme.of(sheetContext).textTheme.bodySmall
                                ?.copyWith(
                                  fontFamily: 'monospace',
                                  color: palette.textStrong,
                                ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          item.$3,
                          style: Theme.of(sheetContext).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Full Neo-Brutalist Progress & Body Biometrics view inside [TrainingPage].
class TrainingProgressDashboard extends StatelessWidget {
  final TrainingRepository repository;
  final ValueChanged<TrainingSession> onOpenSession;
  final UserEntity? injectedUser;
  final TrackingRepository? injectedTracking;
  final DateTime? now;

  const TrainingProgressDashboard({
    super.key,
    required this.repository,
    required this.onOpenSession,
    this.injectedUser,
    this.injectedTracking,
    this.now,
  });

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final clock = now ?? DateTime.now();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    final lb = repository.preferences.weightUnit == TrainingWeightUnit.lb;
    final unit = lb ? 'lb' : 'kg';
    final mult = lb ? 2.2046226218 : 1.0;

    final records = TrainingAnalytics.records(repository.sessions);
    final workload = TrainingAnalytics.workloadSummary(
      repository.sessions,
      now: clock,
      useLbForPills: lb,
    );
    final previousByEx = TrainingAnalytics.previousExercises(
      repository.sessions,
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        TrainingMuscleMap(sessions: repository.sessions, now: clock),
        const SizedBox(height: Dimens.spacing16),
        BodyHealthMetricsCard(
          injectedUser: injectedUser,
          injectedTracking: injectedTracking,
        ),
        const SizedBox(height: Dimens.spacing16),
        _WorkloadAndSymmetryCard(
          workload: workload,
          unit: unit,
          mult: mult,
          palette: palette,
        ),
        if (workload.recentSessions.isNotEmpty) ...[
          const SizedBox(height: Dimens.spacing20),
          SectionHeader(label: s.trainingRecentBreakdown, palette: palette),
          const SizedBox(height: Dimens.spacing8),
          for (final sessionBreakdown in workload.recentSessions)
            Padding(
              padding: const EdgeInsets.only(bottom: Dimens.spacing12),
              child: _SessionBreakdownCard(
                breakdown: sessionBreakdown,
                unit: unit,
                mult: mult,
                palette: palette,
                onTap: () {
                  final match = repository.sessions
                      .where((item) => item.id == sessionBreakdown.sessionId)
                      .firstOrNull;
                  if (match != null) onOpenSession(match);
                },
              ),
            ),
        ],
        const SizedBox(height: Dimens.spacing20),
        SectionHeader(label: s.trainingRecords, palette: palette),
        const SizedBox(height: Dimens.spacing8),
        if (records.isEmpty)
          AppCard(
            padding: const EdgeInsets.all(Dimens.spacing16),
            child: Text(s.trainingEmpty),
          ),
        for (final record in records.values)
          Padding(
            padding: const EdgeInsets.only(bottom: Dimens.spacing12),
            child: _RecordCard(
              record: record,
              lastExercise: previousByEx[record.exerciseId],
              allSessions: repository.sessions,
              unit: unit,
              mult: mult,
              palette: palette,
              injectedUser: injectedUser,
            ),
          ),
      ],
    );
  }
}

class _WorkloadAndSymmetryCard extends StatelessWidget {
  final TrainingWorkloadSummary workload;
  final String unit;
  final double mult;
  final AppPalette palette;

  const _WorkloadAndSymmetryCard({
    required this.workload,
    required this.unit,
    required this.mult,
    required this.palette,
  });

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final acwr = workload.acwr;
    final acwrStatus = acwr == null
        ? 'No 28d baseline'
        : acwr < 0.80
        ? 'Deload / low (<0.8)'
        : acwr <= 1.30
        ? 'Sweet spot (0.8–1.3)'
        : acwr <= 1.50
        ? 'High ramp (1.3–1.5)'
        : 'Spike (>1.5)';

    return AppCard(
      padding: const EdgeInsets.all(Dimens.spacing16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: palette.carbsColor,
                  border: Border.all(color: palette.border, width: 1.5),
                ),
              ),
              const SizedBox(width: Dimens.spacing8),
              Expanded(
                child: AutoSizeText(
                  s.trainingWorkloadSummary,
                  maxLines: 1,
                  minFontSize: 13,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: Dimens.spacing12),
          LayoutBuilder(
            builder: (context, constraints) {
              final twoCols = constraints.maxWidth >= 300;
              final tileW = twoCols
                  ? (constraints.maxWidth - Dimens.spacing8) / 2
                  : constraints.maxWidth;
              return Wrap(
                spacing: Dimens.spacing8,
                runSpacing: Dimens.spacing8,
                children: [
                  SizedBox(
                    width: tileW,
                    child: _BrutalistMetricTile(
                      label: '${s.trainingWeeklyVolume} (7d)',
                      value: '${_fmtNum(workload.tonnage7dKg * mult)} $unit',
                      sublabel:
                          '${workload.sessions7d} sessions · ${workload.totalReps7d} ${s.trainingReps}',
                      palette: palette,
                    ),
                  ),
                  SizedBox(
                    width: tileW,
                    child: _BrutalistMetricTile(
                      label: s.trainingHardSets,
                      value:
                          '${workload.hardSets7d} / ${workload.workingSets7d}',
                      sublabel: 'RIR ≤ 3, RPE ≥ 7, drop/failure',
                      palette: palette,
                    ),
                  ),
                  SizedBox(
                    width: tileW,
                    child: _BrutalistMetricTile(
                      label: s.trainingWorkDensity,
                      value: workload.workDensity7dKgPerMin == null
                          ? '—'
                          : '${_fmtNum(workload.workDensity7dKgPerMin! * mult)} $unit/min',
                      sublabel:
                          '${_fmtNum(workload.duration7dMinutes)} min active (7d)',
                      palette: palette,
                    ),
                  ),
                  SizedBox(
                    width: tileW,
                    child: _BrutalistMetricTile(
                      label: s.trainingAcwrLabel,
                      value: acwr == null ? '—' : acwr.toStringAsFixed(2),
                      sublabel: acwrStatus,
                      palette: palette,
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: Dimens.spacing16),
          Text(
            s.trainingMuscleSymmetry.toUpperCase(),
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.w800,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: Dimens.spacing8),
          _SymmetrySplitBar(
            title: s.trainingPushPullRatio,
            leftLabel: 'Push ${_fmtNum(workload.pushSets7d)}',
            rightLabel: 'Pull ${_fmtNum(workload.pullSets7d)}',
            leftValue: workload.pushSets7d,
            rightValue: workload.pullSets7d,
            leftColor: palette.accent,
            rightColor: palette.proteinColor,
            palette: palette,
          ),
          const SizedBox(height: Dimens.spacing8),
          _SymmetrySplitBar(
            title: s.trainingUpperLowerRatio,
            leftLabel: 'Upper ${_fmtNum(workload.upperSets7d)}',
            rightLabel: 'Lower ${_fmtNum(workload.lowerSets7d)}',
            leftValue: workload.upperSets7d,
            rightValue: workload.lowerSets7d,
            leftColor: palette.carbsColor,
            rightColor: palette.fatColor,
            palette: palette,
          ),
          const SizedBox(height: Dimens.spacing8),
          _SymmetrySplitBar(
            title: 'Anterior : Posterior',
            leftLabel: 'Front ${_fmtNum(workload.anteriorSets7d)}',
            rightLabel: 'Posterior ${_fmtNum(workload.posteriorSets7d)}',
            leftValue: workload.anteriorSets7d,
            rightValue: workload.posteriorSets7d,
            leftColor: palette.proteinColor,
            rightColor: palette.carbsColor,
            palette: palette,
          ),
          const SizedBox(height: Dimens.spacing12),
          Semantics(
            identifier: 'progress-training-formulas-btn',
            child: OutlinedButton.icon(
              onPressed: () => _showTrainingFormulasSheet(context, palette),
              icon: const Icon(Icons.calculate_outlined, size: 18),
              label: Text(s.trainingHowCalculated),
            ),
          ),
        ],
      ),
    );
  }

  void _showTrainingFormulasSheet(BuildContext context, AppPalette palette) {
    final s = S.of(context);
    final specs = <(String, String, String)>[
      (
        'Muscle Fatigue & 48h Half-Life Recovery',
        'Load(m) = Σ [ c_m × effort(s) × 0.5^(Δt_hours / 48) ]\n'
            'effort(s) = clamp(1 − 0.1 × RIR, 0.5, 1.0)  [or RPE ÷ 10]\n'
            'Recovery ETA = 48 × log₂(Load(m) ÷ 2.0)',
        'Warm-ups, skipped sets, and cancelled workouts are excluded. Primary movers carry c_m = 1.0; synergists carry fractional weights (e.g. 0.5).',
      ),
      (
        'Acute:Chronic Workload Ratio (ACWR)',
        'Acute (7d)  = ${_fmtNum(workload.acuteLoad7d)} effort-sets\n'
            'Chronic/wk  = 28d total ÷ 4 = ${_fmtNum(workload.chronicWeeklyLoad28d)} effort-sets\n'
            'ACWR        = ${workload.acwr?.toStringAsFixed(2) ?? '—'}',
        'Compares your last 7 days of effort-weighted sets against your 4-week rolling weekly baseline (0.80–1.30 progressive zone).',
      ),
      (
        'Tonnage, Work Density & Hard Sets',
        'Tonnage = Σ (load × reps × side_multiplier)\n'
            'Density = Tonnage ÷ Active_Session_Minutes\n'
            'Hard Set = working set with RIR ≤ 3, RPE ≥ 7, drop, or failure',
        'Per-dumbbell exercises recorded for both sides count 2× load; assisted pull-up/dip counterweight is excluded from lifted tonnage.',
      ),
      (
        '1-Rep-Max Multi-Formula Suite & Relative Strength',
        'Epley (1985)    = w × (1 + reps ÷ 30)\n'
            'Brzycki (1993)  = w × 36 ÷ (37 − reps)\n'
            'Lombardi (1989) = w × reps^0.10\n'
            'Relative Str.   = e1RM ÷ Body_Weight_kg',
        'Evaluated on completed non-warmup total-load sets of ≤ 10–12 reps.',
      ),
    ];

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.85,
          ),
          child: ListView(
            padding: const EdgeInsets.all(Dimens.spacing20),
            children: [
              Text(
                s.trainingHowCalculated.toUpperCase(),
                style: Theme.of(
                  sheetContext,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: Dimens.spacing12),
              for (final spec in specs)
                Padding(
                  padding: const EdgeInsets.only(bottom: Dimens.spacing12),
                  child: Container(
                    padding: const EdgeInsets.all(Dimens.spacing12),
                    decoration: BoxDecoration(
                      color: palette.surface,
                      borderRadius: Dimens.borderRadiusM,
                      border: Border.all(
                        color: palette.border,
                        width: Dimens.hairline,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          spec.$1,
                          style: Theme.of(sheetContext).textTheme.titleSmall
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 6),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(Dimens.spacing8),
                          decoration: BoxDecoration(
                            color: palette.surfaceMuted,
                            borderRadius: Dimens.borderRadiusS,
                            border: Border.all(color: palette.border, width: 1),
                          ),
                          child: Text(
                            spec.$2,
                            style: Theme.of(sheetContext).textTheme.bodySmall
                                ?.copyWith(
                                  fontFamily: 'monospace',
                                  color: palette.textStrong,
                                ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          spec.$3,
                          style: Theme.of(sheetContext).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SessionBreakdownCard extends StatelessWidget {
  final PerformedSessionBreakdown breakdown;
  final String unit;
  final double mult;
  final AppPalette palette;
  final VoidCallback onTap;

  const _SessionBreakdownCard({
    required this.breakdown,
    required this.unit,
    required this.mult,
    required this.palette,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final dateStr = DateFormat.yMMMd().add_Hm().format(
      breakdown.startedAt.toLocal(),
    );
    final metaParts = <String>[
      dateStr,
      '${breakdown.workingSets} ${s.trainingSets}',
      if (breakdown.tonnageKg > 0)
        '${_fmtNum(breakdown.tonnageKg * mult)} $unit',
      if (breakdown.durationMinutes >= 1)
        '${_fmtNum(breakdown.durationMinutes)} min',
      if (breakdown.densityKgPerMin != null)
        '${_fmtNum(breakdown.densityKgPerMin! * mult)} $unit/min',
    ];

    return AppCard(
      padding: const EdgeInsets.all(Dimens.spacing16),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  breakdown.sessionName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const Icon(Icons.open_in_new_rounded, size: 18),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            metaParts.join(' · '),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: Dimens.spacing12),
          for (final ex in breakdown.exercises) ...[
            Text(
              '${ex.exerciseName} (${ex.workingSets} ${s.trainingSets}'
              '${ex.hardSets > 0 ? ', ${ex.hardSets} hard' : ''})',
              style: Theme.of(
                context,
              ).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            if (ex.setPills.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final pill in ex.setPills)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: palette.surfaceMuted,
                          borderRadius: Dimens.borderRadiusS,
                          border: Border.all(color: palette.border, width: 1.2),
                        ),
                        child: Text(
                          pill,
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(color: palette.textStrong),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _RecordCard extends StatelessWidget {
  final ExerciseRecord record;
  final SessionExercise? lastExercise;
  final List<TrainingSession> allSessions;
  final String unit;
  final double mult;
  final AppPalette palette;
  final UserEntity? injectedUser;

  const _RecordCard({
    required this.record,
    required this.lastExercise,
    required this.allSessions,
    required this.unit,
    required this.mult,
    required this.palette,
    this.injectedUser,
  });

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final suggestion = lastExercise == null
        ? null
        : TrainingAnalytics.suggestNextLoad(lastExercise!);

    return AppCard(
      padding: const EdgeInsets.all(Dimens.spacing16),
      onTap: () => _showRecordDetailSheet(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  record.exerciseName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (suggestion?.loadKg != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: suggestion!.increase
                        ? palette.accent
                        : palette.surfaceMuted,
                    borderRadius: Dimens.borderRadiusS,
                    border: Border.all(color: palette.border, width: 1.5),
                  ),
                  child: Text(
                    '${s.trainingSuggestion}: ${_fmtNum(suggestion.loadKg! * mult)} $unit',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: suggestion.increase
                          ? palette.onAccent
                          : palette.textStrong,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '${record.completedSets} ${s.trainingSets} (${record.sessionsCount} sessions) · '
            '${record.bestReps} ${s.trainingReps} · '
            '${s.trainingLoad}: ${_fmtNum(record.bestLoadKg == null ? null : record.bestLoadKg! * mult)} $unit',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          if (record.estimatedOneRepMaxKg != null) ...[
            const SizedBox(height: 4),
            Text(
              '≈ 1RM (Epley): ${_fmtNum(record.estimatedOneRepMaxKg! * mult)} $unit'
              '${record.brzyckiOneRepMaxKg != null ? ' · Brzycki: ${_fmtNum(record.brzyckiOneRepMaxKg! * mult)} $unit' : ''}'
              '${record.lombardiOneRepMaxKg != null ? ' · Lombardi: ${_fmtNum(record.lombardiOneRepMaxKg! * mult)} $unit' : ''}',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: palette.textStrong),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _showRecordDetailSheet(BuildContext context) async {
    UserEntity? user = injectedUser;
    if (user == null && locator.isRegistered<GetUserUsecase>()) {
      try {
        user = await locator<GetUserUsecase>().getUserData();
      } catch (_) {}
    }
    if (!context.mounted) return;
    final s = S.of(context);
    final bwKg = user?.weightKG;
    final relStrength =
        (bwKg != null && bwKg > 0 && record.estimatedOneRepMaxKg != null)
        ? record.estimatedOneRepMaxKg! / bwKg
        : null;

    final history = <(DateTime, String, List<String>)>[];
    final completed =
        allSessions
            .where((sess) => sess.status == TrainingSessionStatus.completed)
            .toList()
          ..sort((a, b) => b.startedAt.compareTo(a.startedAt));
    for (final sess in completed) {
      for (final ex in sess.exercises) {
        if (ex.exercise.id != record.exerciseId) continue;
        final pills = [
          for (final set in ex.sets.where(
            (st) => st.isWorking && st.validFor(ex.exercise.measurement),
          ))
            TrainingAnalytics.formatSetSummary(
              set,
              ex.exercise,
              useLb: unit == 'lb',
            ),
        ].where((p) => p.isNotEmpty).toList();
        if (pills.isNotEmpty) {
          history.add((sess.startedAt, sess.name, pills));
        }
      }
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.85,
          ),
          child: ListView(
            padding: const EdgeInsets.all(Dimens.spacing20),
            children: [
              Text(
                record.exerciseName,
                style: Theme.of(sheetContext).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: Dimens.spacing12),
              if (record.estimatedOneRepMaxKg != null &&
                  record.bestOneRmSetLoadKg != null &&
                  record.bestOneRmSetReps != null) ...[
                Text(
                  s.trainingOneRmFormulas.toUpperCase(),
                  style: Theme.of(sheetContext).textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.all(Dimens.spacing12),
                  decoration: BoxDecoration(
                    color: palette.surfaceMuted,
                    borderRadius: Dimens.borderRadiusS,
                    border: Border.all(color: palette.border, width: 1.5),
                  ),
                  child: Text(
                    'Best set: ${_fmtNum(record.bestOneRmSetLoadKg! * mult)} $unit × ${record.bestOneRmSetReps}\n'
                    'Epley    = w × (1 + r/30)       = ${_fmtNum(record.estimatedOneRepMaxKg! * mult)} $unit\n'
                    'Brzycki  = w × 36 / (37 − r)    = ${_fmtNum(record.brzyckiOneRepMaxKg == null ? null : record.brzyckiOneRepMaxKg! * mult)} $unit\n'
                    'Lombardi = w × r^0.10           = ${_fmtNum(record.lombardiOneRepMaxKg == null ? null : record.lombardiOneRepMaxKg! * mult)} $unit'
                    '${relStrength != null ? '\n${s.trainingRelativeStrength} = e1RM ÷ BW = ${relStrength.toStringAsFixed(2)}× BW' : ''}',
                    style: Theme.of(sheetContext).textTheme.bodySmall?.copyWith(
                      fontFamily: 'monospace',
                      color: palette.textStrong,
                    ),
                  ),
                ),
                const SizedBox(height: Dimens.spacing16),
              ],
              Text(
                '${s.trainingVolume}: ${_fmtNum(record.volumeKg * mult)} $unit · '
                '${record.completedSets} ${s.trainingSets}',
                style: Theme.of(sheetContext).textTheme.titleSmall,
              ),
              const SizedBox(height: Dimens.spacing12),
              for (final entry in history.take(12))
                Padding(
                  padding: const EdgeInsets.only(bottom: Dimens.spacing8),
                  child: Container(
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
                          '${DateFormat.yMMMd().format(entry.$1.toLocal())} · ${entry.$2}',
                          style: Theme.of(sheetContext).textTheme.labelLarge
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final pill in entry.$3)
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
                                  style: Theme.of(sheetContext)
                                      .textTheme
                                      .labelSmall
                                      ?.copyWith(color: palette.textStrong),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BrutalistMetricTile extends StatelessWidget {
  final String label;
  final String value;
  final String sublabel;
  final AppPalette palette;

  const _BrutalistMetricTile({
    required this.label,
    required this.value,
    required this.sublabel,
    required this.palette,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(Dimens.spacing12),
      decoration: BoxDecoration(
        color: palette.surfaceMuted.withValues(alpha: 0.55),
        borderRadius: Dimens.borderRadiusS,
        border: Border.all(color: palette.border, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              letterSpacing: 0.5,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 2),
          Text(
            sublabel,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _SymmetrySplitBar extends StatelessWidget {
  final String title;
  final String leftLabel;
  final String rightLabel;
  final double leftValue;
  final double rightValue;
  final Color leftColor;
  final Color rightColor;
  final AppPalette palette;

  const _SymmetrySplitBar({
    required this.title,
    required this.leftLabel,
    required this.rightLabel,
    required this.leftValue,
    required this.rightValue,
    required this.leftColor,
    required this.rightColor,
    required this.palette,
  });

  @override
  Widget build(BuildContext context) {
    final total = leftValue + rightValue;
    final leftFlex = total <= 0
        ? 50
        : ((leftValue / total) * 100).round().clamp(5, 95);
    final rightFlex = 100 - leftFlex;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: palette.textStrong,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Text(
              '$leftLabel / $rightLabel',
              style: Theme.of(context).textTheme.labelSmall,
            ),
          ],
        ),
        const SizedBox(height: 4),
        Container(
          height: 12,
          decoration: BoxDecoration(
            borderRadius: Dimens.borderRadiusS,
            border: Border.all(color: palette.border, width: 1.5),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: total <= 0
                ? ColoredBox(color: palette.surfaceMuted)
                : Row(
                    children: [
                      Expanded(
                        flex: leftFlex,
                        child: ColoredBox(color: leftColor),
                      ),
                      Container(width: 1.5, color: palette.border),
                      Expanded(
                        flex: rightFlex,
                        child: ColoredBox(color: rightColor),
                      ),
                    ],
                  ),
          ),
        ),
      ],
    );
  }
}
