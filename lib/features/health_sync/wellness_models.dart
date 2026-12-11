/// Strongly typed domain projections over persisted Wellness snapshots.
class WellnessSleepSummary {
  final double minutes;
  final double? deepMinutes;
  final double? remMinutes;
  final double? coreMinutes;
  final double? awakeMinutes;
  final int? score;

  const WellnessSleepSummary({
    required this.minutes,
    this.deepMinutes,
    this.remMinutes,
    this.coreMinutes,
    this.awakeMinutes,
    this.score,
  });

  factory WellnessSleepSummary.fromMap(Map<dynamic, dynamic> raw) =>
      WellnessSleepSummary(
        minutes: (raw['minutes'] as num? ?? 0).toDouble(),
        deepMinutes: (raw['deep'] as num?)?.toDouble(),
        remMinutes: (raw['rem'] as num?)?.toDouble(),
        coreMinutes: (raw['core'] as num?)?.toDouble(),
        awakeMinutes: (raw['awake'] as num?)?.toDouble(),
        score: (raw['score'] as num?)?.round(),
      );
}

class WellnessPulseSummary {
  final double? average;
  final double? min;
  final double? max;

  const WellnessPulseSummary({this.average, this.min, this.max});

  factory WellnessPulseSummary.fromMap(Map<dynamic, dynamic> raw) =>
      WellnessPulseSummary(
        average: (raw['average'] as num?)?.toDouble(),
        min: (raw['min'] as num?)?.toDouble(),
        max: (raw['max'] as num?)?.toDouble(),
      );
}

class WellnessDaySnapshot {
  final DateTime date;
  final int? steps;
  final List<double> stepHours;
  final WellnessSleepSummary? sleep;
  final double? napMinutes;
  final double? heartRate;
  final double? restingHeartRate;
  final WellnessPulseSummary? pulse;
  final double? weightKg;
  final Map<String, dynamic> raw;

  const WellnessDaySnapshot({
    required this.date,
    required this.raw,
    this.steps,
    this.stepHours = const [],
    this.sleep,
    this.napMinutes,
    this.heartRate,
    this.restingHeartRate,
    this.pulse,
    this.weightKg,
  });

  factory WellnessDaySnapshot.fromMap(Map<String, dynamic> map) {
    final dayStr = map['day'] as String?;
    final sleepRaw = map['sleep'];
    final pulseRaw = map['pulse'];
    final hoursRaw = map['stepHours'] as List?;
    return WellnessDaySnapshot(
      date: dayStr != null ? DateTime.parse(dayStr) : DateTime.now(),
      raw: map,
      steps: (map['steps'] as num?)?.round(),
      stepHours: hoursRaw == null
          ? const []
          : hoursRaw.map((e) => (e as num).toDouble()).toList(growable: false),
      sleep: sleepRaw is Map && sleepRaw['minutes'] != null
          ? WellnessSleepSummary.fromMap(sleepRaw)
          : null,
      napMinutes: (map['napMinutes'] as num?)?.toDouble(),
      heartRate: (map['heartRate'] as num?)?.toDouble(),
      restingHeartRate: (map['restingHeartRate'] as num?)?.toDouble(),
      pulse: pulseRaw is Map ? WellnessPulseSummary.fromMap(pulseRaw) : null,
      weightKg: (map['weightKg'] as num?)?.toDouble(),
    );
  }
}
