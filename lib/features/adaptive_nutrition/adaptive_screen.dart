import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/app_card.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'adaptive_repository.dart';

class AdaptiveTile extends StatelessWidget {
  const AdaptiveTile({super.key});
  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    return Semantics(
      identifier: 'profile-adaptive',
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(
          horizontal: Dimens.spacing16,
          vertical: Dimens.spacing4,
        ),
        leading: Icon(Icons.insights_rounded, color: palette.textMuted),
        title: Text(
          S.of(context).adaptiveTitle,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        trailing: Icon(Icons.chevron_right_rounded, color: palette.textMuted),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute<void>(builder: (_) => const AdaptiveScreen()),
        ),
      ),
    );
  }
}

class CompleteFoodDay extends StatefulWidget {
  final DateTime day;
  const CompleteFoodDay({super.key, required this.day});
  @override
  State<CompleteFoodDay> createState() => _CompleteFoodDayState();
}

class _CompleteFoodDayState extends State<CompleteFoodDay> {
  final _log = Logger('CompleteFoodDay');

  @override
  Widget build(BuildContext context) {
    if (!locator.isRegistered<AdaptiveRepository>()) {
      return const SizedBox.shrink();
    }
    final repo = locator<AdaptiveRepository>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    return ListenableBuilder(
      listenable: repo,
      builder: (c, _) => FutureBuilder<(bool, bool)>(
        future: Future.wait([
          repo.isComplete(widget.day),
          repo.wasEditedSinceConfirmation(widget.day),
        ]).then((v) => (v[0], v[1])),
        builder: (c, snap) {
          final isComplete = snap.data?.$1 ?? false;
          final wasEdited = snap.data?.$2 ?? false;
          return Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: Dimens.spacing16,
              vertical: Dimens.spacing4,
            ),
            child: AppCard(
              padding: EdgeInsets.zero,
              child: Semantics(
                identifier: 'diary-complete-food',
                child: SwitchListTile(
                  secondary: Icon(
                    isComplete
                        ? Icons.verified_rounded
                        : Icons.check_circle_outline_rounded,
                    color: isComplete
                        ? Theme.of(context).colorScheme.primary
                        : palette.textMuted,
                  ),
                  title: Text(S.of(context).adaptiveComplete),
                  subtitle: wasEdited
                      ? Text(
                          'Meals edited — toggle on to re-confirm for Adaptive TDEE',
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        )
                      : null,
                  value: isComplete,
                  onChanged: (v) async {
                    try {
                      await repo.confirm(widget.day, v);
                      if (mounted) setState(() {});
                    } catch (err, stackTrace) {
                      _log.warning('Could not confirm food day', err, stackTrace);
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(S.of(context).adaptiveInsufficient),
                          ),
                        );
                      }
                    }
                  },
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class AdaptiveScreen extends StatefulWidget {
  const AdaptiveScreen({super.key});
  @override
  State<AdaptiveScreen> createState() => _AdaptiveScreenState();
}

class _AdaptiveScreenState extends State<AdaptiveScreen> {
  final _log = Logger('AdaptiveScreen');
  late final repo = locator<AdaptiveRepository>();
  AdaptiveReview? review;
  AdaptiveReadiness? readiness;
  UserEntity? user;
  BodyWeightUnit weightUnit = BodyWeightUnit.kg;
  bool loading = true;

  @override
  void initState() {
    super.initState();
    repo.db.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    repo.db.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final profile = repo.db.activeProfileId;
    if (mounted) {
      setState(() {
        loading = true;
        review = null;
        user = null;
      });
    }
    try {
      final u = await locator<GetUserUsecase>().getUserData();
      final r = await repo.review(u);
      final rd = await repo.readiness();
      final cfg = locator.isRegistered<ConfigRepository>()
          ? await locator<ConfigRepository>().getConfig()
          : null;
      if (mounted && profile == repo.db.activeProfileId) {
        setState(() {
          user = u;
          review = r;
          readiness = rd;
          if (cfg != null) weightUnit = cfg.bodyWeightUnit;
          loading = false;
        });
      }
    } catch (err, stackTrace) {
      _log.warning('Failed to load adaptive nutrition review', err, stackTrace);
      if (mounted) setState(() => loading = false);
    }
  }

  void _refreshHome() {
    if (locator.isRegistered<DiaryBloc>()) {
      locator<DiaryBloc>().add(const LoadDiaryYearEvent());
    }
    if (locator.isRegistered<CalendarDayBloc>()) {
      locator<CalendarDayBloc>().add(const RefreshCalendarDayEvent());
    }
    if (locator.isRegistered<HomeBloc>()) {
      locator<HomeBloc>().add(const LoadItemsEvent());
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    final r = review;
    final rd = readiness;

    return Scaffold(
      backgroundColor: palette.canvas,
      appBar: AppBar(
        title: Text(s.adaptiveTitle),
        actions: [
          Semantics(
            identifier: 'adaptive-refresh',
            child: IconButton(
              onPressed: _load,
              icon: const Icon(Icons.refresh_rounded),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(Dimens.spacing16),
        children: [
          Text(
            s.adaptiveExplain,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: palette.textMuted),
          ),
          const SizedBox(height: Dimens.spacing16),
          if (loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 32),
              child: Center(child: CircularProgressIndicator()),
            )
          else ...[
            if (rd != null) _buildReadinessCard(context, palette, rd),
            const SizedBox(height: Dimens.spacing16),
            if (r == null)
              AppCard(
                padding: const EdgeInsets.all(Dimens.spacing16),
                child: Text(s.adaptiveInsufficient),
              )
            else ...[
              _buildEstimateCard(context, palette, s, r),
              const SizedBox(height: Dimens.spacing16),
              if (rd != null)
                _buildIntakeVsMaintenanceChart(
                  context,
                  palette,
                  rd,
                  r.estimate.maintenance,
                ),
            ],
            const SizedBox(height: Dimens.spacing16),
            Semantics(
              identifier: 'adaptive-formula',
              child: OutlinedButton(
                onPressed: () async {
                  await repo.useFormula();
                  _refreshHome();
                  await _load();
                },
                child: Text(s.adaptiveFormula),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildReadinessCard(
    BuildContext context,
    AppPalette palette,
    AdaptiveReadiness rd,
  ) {
    final foodProgress = (rd.confirmedFoodDays / rd.requiredFoodDays).clamp(
      0.0,
      1.0,
    );
    final weightProgress = (rd.weightDays / rd.requiredWeightDays).clamp(
      0.0,
      1.0,
    );
    return AppCard(
      padding: const EdgeInsets.all(Dimens.spacing16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '14-Day Data Coverage',
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: Dimens.spacing12),
          _progressRow(
            context,
            label: 'Complete food days',
            detail:
                '${rd.confirmedFoodDays}/14 (${rd.requiredFoodDays}+ needed)',
            progress: foodProgress,
          ),
          const SizedBox(height: Dimens.spacing12),
          _progressRow(
            context,
            label: 'Body-weight check-ins',
            detail: '${rd.weightDays}/14 (${rd.requiredWeightDays}+ needed)',
            progress: weightProgress,
          ),
          const SizedBox(height: Dimens.spacing12),
          Semantics(
            identifier: 'adaptive-auto-include',
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Auto-include logged days (≥ 600 kcal)'),
              subtitle: Text(
                'Counts past logged days automatically without daily check-ins',
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: palette.textMuted),
              ),
              value: rd.autoIncludeLoggedDays,
              onChanged: (v) async {
                await repo.setAutoIncludeLoggedDays(v);
                await _load();
              },
            ),
          ),
          if (rd.confirmableUnconfirmedDays > 0) ...[
            const SizedBox(height: Dimens.spacing8),
            SizedBox(
              width: double.infinity,
              child: Semantics(
                identifier: 'adaptive-confirm-all-recent',
                child: FilledButton.tonalIcon(
                  onPressed: () async {
                    await repo.confirmAllValidRecentDays();
                    await _load();
                  },
                  icon: const Icon(Icons.done_all_rounded),
                  label: Text(
                    'Confirm ${rd.confirmableUnconfirmedDays} logged day(s) now',
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _progressRow(
    BuildContext context, {
    required String label,
    required String detail,
    required double progress,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text(label)),
            Text(
              detail,
              style: Theme.of(
                context,
              ).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: Dimens.borderRadiusS,
          child: LinearProgressIndicator(minHeight: 8, value: progress),
        ),
      ],
    );
  }

  Widget _buildEstimateCard(
    BuildContext context,
    AppPalette palette,
    S s,
    AdaptiveReview r,
  ) {
    final rateStr = switch (weightUnit) {
      BodyWeightUnit.lb =>
        '${r.estimate.weeklyRateKg >= 0 ? '+' : ''}${(r.estimate.weeklyRateKg * 2.20462).toStringAsFixed(2)} lb/wk',
      _ =>
        '${r.estimate.weeklyRateKg >= 0 ? '+' : ''}${r.estimate.weeklyRateKg.toStringAsFixed(2)} kg/wk',
    };
    return AppCard(
      padding: const EdgeInsets.all(Dimens.spacing16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            s.adaptiveEstimate,
            style: Theme.of(
              context,
            ).textTheme.labelLarge?.copyWith(color: palette.textMuted),
          ),
          const SizedBox(height: 4),
          Text(
            '${r.estimate.maintenance.round()} ± ${r.estimate.uncertainty95.round()} kcal/day',
            style: Theme.of(
              context,
            ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          Text(
            'Observed trend: $rateStr (${r.estimate.completeDays} food days · ${r.estimate.weightDays} weigh-ins)',
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: palette.textMuted),
          ),
          const Divider(height: 24),
          Text(
            s.adaptiveReview,
            style: Theme.of(
              context,
            ).textTheme.labelLarge?.copyWith(color: palette.textMuted),
          ),
          const SizedBox(height: 4),
          Text(
            '${r.current.round()} → ${r.target.round()} kcal/day',
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w800,
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
          const SizedBox(height: Dimens.spacing12),
          if (!repo.reviewDue)
            Padding(
              padding: const EdgeInsets.only(bottom: Dimens.spacing8),
              child: Text(
                s.adaptiveWaiting,
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: palette.textMuted),
              ),
            ),
          SizedBox(
            width: double.infinity,
            child: Semantics(
              identifier: 'adaptive-apply',
              child: FilledButton(
                onPressed: repo.reviewDue
                    ? () async {
                        final ok = await repo.apply(r, user!);
                        if (!context.mounted) return;
                        if (!ok) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(s.adaptiveChanged)),
                          );
                        }
                        _refreshHome();
                        await _load();
                      }
                    : null,
                child: Text(s.adaptiveApply),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildIntakeVsMaintenanceChart(
    BuildContext context,
    AppPalette palette,
    AdaptiveReadiness rd,
    double maintenance,
  ) {
    final spots = <FlSpot>[];
    for (var i = 0; i < rd.days.length; i++) {
      final d = rd.days[i];
      if (d.confirmed && d.calories != null) {
        spots.add(FlSpot(i.toDouble(), d.calories!));
      }
    }
    if (spots.length < 2) return const SizedBox.shrink();
    final primary = Theme.of(context).colorScheme.primary;
    return AppCard(
      padding: const EdgeInsets.all(Dimens.spacing16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Intake vs. Estimated Maintenance (kcal)',
            style: Theme.of(
              context,
            ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: Dimens.spacing16),
          SizedBox(
            height: 180,
            child: LineChart(
              LineChartData(
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: false,
                  getDrawingHorizontalLine: (_) =>
                      FlLine(color: palette.border, strokeWidth: 0.8),
                ),
                borderData: FlBorderData(show: false),
                extraLinesData: ExtraLinesData(
                  horizontalLines: [
                    HorizontalLine(
                      y: maintenance,
                      color: primary.withValues(alpha: 0.6),
                      strokeWidth: 2,
                      dashArray: [6, 4],
                    ),
                  ],
                ),
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  rightTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 44,
                      getTitlesWidget: (v, _) => Text(
                        v.round().toString(),
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      interval: 4,
                      getTitlesWidget: (v, _) {
                        final idx = v.round();
                        if (idx < 0 || idx >= rd.days.length) {
                          return const SizedBox.shrink();
                        }
                        return Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            DateFormat.Md().format(rd.days[idx].day),
                            style: Theme.of(context).textTheme.labelSmall,
                          ),
                        );
                      },
                    ),
                  ),
                ),
                lineBarsData: [
                  LineChartBarData(
                    spots: spots,
                    isCurved: true,
                    color: primary,
                    barWidth: 2.5,
                    dotData: const FlDotData(show: true),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
