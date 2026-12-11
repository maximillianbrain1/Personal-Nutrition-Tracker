import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/adaptive_nutrition/adaptive_estimator.dart';

void main() {
  List<NutritionObservation> window({
    double calories = 2500,
    double slope = 0,
    bool complete = true,
  }) => List.generate(
    14,
    (i) => NutritionObservation(
      DateTime(2026, 10, i + 1),
      calories: calories,
      weightKg: 80 + i * slope,
      complete: complete,
    ),
  );
  test(
    'stable weight gives bounded Bayesian maintenance estimate and interval',
    () {
      final result = AdaptiveEstimator.estimate(window(), formulaPrior: 2400)!;
      expect(result.maintenance, inInclusiveRange(2400, 2500));
      expect(result.uncertainty95, inInclusiveRange(300, 700));
      expect(result.weeklyRateKg, closeTo(0, 1e-8));
      expect(result.target(current: 2200, adjustment: 0, minimum: 1500), 2300);
    },
  );
  test('energy deficit inference and weekly target bounds', () {
    final result = AdaptiveEstimator.estimate(
      window(calories: 2200, slope: -0.05),
      formulaPrior: 2500,
    )!;
    expect(result.maintenance, greaterThan(2500));
    expect(result.weeklyRateKg, closeTo(-0.35, 1e-8));
    expect(result.target(current: 2600, adjustment: -500, minimum: 1500), 2500);
  });
  test('missing intake and unconfirmed days never imply zero', () {
    expect(
      AdaptiveEstimator.estimate(window(complete: false), formulaPrior: 2400),
      isNull,
    );
    final days = window();
    days[4] = NutritionObservation(days[4].day, weightKg: 80, complete: true);
    expect(AdaptiveEstimator.estimate(days, formulaPrior: 2400), isNull);
  });
  test(
    'invalid data, duplicate days, sparse weights and noisy changes abstain',
    () {
      for (final calories in [0.0, -100.0, double.nan, double.infinity]) {
        expect(
          AdaptiveEstimator.estimate(
            window(calories: calories),
            formulaPrior: 2400,
          ),
          isNull,
        );
      }
      expect(
        AdaptiveEstimator.estimate(window(slope: 1), formulaPrior: 2400),
        isNull,
      );
      final duplicates = window();
      duplicates[1] = duplicates[0];
      expect(
        AdaptiveEstimator.estimate(duplicates, formulaPrior: 2400),
        isNull,
      );
      final sparse = window()
          .map(
            (d) => NutritionObservation(
              d.day,
              calories: d.calories,
              complete: true,
            ),
          )
          .toList();
      expect(AdaptiveEstimator.estimate(sparse, formulaPrior: 2400), isNull);
      expect(
        AdaptiveEstimator.estimate(
          window().take(13).toList(),
          formulaPrior: 2400,
        ),
        isNull,
      );
    },
  );
  test(
    'calendar days across DST are independent of elapsed midnight hours',
    () {
      final days = List.generate(
        14,
        (i) => NutritionObservation(
          DateTime(2026, 10, 26 + i),
          calories: 2500,
          weightKg: 80,
          complete: true,
        ),
      );
      expect(AdaptiveEstimator.estimate(days, formulaPrior: 2500), isNotNull);
    },
  );
  test(
    'tolerates up to 4 skipped food days and 5+ weigh-ins with wider uncertainty',
    () {
      final full = AdaptiveEstimator.estimate(window(), formulaPrior: 2400)!;
      final partialDays = List.generate(
        14,
        (i) => NutritionObservation(
          DateTime(2026, 10, i + 1),
          calories: i < 3 ? null : 2500,
          weightKg: i.isEven ? 80.0 : null,
          complete: i >= 3,
        ),
      );
      final partial = AdaptiveEstimator.estimate(
        partialDays,
        formulaPrior: 2400,
      );
      expect(partial, isNotNull);
      expect(partial!.completeDays, 11);
      expect(partial.uncertainty95, greaterThan(full.uncertainty95));
    },
  );
}
