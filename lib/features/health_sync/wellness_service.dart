import 'dart:io';

import 'package:health/health.dart';
import 'package:opennutritracker/core/data/data_source/health/health_package_service.dart';
import 'package:opennutritracker/features/health_sync/wellness_analysis.dart';

/// Read-only wearable metrics. The phone's health store owns source priority
/// for steps; sleep intervals are unioned so stages and duplicate writers do
/// not count the same minute twice.
class WellnessService {
  final Health health;
  WellnessService(this.health);

  List<HealthDataType> get types => [
    HealthDataType.STEPS,
    HealthDataType.WEIGHT,
    HealthDataType.HEART_RATE,
    HealthDataType.RESTING_HEART_RATE,
    HealthDataType.SLEEP_ASLEEP,
    HealthDataType.SLEEP_LIGHT,
    HealthDataType.SLEEP_DEEP,
    HealthDataType.SLEEP_REM,
    HealthDataType.SLEEP_AWAKE,
  ];

  Future<bool> requestAccess() async {
    if (!Platform.isIOS && !Platform.isAndroid) return false;
    await health.configure();
    if (!await health.isHealthConnectAvailable()) return false;
    return health.requestAuthorization(
      types,
      permissions: List.filled(types.length, HealthDataAccess.READ),
    );
  }

  Future<Map<String, dynamic>> readDay(DateTime day, DateTime now) async {
    await health.configure();
    final next = DateTime(day.year, day.month, day.day + 1);
    final end = next.isAfter(now) ? now : next;
    final points = <HealthDataPoint>[];
    final unavailable = <String>[];
    // Android allows individual categories to be declined or revoked. Query
    // independently so a missing weight grant cannot hide sleep or heart rate.
    for (final type in types) {
      if (await health.hasPermissions(
            [type],
            permissions: [HealthDataAccess.READ],
          ) ==
          false) {
        unavailable.add(type.name);
        continue;
      }
      points.addAll(
        await health.getHealthDataFromTypes(
          types: [type],
          startTime:
              (type.name.startsWith('SLEEP_') ||
                  type == HealthDataType.HEART_RATE)
              ? DateTime(day.year, day.month, day.day - 1, 12)
              : day,
          endTime: end,
        ),
      );
    }
    final canReadSteps = await health.hasPermissions(
      [HealthDataType.STEPS],
      permissions: [HealthDataAccess.READ],
    );
    final steps = canReadSteps == false
        ? null
        : await health.getTotalStepsInInterval(day, end);
    points.removeWhere((point) => isOwnHealthSource(point.sourceId));
    final result = summarize(points, day, end);
    result['steps'] = steps;
    result['unavailable'] = unavailable;
    final records = recordsFromPoints(points);
    result['records'] = records;
    final nightStart = DateTime(day.year, day.month, day.day - 1, 12);
    final nightEnd = DateTime(day.year, day.month, day.day, 12);
    final allTimeline = WellnessAnalysis.timeline(
      records.where((r) => r['kind'] == 'sleep').toList(),
      nightStart.millisecondsSinceEpoch,
      (nightEnd.isAfter(now) ? now : nightEnd).millisecondsSinceEpoch,
    );
    final timeline = WellnessAnalysis.mainSleep(allTimeline);
    result['napMinutes'] =
        WellnessAnalysis.asleepMinutes(allTimeline) -
        WellnessAnalysis.asleepMinutes(timeline);
    result['timeline'] = timeline;
    result['sleep'] = WellnessAnalysis.sleep(timeline);
    final pulse = WellnessAnalysis.pulse(
      records.where((r) => r['kind'] == 'pulse').toList(),
      day.millisecondsSinceEpoch,
      end.millisecondsSinceEpoch,
    );
    result['pulse'] = pulse;
    result['heartRate'] = pulse['average'];
    result['stepHours'] = [
      for (var hour = 0; hour < 24; hour++)
        WellnessAnalysis.steps(
          records.where((r) => r['kind'] == 'steps').toList(),
          DateTime(day.year, day.month, day.day, hour).millisecondsSinceEpoch,
          DateTime(
            day.year,
            day.month,
            day.day,
            hour + 1,
          ).millisecondsSinceEpoch,
        ),
    ];
    return result;
  }

