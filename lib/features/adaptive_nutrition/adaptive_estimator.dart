// Adapted conceptually 2026-10-25 from Train Libre's Bayesian observation and
// rate trajectory models (rfivesix/train-libre), GPL-3.0. This implementation
// uses a 14-day window supporting partial day coverage (>=10 complete days).
import 'dart:math' as math;

class NutritionObservation {
  final DateTime day;
  final double? calories, weightKg;
  final bool complete;
  const NutritionObservation(
    this.day, {
    this.calories,
    this.weightKg,
    this.complete = false,
  });
}

class AdaptiveEstimate {
  final double maintenance, uncertainty95, weeklyRateKg;
  final int completeDays, weightDays;
  const AdaptiveEstimate(
    this.maintenance,
    this.uncertainty95,
    this.weeklyRateKg,
    this.completeDays,
    this.weightDays,
  );

  /// Review changes are intentionally gradual; the energy balance conversion
  /// is an approximate model and includes uncertainty, not measured metabolism.
  double target({
    required double current,
    required double adjustment,
    required double minimum,
  }) => (maintenance + adjustment)
      .clamp(current - 100, current + 100)
      .clamp(minimum, 6000)
      .roundToDouble();
}

class AdaptiveEstimator {
  static const int windowDays = 14;
  static const int minCompleteDays = 10;
  static const int minWeightDays = 5;
  static const int minWeightSpanDays = 7;

  static AdaptiveEstimate? estimate(
    List<NutritionObservation> input, {
    required double formulaPrior,
  }) {
    if (!formulaPrior.isFinite ||
        formulaPrior < 500 ||
        formulaPrior > 8000 ||
        input.length != windowDays) {
      return null;
    }
    final days = input.toList()..sort((a, b) => a.day.compareTo(b.day));
    double index(DateTime d) =>
        DateTime.utc(d.year, d.month, d.day).millisecondsSinceEpoch / 86400000;
    final first = index(days.first.day);
    final completeIntakeDays = <NutritionObservation>[];
    for (var i = 0; i < days.length; i++) {
      final d = days[i];
      if (index(d.day) - first != i) return null;
      if (d.complete) {
        if (d.calories == null ||
            !d.calories!.isFinite ||
            d.calories! <= 0 ||
            d.calories! > 15000) {
          return null;
        }
        completeIntakeDays.add(d);
      }
    }
    if (completeIntakeDays.length < minCompleteDays) {
      return null;
    }
    final weights = days
        .where(
          (d) =>
              d.weightKg != null &&
              d.weightKg!.isFinite &&
              d.weightKg! >= 20 &&
              d.weightKg! <= 500,
        )
        .toList();
    if (weights.length < minWeightDays ||
        index(weights.last.day) - index(weights.first.day) <
            minWeightSpanDays) {
      return null;
    }
    final xs = weights.map((d) => index(d.day) - first).toList();
    final ys = weights.map((d) => d.weightKg!).toList();
    double mean(List<double> v) => v.reduce((a, b) => a + b) / v.length;
    final x = mean(xs), y = mean(ys);
    var sxx = 0.0, sxy = 0.0;
    for (var i = 0; i < xs.length; i++) {
      sxx += math.pow(xs[i] - x, 2);
      sxy += (xs[i] - x) * (ys[i] - y);
    }
    if (sxx <= 0) return null;
    final slope = sxy / sxx;
    // Abrupt changes usually contain fluid/measurement noise; abstain.
    if (!slope.isFinite || (slope * 7).abs() > 1.5) return null;
    var residual = 0.0;
    for (var i = 0; i < xs.length; i++) {
      residual += math.pow(ys[i] - (y + slope * (xs[i] - x)), 2);
    }
    final intake = mean(completeIntakeDays.map((d) => d.calories!).toList());
    final observed = intake - slope * 7700;
    if (!observed.isFinite || observed < 500 || observed > 8000) return null;
    // Scale intake variance smoothly when 1-4 days in the 14-day window were
    // skipped; at 14/14 days coverageFactor == 1.0 (exact parity).
    final coverageFactor = windowDays / completeIntakeDays.length;
    final observationVariance =
        math.pow(math.max(intake * 0.15, 200), 2) * coverageFactor +
        (residual / math.max(1, weights.length - 2) / sxx) * 7700 * 7700 +
        math.pow(slope * 7700 * 0.25, 2);
    const priorVariance = 400.0 * 400.0;
    final variance = 1 / (1 / priorVariance + 1 / observationVariance);
    final posterior =
        variance *
        (formulaPrior / priorVariance + observed / observationVariance);
    final interval = 1.96 * math.sqrt(variance);
    if (interval > 700) return null;
    return AdaptiveEstimate(
      posterior,
      interval,
      slope * 7,
      completeIntakeDays.length,
      weights.length,
    );
  }
}
