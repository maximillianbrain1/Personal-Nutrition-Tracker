import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/body_tracking/tracking_repository.dart';
import 'package:opennutritracker/generated/l10n.dart';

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
        return Semantics(
          identifier: measurements
              ? 'profile-measurements'
              : 'diary-supplements',
          child: ListTile(
            leading: Icon(
              measurements ? Icons.straighten : Icons.medication_outlined,
            ),
            title: Text(
              measurements ? s.trackingMeasurements : s.trackingSupplements,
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
                  ),
            trailing: const Icon(Icons.chevron_right),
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
  String metric = 'waist';
  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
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
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: SizedBox(
                        height: 180,
                        child: Semantics(
                          label:
                              '${trackingName(s, metric)}, ${metric == 'bodyFat' ? '%' : 'cm'}',
                          child: LineChart(
                            LineChartData(
                              lineBarsData: [
                                LineChartBarData(
                                  spots: [
                                    for (final r in trend)
                                      FlSpot(
                                        r.date.millisecondsSinceEpoch /
                                            86400000,
                                        r.canonicalValue,
                                      ),
                                  ],
                                  isCurved: false,
                                ),
                              ],
                              titlesData: const FlTitlesData(show: false),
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
                  Card(
                    child: ListTile(
                      title: Text(trackingName(s, record.name)),
                      subtitle: Text(
                        '${DateFormat.yMd().add_Hm().format(record.date)}\n${record.value} ${trackingUnit(s, record.unit)}',
                      ),
                      isThreeLine: true,
                      onTap: () => _edit(record),
                      trailing: Semantics(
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
                                    onPressed: () => Navigator.pop(c, false),
                                    child: Text(s.scannerManualEntryCancel),
                                  ),
                                  TextButton(
                                    onPressed: () => Navigator.pop(c, true),
                                    child: Text(s.trainingDelete),
                                  ),
                                ],
                              ),
                            );
                            if (confirmed == true &&
                                profile ==
                                    widget.repository.db.activeProfileId) {
                              await _write(
                                () => widget.repository.delete(record.id),
                              );
                            }
                          },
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

  Future<void> _write(Future<void> Function() action) async {
    try {
      await action();
    } catch (_) {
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
  const _EntryDialog({required this.measurements, this.existing, this.day});
  @override
  State<_EntryDialog> createState() => _EntryDialogState();
}

class _EntryDialogState extends State<_EntryDialog> {
  late String name =
      widget.existing?.name ?? (widget.measurements ? 'waist' : 'creatine');
  late String unit =
      widget.existing?.unit ?? (widget.measurements ? 'cm' : 'g');
  late DateTime date = widget.existing?.date ?? widget.day ?? DateTime.now();
  late final quantity = TextEditingController(
    text: widget.existing?.value.toString() ?? '',
  );
  late final custom = TextEditingController(text: widget.existing?.name ?? '');
  bool customMode = false;
  String? error;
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
        : [
            'creatine',
            'caffeine',
            'custom',
            if (!['creatine', 'caffeine'].contains(name) && name != 'custom')
              name,
          ];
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
                      unit = name == 'bodyFat' ? '%' : 'cm';
                    } else if (name == 'caffeine') {
                      unit = 'mg';
                    }
                  }),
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
                identifier: 'tracking-quantity',
                child: TextField(
                  controller: quantity,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(labelText: s.quantityLabel),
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
                      .map((u) => DropdownMenuItem(value: u, child: Text(trackingUnit(s, u))))
                      .toList(),
                  onChanged: (v) => setState(() => unit = v!),
                ),
              ),
              Semantics(
                identifier: 'tracking-date',
                child: TextButton(
                  onPressed: () async {
                    final selected = await showDatePicker(
                      context: context,
                      initialDate: date,
                      firstDate: DateTime(1900),
                      lastDate: DateTime.now(),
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
                  child: Text(DateFormat.yMd().format(date)),
                ),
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