  static List<Map<String, dynamic>> recordsFromPoints(
    List<HealthDataPoint> points,
  ) {
    final seen = <String>{};
    const sleepStages = {
      HealthDataType.SLEEP_ASLEEP: 'asleep',
      HealthDataType.SLEEP_LIGHT: 'light',
      HealthDataType.SLEEP_DEEP: 'deep',
      HealthDataType.SLEEP_REM: 'rem',
      HealthDataType.SLEEP_AWAKE: 'awake',
    };
    return [
      for (final point in points)
        if ((point.type != HealthDataType.WEIGHT ||
                point.unit == HealthDataUnit.KILOGRAM) &&
            seen.add('${point.sourceId}:${point.uuid}') &&
            (sleepStages.containsKey(point.type) ||
                (point.value is NumericHealthValue &&
                    (point.value as NumericHealthValue).numericValue.isFinite &&
                    (point.value as NumericHealthValue).numericValue >= 0)))
          {
            'id': point.uuid,
            'source': point.sourceId,
            'sourceName': point.sourceName,
            'start': point.dateFrom.millisecondsSinceEpoch,
            'end': point.dateTo.millisecondsSinceEpoch,
            'kind': sleepStages.containsKey(point.type)
                ? 'sleep'
                : point.type == HealthDataType.STEPS
                ? 'steps'
                : point.type == HealthDataType.HEART_RATE
                ? 'pulse'
                : point.type == HealthDataType.WEIGHT
                ? 'weight'
                : 'resting',
            if (sleepStages.containsKey(point.type))
              'stage': sleepStages[point.type],
            if (point.value is NumericHealthValue)
              'value': (point.value as NumericHealthValue).numericValue.isFinite
                  ? (point.value as NumericHealthValue).numericValue
                  : 0,
          },
    ];
  }

  static Map<String, dynamic> summarize(
    List<HealthDataPoint> points,
    DateTime from,
    DateTime to,
  ) {
    final sleep = <(DateTime, DateTime)>[];
    final heart = <double>[];
    final resting = <double>[];
    HealthDataPoint? weight;
    final sources = <String>{};
    for (final point in points.toSet()) {
      if (!point.dateFrom.isBefore(to) || !point.dateTo.isAfter(from)) {
        // Instant measurements may have equal start and end timestamps.
        if (point.dateFrom.isBefore(from) || !point.dateFrom.isBefore(to)) {
          continue;
        }
      }
      sources.add(point.sourceName);
      if (const {
        HealthDataType.SLEEP_ASLEEP,
        HealthDataType.SLEEP_LIGHT,
        HealthDataType.SLEEP_DEEP,
        HealthDataType.SLEEP_REM,
      }.contains(point.type)) {
        final start = point.dateFrom.isBefore(from) ? from : point.dateFrom;
        final end = point.dateTo.isAfter(to) ? to : point.dateTo;
        if (end.isAfter(start)) sleep.add((start, end));
      }
      final value = point.value;
      if (value is! NumericHealthValue) continue;
      final number = value.numericValue.toDouble();
      if (!number.isFinite || number <= 0) continue;
      if (point.type == HealthDataType.HEART_RATE) heart.add(number);
      if (point.type == HealthDataType.RESTING_HEART_RATE) resting.add(number);
      if (point.type == HealthDataType.WEIGHT &&
          point.unit == HealthDataUnit.KILOGRAM &&
          (weight == null || point.dateFrom.isAfter(weight.dateFrom))) {
        weight = point;
      }
    }
    sleep.sort((a, b) => a.$1.compareTo(b.$1));
    DateTime? start;
    DateTime? end;
    var micros = 0;
    for (final interval in sleep) {
      if (end == null || interval.$1.isAfter(end)) {
        if (end != null) micros += end.difference(start!).inMicroseconds;
        start = interval.$1;
        end = interval.$2;
      } else if (interval.$2.isAfter(end)) {
        end = interval.$2;
      }
    }
    if (end != null) micros += end.difference(start!).inMicroseconds;
    double? average(List<double> values) =>
        values.isEmpty ? null : values.reduce((a, b) => a + b) / values.length;
    return {
      'day': from.toIso8601String(),
      'sleepMinutes': sleep.isEmpty ? null : micros / 60000000,
      'heartRate': average(heart),
      'restingHeartRate': average(resting),
      'weightKg': weight == null
          ? null
          : (weight.value as NumericHealthValue).numericValue.toDouble(),
      'sources': sources.toList()..sort(),
    };
  }
}
