import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/health_sync/wellness_analysis.dart';
import 'package:opennutritracker/features/health_sync/wellness_models.dart';
import 'package:opennutritracker/features/health_sync/wellness_repository.dart';
import 'package:opennutritracker/features/health_sync/wellness_screen.dart';
import 'package:opennutritracker/features/profile/presentation/utils/profile_display_format.dart';
import 'package:opennutritracker/features/profile/presentation/weight_history_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

export 'package:opennutritracker/features/health_sync/wellness_models.dart';

List<Map<String, dynamic>> healthMaps(dynamic value) => (value as List? ?? [])
    .map((e) => Map<String, dynamic>.from(e as Map))
    .toList();

/// Recompute a selected source from the original snapshot without another
/// permission request. Automatic steps always use the platform aggregate.
Map<String, dynamic> healthDay(Map<String, dynamic> day, String? source) {
  if (source == null) return day;
  final date = DateTime.parse(day['day'] as String);
  final records = healthMaps(
    day['records'],
  ).where((r) => r['source'] == source).toList();
  final start = date.millisecondsSinceEpoch;
  final end = DateTime(
    date.year,
    date.month,
    date.day + 1,
  ).millisecondsSinceEpoch;
  final steps = records.where((r) => r['kind'] == 'steps').toList();
  final sleep = records.where((r) => r['kind'] == 'sleep').toList();
  final allTimeline = WellnessAnalysis.timeline(
    sleep,
    DateTime(date.year, date.month, date.day - 1, 12).millisecondsSinceEpoch,
    DateTime(date.year, date.month, date.day, 12).millisecondsSinceEpoch,
    source: source,
  );
  final timeline = WellnessAnalysis.mainSleep(allTimeline);
  final pulse = WellnessAnalysis.pulse(
    records.where((r) => r['kind'] == 'pulse').toList(),
    start,
    end,
  );
  final weights =
      records
          .where(
            (r) =>
                r['kind'] == 'weight' &&
                (r['start'] as int) >= start &&
                (r['start'] as int) < end &&
                (r['value'] as num) > 0,
          )
          .toList()
        ..sort((a, b) => (b['start'] as int).compareTo(a['start'] as int));
  return {
    ...day,
    'records': records,
    'napMinutes': allTimeline.isEmpty
        ? null
        : WellnessAnalysis.asleepMinutes(allTimeline) -
              WellnessAnalysis.asleepMinutes(timeline),
    'steps': steps.isEmpty
        ? null
        : WellnessAnalysis.steps(steps, start, end).round(),
    'stepHours': [
      for (var h = 0; h < 24; h++)
        WellnessAnalysis.steps(
          steps,
          DateTime(date.year, date.month, date.day, h).millisecondsSinceEpoch,
          DateTime(
            date.year,
            date.month,
            date.day,
            h + 1,
          ).millisecondsSinceEpoch,
        ),
    ],
    'sleep': WellnessAnalysis.sleep(timeline),
    'timeline': timeline,
    'heartRate': pulse['average'],
    'pulse': pulse,
    'restingHeartRate': WellnessAnalysis.mean(
      records
          .where((r) => r['kind'] == 'resting')
          .map((r) => r['value'] as num),
    ),
    'weightKg': weights.isEmpty ? null : weights.first['value'],
  };
}

enum WellnessMetric { steps, sleep, pulse, weight }

String healthTitle(S s, WellnessMetric metric) => switch (metric) {
  WellnessMetric.steps => s.wellnessSteps,
  WellnessMetric.sleep => s.wellnessSleep,
  WellnessMetric.pulse => s.wellnessHeart,
  WellnessMetric.weight => s.wellnessWeight,
};
num? healthValue(Map<String, dynamic> day, WellnessMetric metric) {
  final snap = WellnessDaySnapshot.fromMap(day);
  return switch (metric) {
    WellnessMetric.steps => snap.steps,
    WellnessMetric.sleep => snap.sleep?.minutes,
    WellnessMetric.pulse => snap.heartRate,
    WellnessMetric.weight => snap.weightKg,
  };
}

