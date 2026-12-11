import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/presentation/widgets/app_card.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/body_tracking/tracking_repository.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:uuid/uuid.dart';

String trackingName(S s, String name) => switch (name) {
  'waist' => s.trackingWaist,
  'arms' => s.trackingArms,
  'chest' => s.trackingChest,
  'hips' => s.trackingHips,
  'thighs' => s.trackingThighs,
  'calves' => s.trackingCalves,
  'bodyFat' => s.trackingBodyFat,
  'creatine' => s.trackingCreatine,
  'caffeine' => s.trackingCaffeine,
  _ => name,
};

String trackingUnit(S s, String unit) => switch (unit) {
  'tablet' => s.trackingTablet,
  'capsule' => s.trackingCapsule,
  'serving' => s.measureUnitServing(1),
  _ => unit,
};

class TrackingTile extends StatelessWidget {
  final bool measurements;
  final DateTime? day;
  const TrackingTile({super.key, required this.measurements, this.day});
  @override
  Widget build(BuildContext context) {
    if (!locator.isRegistered<TrackingRepository>()) {
      return const SizedBox.shrink();
    }
    final repo = locator<TrackingRepository>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    return ListenableBuilder(
      listenable: repo,
      builder: (context, _) {
        final s = S.of(context);
        final logs = repo.records
            .where(
              (r) =>
                  r.isMeasurement == measurements &&
                  (day == null || DateUtils.isSameDay(r.date, day)),
            )
            .toList();
        final tile = Semantics(
          identifier: measurements
              ? 'profile-measurements'
              : 'diary-supplements',
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: Dimens.spacing16,
              vertical: Dimens.spacing4,
            ),
            leading: Icon(
              measurements
                  ? Icons.straighten_rounded
                  : Icons.medication_outlined,
              color: palette.textMuted,
            ),
            title: Text(
              measurements ? s.trackingMeasurements : s.trackingSupplements,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            subtitle: logs.isEmpty
                ? null
                : Text(
                    logs
                        .take(3)
                        .map(
                          (e) =>
                              '${trackingName(s, e.name)} ${e.value} ${trackingUnit(s, e.unit)}',
                        )
                        .join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
            trailing: Icon(
              Icons.chevron_right_rounded,
              color: palette.textMuted,
            ),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => TrackingScreen(
                  repository: repo,
                  measurements: measurements,
                  day: day,
                ),
              ),
            ),
          ),
        );
        if (measurements) return tile;
        return Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: Dimens.spacing16,
            vertical: Dimens.spacing4,
          ),
          child: AppCard(padding: EdgeInsets.zero, child: tile),
        );
      },
    );
  }
}

class TrackingScreen extends StatefulWidget {
  final TrackingRepository repository;
  final bool measurements;
  final DateTime? day;
  const TrackingScreen({
    super.key,
    required this.repository,
    required this.measurements,
    this.day,
  });
  @override
  State<TrackingScreen> createState() => _TrackingScreenState();
}

class _TrackingScreenState extends State<TrackingScreen> {
  final _log = Logger('TrackingScreen');
  String metric = 'waist';
  bool _usesImperialLength = false;

  @override
  void initState() {
    super.initState();
    _loadUnits();
  }

