import 'dart:math' as math;
import 'analysis/sleep_scoring_engine.dart';
import 'analysis/regularity_calculator.dart';

/// Pure analysis of locally cached health records. Missing readings remain null.
class WellnessAnalysis {
  static double? mean(Iterable<num> values) {
    final valid = values.where((v) => v.isFinite).toList();
    return valid.isEmpty
        ? null
        : valid.fold(0.0, (sum, value) => sum + value) / valid.length;
  }

  /// Resolve overlapping step writers by choosing the largest rate in each
  /// interval. Source-specific views never add another writer's steps.
  static double steps(List<Map<String, dynamic>> records, int from, int to) {
    final boundaries = <int>{from, to};
    final valid = records.where((r) {
      final start = r['start'] as int;
      final end = r['end'] as int;
      final value = r['value'] as num;
      return end > start &&
          start < to &&
          end > from &&
          value.isFinite &&
          value >= 0;
    }).toList();
    for (final r in valid) {
      boundaries.add(math.max(from, r['start'] as int));
      boundaries.add(math.min(to, r['end'] as int));
    }
    final times = boundaries.toList()..sort();
    var total = 0.0;
    for (var i = 1; i < times.length; i++) {
      var rate = 0.0;
      for (final r in valid) {
        if ((r['start'] as int) < times[i] &&
            (r['end'] as int) > times[i - 1]) {
          rate = math.max(
            rate,
            (r['value'] as num) / ((r['end'] as int) - (r['start'] as int)),
          );
        }
      }
      total += rate * (times[i] - times[i - 1]);
    }
    return total;
  }

  /// Canonical timeline: specific stages override generic asleep records;
  /// awake overrides asleep. One source is chosen before resolving stages.
  static List<Map<String, dynamic>> timeline(
    List<Map<String, dynamic>> records,
    int from,
    int to, {
    String? source,
  }) {
    final valid = records
        .where(
          (r) =>
              (r['end'] as int) > from &&
              (r['start'] as int) < to &&
              (r['end'] as int) > (r['start'] as int),
        )
        .toList();
    if (source == null && valid.isNotEmpty) {
      final coverage = <String, double>{};
      for (final r in valid) {
        final id = r['source'] as String;
        coverage[id] =
            (coverage[id] ?? 0) +
            math.min(to, r['end'] as int) -
            math.max(from, r['start'] as int);
      }
      final ids = coverage.keys.toList()
        ..sort((a, b) {
          final difference = coverage[b]!.compareTo(coverage[a]!);
          return difference == 0 ? a.compareTo(b) : difference;
        });
      source = ids.first;
    }
    final selected = valid.where((r) => r['source'] == source).toList();
    final boundaries = <int>{};
    for (final r in selected) {
      boundaries.add(math.max(from, r['start'] as int));
      boundaries.add(math.min(to, r['end'] as int));
    }
    const priority = {'asleep': 0, 'light': 1, 'deep': 2, 'rem': 3, 'awake': 4};
    final times = boundaries.toList()..sort();
    final result = <Map<String, dynamic>>[];
    for (var i = 1; i < times.length; i++) {
      final covering =
          selected
              .where(
                (r) =>
                    (r['start'] as int) < times[i] &&
                    (r['end'] as int) > times[i - 1],
              )
              .toList()
            ..sort(
              (a, b) => (priority[b['stage']] ?? -1).compareTo(
                priority[a['stage']] ?? -1,
              ),
            );
      if (covering.isEmpty) continue;
      final stage = covering.first['stage'];
      if (result.isNotEmpty &&
          result.last['stage'] == stage &&
          result.last['end'] == times[i - 1]) {
        result.last['end'] = times[i];
      } else {
        result.add({
          'start': times[i - 1],
          'end': times[i],
          'stage': stage,
          'source': source,
        });
      }
    }
    return result;
  }