String healthFormat(
  BuildContext context,
  num? value,
  WellnessMetric metric,
  BodyWeightUnit unit,
) {
  if (value == null) return '—';
  final s = S.of(context);
  final format = NumberFormat.decimalPattern(
    Localizations.localeOf(context).toLanguageTag(),
  );
  return switch (metric) {
    WellnessMetric.steps => format.format(value.round()),
    WellnessMetric.sleep =>
      '${(format..maximumFractionDigits = 1).format(value / 60)} ${s.wellnessHours}',
    WellnessMetric.pulse => '${format.format(value.round())} bpm',
    WellnessMetric.weight => formatBodyWeight(
      value.toDouble(),
      unit,
      kgLabel: s.kgLabel,
      lbLabel: s.lbsLabel,
      stLabel: s.stLabel,
    ),
  };
}

/// Embedded in both Home and the selected diary day. Disabled profiles expose
/// setup without reading or requesting any health data.
class WellnessDashboardCard extends StatefulWidget {
  final DateTime day;
  const WellnessDashboardCard({super.key, required this.day});
  @override
  State<WellnessDashboardCard> createState() => _WellnessDashboardCardState();
}

class _WellnessDashboardCardState extends State<WellnessDashboardCard> {
  BodyWeightUnit _unit = BodyWeightUnit.kg;
  WellnessRepository? get repository =>
      locator.isRegistered<WellnessRepository>()
      ? locator<WellnessRepository>()
      : null;
  @override
  void initState() {
    super.initState();
    repository?.addListener(_refresh);
    repository?.db.addListener(_loadUnits);
    _loadUnits();
  }