  Future<void> _loadUnits() async {
    if (!locator.isRegistered<ConfigRepository>()) return;
    try {
      final cfg = await locator<ConfigRepository>().getConfig();
      if (mounted) {
        setState(() => _usesImperialLength = cfg.usesImperialHeightUnits);
      }
    } catch (err, stackTrace) {
      _log.fine('Using metric default for body tracking', err, stackTrace);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    final chartUnit = metric == 'bodyFat'
        ? '%'
        : (_usesImperialLength ? 'in' : 'cm');

    return Scaffold(
      backgroundColor: palette.canvas,
      appBar: AppBar(
        title: Text(
          widget.measurements ? s.trackingMeasurements : s.trackingSupplements,
        ),
      ),
      floatingActionButton: Semantics(
        identifier: 'tracking-add',
        child: FloatingActionButton(
          tooltip: s.addLabel,
          onPressed: () => _edit(),
          child: const Icon(Icons.add),
        ),
      ),
      body: ListenableBuilder(
        listenable: widget.repository,
        builder: (context, _) {
          final records = widget.repository.records
              .where(
                (r) =>
                    r.isMeasurement == widget.measurements &&
                    (widget.measurements ||
                        widget.day == null ||
                        DateUtils.isSameDay(r.date, widget.day)),
              )
              .toList();
          final trend = records
              .where((r) => r.name == metric)
              .toList()
              .reversed
              .toList();
          return Semantics(
            identifier: 'tracking-history',
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
              children: [
                if (!widget.measurements)
                  _buildSupplementQuickStack(context, palette, s),
                if (widget.measurements) ...[
                  Semantics(
                    identifier: 'tracking-chart-metric',
                    child: DropdownButtonFormField<String>(
                      initialValue: metric,
                      isExpanded: true,
                      items: TrackingRecord.measurements
                          .map(
                            (m) => DropdownMenuItem(
                              value: m,
                              child: Text(trackingName(s, m)),
                            ),
                          )
                          .toList(),
                      onChanged: (v) => setState(() => metric = v!),
                    ),
                  ),
                  if (trend.length < 2)
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(s.trackingChartHint),
                    )
                  else
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: Dimens.spacing12,
                      ),
                      child: AppCard(
                        padding: const EdgeInsets.fromLTRB(8, 16, 16, 12),
                        child: SizedBox(
                          height: 200,
                          child: Semantics(
                            label: '${trackingName(s, metric)}, $chartUnit',
                            child: _buildMeasurementChart(
                              context,
                              palette,
                              trend,
                              chartUnit,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
                if (records.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(s.trackingEmpty),
                  ),
                for (final record in records)
                  Padding(
                    padding: const EdgeInsets.only(bottom: Dimens.spacing8),
                    child: AppCard(
                      padding: EdgeInsets.zero,
                      child: ListTile(
                        title: Text(trackingName(s, record.name)),
                        subtitle: Text(
                          '${DateFormat.yMd().add_Hm().format(record.date)} · '
                          '${record.value} ${trackingUnit(s, record.unit)}',
                        ),
                        onTap: () => _edit(record),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (!widget.measurements)
                              IconButton(
                                tooltip: 'Pin to Quick Stack',
                                icon: const Icon(
                                  Icons.push_pin_outlined,
                                  size: 20,
                                ),
                                onPressed: () => widget.repository
                                    .addSupplementPreset(
                                      SupplementPreset(
                                        name: record.name,
                                        value: record.value,
                                        unit: record.unit,
                                      ),
                                    ),
                              ),
                            Semantics(
                              identifier: 'tracking-delete',
                              child: IconButton(
                                tooltip: s.trainingDelete,
                                icon: const Icon(Icons.delete_outline),
                                onPressed: () async {
                                  final profile =
                                      widget.repository.db.activeProfileId;
                                  final confirmed = await showDialog<bool>(
                                    context: context,
                                    builder: (c) => AlertDialog(
                                      title: Text(s.trainingDelete),
                                      content: Text(
                                        '${trackingName(s, record.name)} ${record.value} ${trackingUnit(s, record.unit)}',
                                      ),
                                      actions: [
                                        TextButton(
                                          onPressed: () =>
                                              Navigator.pop(c, false),
                                          child: Text(
                                            s.scannerManualEntryCancel,
                                          ),
                                        ),
                                        TextButton(
                                          onPressed: () =>
                                              Navigator.pop(c, true),
                                          child: Text(s.trainingDelete),
                                        ),
                                      ],
                                    ),
                                  );
                                  if (confirmed == true &&
                                      profile ==
                                          widget
                                              .repository
                                              .db
                                              .activeProfileId) {
                                    await _write(
                                      () => widget.repository.delete(record.id),
                                    );
                                  }
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildSupplementQuickStack(
    BuildContext context,
    AppPalette palette,
    S s,
  ) {
    final presets = widget.repository.supplementPresets;
    if (presets.isEmpty) return const SizedBox.shrink();
    final targetDate = _timestampOnDay(widget.day);
    return Padding(
      padding: const EdgeInsets.only(bottom: Dimens.spacing16),
      child: AppCard(
        padding: const EdgeInsets.all(Dimens.spacing12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '1-Tap Daily Stack',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Semantics(
                  identifier: 'tracking-log-all-presets',
                  child: TextButton.icon(
                    onPressed: () => _write(
                      () => widget.repository.logAllPresets(at: targetDate),
                    ),
                    icon: const Icon(Icons.done_all_rounded, size: 18),
                    label: const Text('Log stack'),
                  ),
                ),
              ],
            ),
            Wrap(
              spacing: Dimens.spacing8,
              runSpacing: Dimens.spacing4,
              children: [
                for (final preset in presets)
                  ActionChip(
                    avatar: const Icon(Icons.add_rounded, size: 16),
                    label: Text(
                      '${trackingName(s, preset.name)} ${preset.value.toStringAsFixed(preset.value == preset.value.roundToDouble() ? 0 : 1)} ${trackingUnit(s, preset.unit)}',
                    ),
                    onPressed: () => _write(
                      () => widget.repository.logPreset(preset, at: targetDate),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  DateTime _timestampOnDay(DateTime? target) {
    final now = DateTime.now();
    if (target == null) return now;
    return DateTime(
      target.year,
      target.month,
      target.day,
      now.hour,
      now.minute,
    );
  }

  Widget _buildMeasurementChart(
    BuildContext context,
    AppPalette palette,
    List<TrackingRecord> trend,
    String unit,
  ) {
    final primary = Theme.of(context).colorScheme.primary;
    final spots = <FlSpot>[
      for (var i = 0; i < trend.length; i++)
        FlSpot(
          i.toDouble(),
          double.parse(
            trend[i]
                .displayValue(preferInches: _usesImperialLength)
                .toStringAsFixed(1),
          ),
        ),
    ];
    return LineChart(
      LineChartData(
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          getDrawingHorizontalLine: (_) =>
              FlLine(color: palette.border, strokeWidth: 0.8),
        ),
        borderData: FlBorderData(show: false),
        lineTouchData: LineTouchData(
          touchTooltipData: LineTouchTooltipData(
            getTooltipItems: (touchedSpots) => [
              for (final s in touchedSpots)
                LineTooltipItem(
                  '${DateFormat.yMMMd().format(trend[s.spotIndex].date)}\n'
                  '${s.y.toStringAsFixed(1)} $unit',
                  TextStyle(
                    color: Theme.of(context).colorScheme.onInverseSurface,
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
            ],
          ),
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
              reservedSize: 46,
              getTitlesWidget: (v, _) => Text(
                '${v.toStringAsFixed(0)} $unit',
                style: Theme.of(context).textTheme.labelSmall,
              ),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              interval: (trend.length / 4).ceilToDouble().clamp(1, 30),
              getTitlesWidget: (v, _) {
                final idx = v.round();
                if (idx < 0 || idx >= trend.length) {
                  return const SizedBox.shrink();
                }
                return Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    DateFormat.Md().format(trend[idx].date),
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
            belowBarData: BarAreaData(
              show: true,
              color: primary.withValues(alpha: 0.12),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _write(Future<void> Function() action) async {
    try {
      await action();
    } catch (err, stackTrace) {
      _log.warning('Body tracking write failed', err, stackTrace);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(S.of(context).trackingInvalid)));
      }
    }
  }

  Future<void> _edit([TrackingRecord? existing]) async {
    final profile = widget.repository.db.activeProfileId;
    final record = await showDialog<TrackingRecord>(
      context: context,
      builder: (_) => _EntryDialog(
        measurements: widget.measurements,
        existing: existing,
        day: widget.day,
        preferInches: _usesImperialLength,
      ),
    );
    if (record != null && profile == widget.repository.db.activeProfileId) {
      await _write(() => widget.repository.save(record));
    }
  }
}

class _EntryDialog extends StatefulWidget {
  final bool measurements;
  final TrackingRecord? existing;
  final DateTime? day;
  final bool preferInches;
  const _EntryDialog({
    required this.measurements,
    required this.preferInches,
    this.existing,
    this.day,
  });
  @override
  State<_EntryDialog> createState() => _EntryDialogState();
}

class _EntryDialogState extends State<_EntryDialog> {
  late final bool _initialIsCustomSupplement =
      !widget.measurements &&
      widget.existing != null &&
      !['creatine', 'caffeine'].contains(widget.existing!.name);
  late String name = _initialIsCustomSupplement
      ? 'custom'
      : (widget.existing?.name ?? (widget.measurements ? 'waist' : 'creatine'));
  late String unit =
      widget.existing?.unit ??
      (widget.measurements ? (widget.preferInches ? 'in' : 'cm') : 'g');
  late DateTime date = _initialTimestamp();
  late final quantity = TextEditingController(
    text: widget.existing?.value.toString() ?? '',
  );
  late final custom = TextEditingController(
    text: _initialIsCustomSupplement ? widget.existing!.name : '',
  );
  late bool customMode = _initialIsCustomSupplement;
  String? error;

  DateTime _initialTimestamp() {
    if (widget.existing != null) return widget.existing!.date;
    final now = DateTime.now();
    final d = widget.day;
    if (d == null) return now;
    return DateTime(d.year, d.month, d.day, now.hour, now.minute);
  }

  @override
  void dispose() {
    quantity.dispose();
    custom.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final names = widget.measurements
        ? TrackingRecord.measurements
        : ['creatine', 'caffeine', 'custom'];
    final units = widget.measurements
        ? (name == 'bodyFat' ? ['%'] : ['cm', 'in'])
        : ['g', 'mg', 'mcg', 'mL', 'tablet', 'capsule', 'serving'];
    return AlertDialog(
      title: Text(widget.existing == null ? s.addLabel : s.trainingEdit),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Semantics(
                identifier: 'tracking-name',
                child: DropdownButtonFormField<String>(
                  initialValue: name,
                  isExpanded: true,
                  items: names
                      .map(
                        (m) => DropdownMenuItem(
                          value: m,
                          child: Text(
                            m == 'custom'
                                ? s.trackingCustom
                                : trackingName(s, m),
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => setState(() {
                    name = v!;
                    customMode = name == 'custom';
                    if (widget.measurements) {
                      unit = name == 'bodyFat'
                          ? '%'
                          : (widget.preferInches ? 'in' : 'cm');
                    } else if (name == 'caffeine') {
                      unit = 'mg';
                    } else if (name == 'creatine') {
                      unit = 'g';
                    }
                  }),
                ),
              ),
              Semantics(
                identifier: 'tracking-quantity',
                child: TextField(
                  controller: quantity,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(labelText: s.quantityLabel),
                ),
              ),
              if (customMode)
                Semantics(
                  identifier: 'tracking-custom-name',
                  child: TextField(
                    controller: custom,
                    maxLength: 80,
                    decoration: InputDecoration(labelText: s.profileNameLabel),
                  ),
                ),
              Semantics(
                identifier: 'tracking-unit',
                child: DropdownButtonFormField<String>(
                  key: ValueKey('$name:$unit'),
                  initialValue: unit,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: s.unitLabel),
                  items: units
                      .map(
                        (u) => DropdownMenuItem(
                          value: u,
                          child: Text(trackingUnit(s, u)),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => setState(() => unit = v!),
                ),
              ),
              Wrap(
                spacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  Semantics(
                    identifier: 'tracking-date',
                    child: TextButton.icon(
                      onPressed: () async {
                        final selected = await showDatePicker(
                          context: context,
                          initialDate: date,
                          firstDate: DateTime(1900),
                          lastDate: DateTime.now().add(const Duration(days: 1)),
                        );
                        if (selected != null) {
                          setState(
                            () => date = DateTime(
                              selected.year,
                              selected.month,
                              selected.day,
                              date.hour,
                              date.minute,
                            ),
                          );
                        }
                      },
                      icon: const Icon(Icons.calendar_today_rounded, size: 16),
                      label: Text(DateFormat.yMd().format(date)),
                    ),
                  ),
                  Semantics(
                    identifier: 'tracking-time',
                    child: TextButton.icon(
                      onPressed: () async {
                        final picked = await showTimePicker(
                          context: context,
                          initialTime: TimeOfDay.fromDateTime(date),
                        );
                        if (picked != null) {
                          setState(
                            () => date = DateTime(
                              date.year,
                              date.month,
                              date.day,
                              picked.hour,
                              picked.minute,
                            ),
                          );
                        }
                      },
                      icon: const Icon(Icons.access_time_rounded, size: 16),
                      label: Text(DateFormat.Hm().format(date)),
                    ),
                  ),
                ],
              ),
              if (error != null)
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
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
        Semantics(
          identifier: 'tracking-save',
          child: FilledButton(
            onPressed: () {
              final record = TrackingRecord(
                id: widget.existing?.id ?? const Uuid().v4(),
                kind: widget.measurements ? 'measurement' : 'supplement',
                name: customMode ? custom.text.trim() : name,
                unit: unit,
                value:
                    double.tryParse(quantity.text.replaceAll(',', '.')) ??
                    double.nan,
                date: date,
              );
              try {
                record.validate();
                Navigator.pop(context, record);
              } catch (_) {
                setState(() => error = s.trackingInvalid);
              }
            },
            child: Text(s.buttonSaveLabel),
          ),
        ),
      ],
    );
  }
}