  static double asleepMinutes(List<Map<String, dynamic>> segments) => segments
      .where((r) => r['stage'] != 'awake')
      .fold(
        0.0,
        (sum, r) => sum + ((r['end'] as int) - (r['start'] as int)) / 60000,
      );

  static Map<String, dynamic> nightPulse(Map<String, dynamic> day) {
    final timeline = (day['timeline'] as List? ?? []).cast<Map>();
    final sleepRecords = timeline.where((r) => r['stage'] != 'awake').toList();
    if (sleepRecords.isEmpty) return {};
    final records = (day['records'] as List? ?? [])
        .cast<Map>()
        .where(
          (r) =>
              r['kind'] == 'pulse' &&
              sleepRecords.any(
                (segment) =>
                    (r['start'] as int) >= (segment['start'] as int) &&
                    (r['start'] as int) < (segment['end'] as int),
              ),
        )
        .map((r) => Map<String, dynamic>.from(r))
        .toList();
    final result = pulse(
      records,
      sleepRecords.first['start'] as int,
      sleepRecords.last['end'] as int,
    );
    return (result['count'] as int? ?? 0) < 5 ? {} : result;
  }

  static List<Map<String, dynamic>> mainSleep(
    List<Map<String, dynamic>> timeline,
  ) {
    final groups = <List<Map<String, dynamic>>>[];
    for (final segment in timeline) {
      if (groups.isEmpty ||
          (segment['start'] as int) - (groups.last.last['end'] as int) >
              90 * 60000) {
        groups.add([]);
      }
      groups.last.add(segment);
    }
    double minutes(List<Map<String, dynamic>> group) => group
        .where((r) => r['stage'] != 'awake')
        .fold(0.0, (sum, r) => sum + (r['end'] as int) - (r['start'] as int));
    groups.sort((a, b) => minutes(b).compareTo(minutes(a)));
    return groups.isEmpty ? [] : groups.first;
  }

  static Map<String, dynamic> withRegularity(
    Map<String, dynamic> sleep,
    List<Map<String, dynamic>> previous,
  ) {
    if (sleep['minutes'] == null) return sleep;
    final nights = <RegularityNightInput>[];
    for (final night in previous) {
      if (night['start'] == null || night['end'] == null) continue;
      final start = DateTime.fromMillisecondsSinceEpoch(night['start'] as int);
      final end = DateTime.fromMillisecondsSinceEpoch(night['end'] as int);
      nights.add(
        RegularityNightInput(
          nightDate: end,
          bedtimeMinutes: start.hour * 60 + start.minute,
          wakeMinutes: end.hour * 60 + end.minute,
        ),
      );
    }
    final regularity = calculateRegularityMetrics(nights);
    final stages = sleep['stages'] as Map;
    final minutes = sleep['minutes'] as num;
    final onset = DateTime.fromMillisecondsSinceEpoch(sleep['start'] as int);
    final score = calculateSleepScore(
      SleepScoringInput(
        durationMinutes: minutes.round(),
        sleepEfficiencyPct: (sleep['efficiency'] as num).toDouble(),
        wasoMinutes: (stages['awake'] as num? ?? 0).round(),
        lightSleepPct: stages['light'] == null
            ? null
            : (stages['light'] as num) / minutes * 100,
        deepSleepPct: stages['deep'] == null
            ? null
            : (stages['deep'] as num) / minutes * 100,
        remSleepPct: stages['rem'] == null
            ? null
            : (stages['rem'] as num) / minutes * 100,
        sleepOnsetHourLocal: onset.hour + onset.minute / 60,
        rollingMidSleepSd: regularity.midSdMinutes == null
            ? null
            : regularity.midSdMinutes! / 60,
        regularityValidDays: regularity.validNights,
      ),
    );
    return {
      ...sleep,
      'score': score.score,
      'completeness': score.completeness,
      'regularityScore': score.regularityScore,
      'regularityMinutes': regularity.regularityMinutes,
    };
  }