  Future<void> _loadUnits() async {
    if (mounted) setState(() => _unit = BodyWeightUnit.kg);
    if (!locator.isRegistered<ConfigRepository>()) return;
    final profile = repository?.db.activeProfileId;
    final config = await locator<ConfigRepository>().getConfig();
    if (mounted && profile == repository?.db.activeProfileId) {
      setState(() => _unit = config.bodyWeightUnit);
    }
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    repository?.removeListener(_refresh);
    repository?.db.removeListener(_loadUnits);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final repo = repository;
    if (repo == null) return const SizedBox.shrink();
    final s = S.of(context);
    final date = DateTime(widget.day.year, widget.day.month, widget.day.day);
    final days = repo.days.where(
      (d) => DateUtils.isSameDay(DateTime.parse(d['day'] as String), date),
    );
    final data = days.isEmpty
        ? <String, dynamic>{}
        : healthDay(days.first, repo.state['source'] as String?);
    void open([WellnessMetric? metric]) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => repo.enabled
              ? WellnessDashboardScreen(initialDay: date, initialMetric: metric)
              : const WellnessScreen(),
        ),
      );
    }

    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            identifier: 'wellness-dashboard-open',
            child: ListTile(
              leading: const Icon(Icons.monitor_heart_outlined),
              title: Text(s.wellnessTitle),
              subtitle: Text(
                repo.enabled
                    ? DateFormat.yMMMd(
                        Localizations.localeOf(context).toLanguageTag(),
                      ).format(date)
                    : s.wellnessEnable,
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: open,
            ),
          ),
          if (repo.enabled)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final columns =
                      MediaQuery.textScalerOf(context).scale(14) > 22 ? 1 : 2;
                  final width =
                      (constraints.maxWidth - (columns - 1) * 12) / columns;
                  return Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      for (final item in WellnessMetric.values)
                        SizedBox(
                          width: width,
                          child: Semantics(
                            identifier: 'wellness-card-${item.name}',
                            child: InkWell(
                              onTap: () => open(item),
                              borderRadius: BorderRadius.circular(12),
                              child: Padding(
                                padding: const EdgeInsets.all(8),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      healthTitle(s, item),
                                      style: Theme.of(
                                        context,
                                      ).textTheme.labelLarge,
                                    ),
                                    Text(
                                      healthFormat(
                                        context,
                                        healthValue(data, item),
                                        item,
                                        _unit,
                                      ),
                                      style: Theme.of(
                                        context,
                                      ).textTheme.titleLarge,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

class WellnessDashboardScreen extends StatefulWidget {
  final DateTime? initialDay;
  final WellnessMetric? initialMetric;
  const WellnessDashboardScreen({
    super.key,
    this.initialDay,
    this.initialMetric,
  });
  @override
  State<WellnessDashboardScreen> createState() =>
      _WellnessDashboardScreenState();
}

class _WellnessDashboardScreenState extends State<WellnessDashboardScreen> {
  late final repo = locator<WellnessRepository>();
  late DateTime selected = widget.initialDay ?? DateTime.now();
  late WellnessMetric? metric = widget.initialMetric;
  int range = 7;
  bool busy = false;
  bool error = false;
  BodyWeightUnit unit = BodyWeightUnit.kg;
  @override
  void initState() {
    super.initState();
    repo.addListener(_refresh);
    repo.db.addListener(_profileChanged);
    _loadUnits();
  }

  Future<void> _loadUnits() async {
    if (!locator.isRegistered<ConfigRepository>()) return;
    final profile = repo.db.activeProfileId;
    final config = await locator<ConfigRepository>().getConfig();
    if (mounted && profile == repo.db.activeProfileId) {
      setState(() => unit = config.bodyWeightUnit);
    }
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  void _profileChanged() {
    if (!mounted) return;
    setState(() {
      error = false;
      unit = BodyWeightUnit.kg;
    });
    _loadUnits();
  }

  @override
  void dispose() {
    repo.removeListener(_refresh);
    repo.db.removeListener(_profileChanged);
    super.dispose();
  }

  Future<void> _sync() async {
    setState(() {
      busy = true;
      error = false;
    });
    final profile = repo.db.activeProfileId;
    try {
      if (DateUtils.isSameDay(selected, WellnessRepository.clock())) {
        await repo.sync(force: true);
      } else {
        await repo.syncHistory(selected, range);
      }
    } catch (err, stackTrace) {
      Logger('WellnessDashboard').warning('Wellness sync failed', err, stackTrace);
      if (mounted && profile == repo.db.activeProfileId) {
        setState(() => error = true);
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _setGoal() async {
    final controller = TextEditingController(
      text: '${repo.state['stepGoal'] ?? 10000}',
    );
    final profile = repo.db.activeProfileId;
    final goal = await showDialog<int>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) {
          final value = int.tryParse(controller.text);
          return AlertDialog(
            title: Text(S.of(context).wellnessGoal),
            content: Semantics(
              identifier: 'wellness-goal-input',
              child: TextField(
                controller: controller,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onChanged: (_) => update(() {}),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(S.of(context).dialogCancelLabel),
              ),
              TextButton(
                onPressed: value == null || value < 100 || value > 100000
                    ? null
                    : () => Navigator.pop(context, value),
                child: Text(S.of(context).dialogOKLabel),
              ),
            ],
          );
        },
      ),
    );
    controller.dispose();
    if (goal != null && profile == repo.db.activeProfileId) {
      await repo.setStepGoal(goal);
    }
  }

  Future<void> _pickDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate: selected,
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
    );
    if (date != null && mounted) setState(() => selected = date);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final source = repo.state['source'] as String?;
    final allDays = repo.days;
    final sources = <String, String>{};
    for (final day in allDays) {
      for (final r in healthMaps(day['records'])) {
        sources[r['source'] as String] = r['sourceName'] as String;
      }
    }
    final end = DateTime(selected.year, selected.month, selected.day + 1);
    final start = DateTime(
      selected.year,
      selected.month,
      selected.day - range + 1,
    );
    final days =
        [
          for (var i = 0; i < range; i++)
            DateTime(start.year, start.month, start.day + i),
        ].map((date) {
          final found = allDays.where(
            (d) =>
                DateUtils.isSameDay(DateTime.parse(d['day'] as String), date),
          );
          return found.isEmpty
              ? <String, dynamic>{'day': date.toIso8601String()}
              : healthDay(found.first, source);
        }).toList();
    final current = days.last;
    final metrics = metric == null ? WellnessMetric.values : [metric!];
    return Scaffold(
      appBar: AppBar(
        title: Text(metric == null ? s.wellnessTitle : healthTitle(s, metric!)),
        actions: [
          Semantics(
            identifier: 'wellness-dashboard-settings',
            child: IconButton(
              tooltip: s.settingsLabel,
              icon: const Icon(Icons.settings_outlined),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const WellnessScreen()),
              ),
            ),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _sync,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            if (!repo.enabled) ...[
              Text(s.wellnessEnable),
              Text(s.wellnessEmpty),
            ] else ...[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  Semantics(
                    identifier: 'wellness-date',
                    child: OutlinedButton.icon(
                      onPressed: _pickDate,
                      icon: const Icon(Icons.calendar_month),
                      label: Text(DateFormat.yMMMd(locale).format(selected)),
                    ),
                  ),
                  Semantics(
                    identifier: 'wellness-refresh',
                    child: OutlinedButton.icon(
                      onPressed: busy ? null : _sync,
                      icon: const Icon(Icons.sync),
                      label: Text(s.healthSyncImportNowLabel),
                    ),
                  ),
                ],
              ),
              if (busy) const LinearProgressIndicator(),
              if (error)
                Card(
                  color: Theme.of(context).colorScheme.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      s.wellnessReadError,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onErrorContainer,
                      ),
                    ),
                  ),
                ),
              Text(
                s.wellnessCalendarNote,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              Semantics(
                identifier: 'wellness-range',
                child: Wrap(
                  spacing: 8,
                  children: [
                    for (final count in [1, 7, 31])
                      Semantics(
                        identifier: 'wellness-range-$count',
                        child: ChoiceChip(
                          label: Text(s.wellnessDays(count)),
                          selected: range == count,
                          onSelected: (_) => setState(() => range = count),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Semantics(
                identifier: 'wellness-source',
                child: DropdownButtonFormField<String>(
                  key: ValueKey(
                    '${repo.db.activeProfileId}:$source:${sources.keys.join()}',
                  ),
                  initialValue: source ?? '',
                  isExpanded: true,
                  decoration: InputDecoration(labelText: s.wellnessSource),
                  items: [
                    DropdownMenuItem(
                      value: '',
                      child: Text(
                        s.wellnessAutomatic,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (source != null && !sources.containsKey(source))
                      DropdownMenuItem(
                        value: source,
                        child: Text(s.wellnessEmpty),
                      ),
                    for (final entry in sources.entries)
                      DropdownMenuItem(
                        value: entry.key,
                        child: Text(
                          entry.value,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (value) =>
                      repo.setSource(value == '' ? null : value),
                ),
              ),
              if (source != null && !sources.containsKey(source))
                Text(s.wellnessEmpty),
              if ((current['unavailable'] as List? ?? []).isNotEmpty)
                Text(s.wellnessPartial),
              for (final item in metrics)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: _metricCard(context, item, days),
                ),
              if (metric == WellnessMetric.steps) ...[
                Semantics(
                  identifier: 'wellness-goal-custom',
                  child: TextButton.icon(
                    onPressed: _setGoal,
                    icon: const Icon(Icons.edit_outlined),
                    label: Text(s.wellnessGoal),
                  ),
                ),
                Semantics(
                  identifier: 'wellness-step-goal',
                  child: Wrap(
                    spacing: 8,
                    children: [
                      for (final goal in [5000, 8000, 10000, 12000])
                        Semantics(
                          identifier: 'wellness-goal-$goal',
                          child: ChoiceChip(
                            label: Text(
                              NumberFormat.decimalPattern(locale).format(goal),
                            ),
                            selected: (repo.state['stepGoal'] ?? 10000) == goal,
                            onSelected: (_) => repo.setStepGoal(goal),
                          ),
                        ),
                    ],
                  ),
                ),
                Text(
                  '${current['steps'] ?? '—'} / ${repo.state['stepGoal'] ?? 10000}',
                ),
                if (range == 1)
                  HealthBarChart(
                    values: (current['stepHours'] as List? ?? [])
                        .map((v) => (v as num).toDouble())
                        .toList(),
                    labels: List.generate(24, (i) => '$i'),
                    title: s.wellnessHourly,
                  ),
              ],
              if (metric == WellnessMetric.sleep)
                _sleepDetails(context, current, days),
              if (metric == WellnessMetric.pulse)
                _pulseDetails(context, days, start, end),
              if (metric == WellnessMetric.weight)
                Semantics(
                  identifier: 'wellness-weight-history',
                  child: FilledButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const WeightHistoryScreen(),
                      ),
                    ),
                    child: Text(s.profileWeightHistoryTitle),
                  ),
                ),
              Text(
                s.wellnessNoCalories,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 24),
              Text(
                s.wellnessHistory,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              Semantics(
                identifier: 'wellness-history',
                child: Column(
                  children: [
                    for (final day in days.reversed)
                      Semantics(
                        identifier: 'wellness-history-${day['day']}',
                        child: ListTile(
                          title: Text(
                            DateFormat.yMMMEd(
                              locale,
                            ).format(DateTime.parse(day['day'] as String)),
                          ),
                          subtitle: Text(
                            [
                              for (final item in metrics)
                                '${healthTitle(s, item)}: ${healthFormat(context, healthValue(day, item), item, unit)}',
                            ].join('\n'),
                          ),
                          onTap: () => setState(() {
                            selected = DateTime.parse(day['day'] as String);
                            range = 1;
                          }),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _metricCard(
    BuildContext context,
    WellnessMetric item,
    List<Map<String, dynamic>> days,
  ) {
    final s = S.of(context);
    final values = days.map((d) => healthValue(d, item)).toList();
    final average = WellnessAnalysis.mean(values.whereType<num>());
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              identifier: 'wellness-open-${item.name}',
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(healthTitle(s, item)),
                subtitle: Text(
                  healthFormat(context, values.last, item, unit),
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                trailing: metric == null
                    ? const Icon(Icons.chevron_right)
                    : null,
                onTap: metric != null
                    ? null
                    : () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => WellnessDashboardScreen(
                            initialDay: selected,
                            initialMetric: item,
                          ),
                        ),
                      ),
              ),
            ),
            if (values.every((v) => v == null))
              Text(s.wellnessEmpty)
            else ...[
              Text(
                '${s.wellnessAverage}: ${healthFormat(context, average, item, unit)}',
              ),
              HealthBarChart(
                values: [for (final v in values) v?.toDouble()],
                labels: [
                  for (final day in days)
                    DateFormat.Md(
                      Localizations.localeOf(context).toLanguageTag(),
                    ).format(DateTime.parse(day['day'] as String)),
                ],
                title: healthTitle(s, item),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _sleepDetails(
    BuildContext context,
    Map<String, dynamic> current,
    List<Map<String, dynamic>> days,
  ) {
    final s = S.of(context);
    final preceding = repo.days
        .where((d) {
          final date = DateTime.parse(d['day'] as String);
          return !date.isAfter(selected) &&
              date.isAfter(
                DateTime(selected.year, selected.month, selected.day - 7),
              );
        })
        .map((d) => healthDay(d, repo.state['source'] as String?))
        .toList();
    final sleep = WellnessAnalysis.withRegularity(
      Map<String, dynamic>.from(current['sleep'] as Map? ?? {}),
      preceding
          .map((d) => Map<String, dynamic>.from(d['sleep'] as Map? ?? {}))
          .toList(),
    );
    final stages = (sleep['stages'] as Map?) ?? {};
    final locale = Localizations.localeOf(context).toLanguageTag();
    String number(dynamic v) => v == null || (v is num && !v.isFinite)
        ? '—'
        : (NumberFormat.decimalPattern(
            locale,
          )..maximumFractionDigits = 0).format(v);
    final deviation = sleep['regularityMinutes'] as num?;
    final names = {
      'awake': s.wellnessAwake,
      'light': s.wellnessLight,
      'deep': s.wellnessDeep,
      'rem': 'REM',
      'asleep': s.wellnessSleep,
    };
    final nightlyPulse = WellnessAnalysis.nightPulse(current);
    final baselineValues =
        repo.days
            .where((day) {
              final date = DateTime.parse(day['day'] as String);
              return date.isBefore(
                    DateTime(selected.year, selected.month, selected.day),
                  ) &&
                  !date.isBefore(
                    DateTime(selected.year, selected.month, selected.day - 30),
                  );
            })
            .map(
              (day) => WellnessAnalysis.nightPulse(
                healthDay(day, repo.state['source'] as String?),
              )['average'],
            )
            .whereType<num>()
            .map((v) => v.toDouble())
            .toList()
          ..sort();
    final baseline = baselineValues.length < 10
        ? null
        : baselineValues.length.isOdd
        ? baselineValues[baselineValues.length ~/ 2]
        : (baselineValues[baselineValues.length ~/ 2 - 1] +
                  baselineValues[baselineValues.length ~/ 2]) /
              2;
    final heart = nightlyPulse['average'] as num?;
    final delta = heart == null || baseline == null ? null : heart - baseline;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              s.wellnessSleepScore,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            Text(
              '${number(sleep['score'])} / 100',
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            Text(s.wellnessScoreNote),
            Text(
              '${s.wellnessCompleteness}: ${number(sleep['completeness'] == null ? null : (sleep['completeness'] as num) * 100)}%',
            ),
            Text(
              '${s.wellnessDuration}: ${number(sleep['durationScore'])} / 100',
            ),
            Text(
              '${s.wellnessContinuity}: ${number(sleep['continuityScore'])} / 100',
            ),
            Text('${s.wellnessDeep}: ${number(sleep['depthScore'])} / 100'),
            Text('${s.wellnessTiming}: ${number(sleep['timingScore'])} / 100'),
            Text(
              '${s.wellnessRegularity}: ${number(sleep['regularityScore'])} / 100',
            ),
            Text('${s.wellnessEfficiency}: ${number(sleep['efficiency'])}%'),
            Text(
              '${s.wellnessInterruptions}: ${number(sleep['interruptions'])}',
            ),
            Text(
              '${s.wellnessRegularity}: ${deviation == null ? '—' : '${number(deviation)} min'}',
            ),
            const SizedBox(height: 12),
            Text('${s.wellnessNaps}: ${number(current['napMinutes'])} min'),
            Text('${s.wellnessSleepHeart}: ${number(heart)} bpm'),
            Text('${s.wellnessBaseline}: ${number(baseline)} bpm'),
            Text('${s.wellnessDelta}: ${number(delta)} bpm'),
            if (days.length > 1)
              HealthBarChart(
                title: s.wellnessSleepScore,
                values: [
                  for (final day in days)
                    ((day['sleep'] as Map?)?['score'] as num?)?.toDouble(),
                ],
                labels: [
                  for (final day in days)
                    DateFormat.Md(
                      locale,
                    ).format(DateTime.parse(day['day'] as String)),
                ],
              ),
            const SizedBox(height: 12),
            for (final entry in stages.entries)
              Text('${names[entry.key]}: ${number(entry.value)} min'),
            const SizedBox(height: 12),
            Text(
              s.wellnessTimeline,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (healthMaps(current['timeline']).isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: SizedBox(
                  height: 24,
                  child: Row(
                    children: [
                      for (final r in healthMaps(current['timeline']))
                        Expanded(
                          flex: math.max(
                            1,
                            (r['end'] as int) - (r['start'] as int),
                          ),
                          child: ColoredBox(
                            color: switch (r['stage']) {
                              'awake' => Colors.orange,
                              'deep' => Colors.indigo,
                              'rem' => Colors.purple,
                              'light' => Colors.blue,
                              _ => Colors.blueGrey,
                            },
                            child: const SizedBox.expand(),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            for (final r in healthMaps(current['timeline']))
              Text(
                '${DateFormat.Hm(locale).format(DateTime.fromMillisecondsSinceEpoch(r['start'] as int))}'
                '–${DateFormat.Hm(locale).format(DateTime.fromMillisecondsSinceEpoch(r['end'] as int))}: ${names[r['stage']]}',
              ),
          ],
        ),
      ),
    );
  }

  Widget _pulseDetails(
    BuildContext context,
    List<Map<String, dynamic>> days,
    DateTime start,
    DateTime end,
  ) {
    final s = S.of(context);
    final records = [
      for (final day in days) ...healthMaps((day['pulse'] as Map?)?['samples']),
    ];
    final analysis = WellnessAnalysis.pulse(
      records,
      start.millisecondsSinceEpoch,
      end.millisecondsSinceEpoch,
    );
    String format(dynamic v) => v == null ? '—' : (v as num).toStringAsFixed(0);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${s.wellnessAverage}: ${format(analysis['average'])} bpm'),
            Text(
              '${s.wellnessRange}: ${format(analysis['min'])}–${format(analysis['max'])} bpm',
            ),
            Text(
              '${s.wellnessRestingHeart}: ${format(WellnessAnalysis.mean(days.map((d) => d['restingHeartRate']).whereType<num>()))} bpm',
            ),
            Text('${s.wellnessSamples}: ${analysis['count'] ?? 0}'),
            Text(
              '${s.wellnessCoverage}: ${format(analysis['coverageMinutes'])} min',
            ),
            Text(s.wellnessPulseNote),
            HealthBarChart(
              values: [
                for (final r in healthMaps(analysis['samples']))
                  (r['value'] as num).toDouble(),
              ],
              labels: [
                for (final r in healthMaps(analysis['samples']))
                  DateFormat.Hm().format(
                    DateTime.fromMillisecondsSinceEpoch(r['start'] as int),
                  ),
              ],
              title: s.wellnessHeart,
            ),
          ],
        ),
      ),
    );
  }
}

/// Charts preserve gaps rather than rendering unavailable data as zero. The
/// accessible description and history below expose the same values as text.
class HealthBarChart extends StatelessWidget {
  final List<double?> values;
  final List<String> labels;
  final String title;
  const HealthBarChart({
    super.key,
    required this.values,
    required this.labels,
    required this.title,
  });
  @override
  Widget build(BuildContext context) {
    final indices = values.length <= 260
        ? List.generate(values.length, (i) => i)
        : List.generate(260, (i) => (i * (values.length - 1) / 259).round());
    final shown = indices.map((i) => values[i]).toList();
    final color = Theme.of(context).colorScheme.primary;
    final maxValue = values.whereType<double>().fold(1.0, math.max);
    return Semantics(
      label:
          '$title: ${List.generate(values.length, (i) => '${labels[i]} ${values[i]?.toStringAsFixed(0) ?? '—'}').join(', ')}',
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            children: [
              Align(alignment: Alignment.centerLeft, child: Text(title)),
              const SizedBox(height: 8),
              SizedBox(
                height: 100,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (final value in shown)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 1),
                          child: Container(
                            height: value == null
                                ? 1
                                : math.max(2, 100 * value / maxValue),
                            decoration: BoxDecoration(
                              color: value == null
                                  ? color.withValues(alpha: .12)
                                  : color,
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (labels.isNotEmpty)
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        labels.first,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text(labels.last),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