  static Map<String, dynamic> sleep(List<Map<String, dynamic>> timeline) {
    if (timeline.isEmpty) return {};
    final stages = <String, double>{};
    for (final r in timeline) {
      final stage = r['stage'] as String;
      stages[stage] =
          (stages[stage] ?? 0) +
          ((r['end'] as int) - (r['start'] as int)) / 60000;
    }
    final asleep = stages.entries
        .where((e) => e.key != 'awake')
        .fold(0.0, (sum, e) => sum + e.value);
    if (asleep <= 0) return {};
    final span =
        ((timeline.last['end'] as int) - (timeline.first['start'] as int)) /
        60000;
    final efficiency = 100 * asleep / span;
    final first =
        timeline.firstWhere((r) => r['stage'] != 'awake')['start'] as int;
    final onset = DateTime.fromMillisecondsSinceEpoch(first);
    final scoring = calculateSleepScore(
      SleepScoringInput(
        durationMinutes: asleep.round(),
        sleepEfficiencyPct: efficiency,
        wasoMinutes: timeline
            .where((r) => r['stage'] == 'awake' && (r['start'] as int) >= first)
            .fold(
              0.0,
              (sum, r) =>
                  sum + ((r['end'] as int) - (r['start'] as int)) / 60000,
            )
            .round(),
        lightSleepPct: stages['light'] == null
            ? null
            : stages['light']! / asleep * 100,
        deepSleepPct: stages['deep'] == null
            ? null
            : stages['deep']! / asleep * 100,
        remSleepPct: stages['rem'] == null
            ? null
            : stages['rem']! / asleep * 100,
        sleepOnsetHourLocal: onset.hour + onset.minute / 60,
      ),
    );
    return {
      'minutes': asleep,
      'stages': stages,
      'efficiency': efficiency,
      'score': scoring.score,
      'completeness': scoring.completeness,
      'durationScore': scoring.durationScore,
      'continuityScore': scoring.continuityScore,
      'depthScore': scoring.architectureScore,
      'timingScore': scoring.timingScore,
      'interruptions': timeline
          .where(
            (r) =>
                r['stage'] == 'awake' &&
                (r['start'] as int) > first &&
                (r['end'] as int) - (r['start'] as int) >= 180000,
          )
          .length,
      'start': timeline.first['start'],
      'end': timeline.last['end'],
    };
  }

  static Map<String, dynamic> pulse(
    List<Map<String, dynamic>> records,
    int from,
    int to,
  ) {
    final grouped = <int, List<double>>{};
    for (final r in records) {
      final time = r['start'] as int;
      final value = (r['value'] as num).toDouble();
      if (time < from ||
          time >= to ||
          !value.isFinite ||
          value < 25 ||
          value > 240) {
        continue;
      }
      (grouped[time] ??= []).add(value);
    }
    final times = grouped.keys.toList()..sort();
    if (times.isEmpty) return {};
    final values = times.map((t) => mean(grouped[t]!)!).toList();
    var weighted = 0.0;
    var duration = 0.0;
    for (var i = 0; i < times.length; i++) {
      // Cap influence at five minutes on either side: an isolated reading
      // must not claim coverage of a whole night or day.
      final start = math.max(
        from,
        math.max(
          times[i] - 300000,
          i == 0 ? from : (times[i - 1] + times[i]) ~/ 2,
        ),
      );
      final end = math.min(
        to,
        math.min(
          times[i] + 300000,
          i == times.length - 1 ? to : (times[i] + times[i + 1]) ~/ 2,
        ),
      );
      final weight = math.max(0, end - start).toDouble();
      weighted += values[i] * weight;
      duration += weight;
    }
    final sorted = values.toList()..sort();
    return {
      'average': duration > 0 ? weighted / duration : mean(values),
      'min': sorted.first,
      'max': sorted.last,
      'count': values.length,
      'coverageMinutes': duration / 60000,
      'samples': [
        for (var i = 0; i < times.length; i++)
          {'start': times[i], 'value': values[i]},
      ],
    };
  }
}
