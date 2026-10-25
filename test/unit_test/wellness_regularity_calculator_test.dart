// Train Libre algorithm regression tests, GPL-3.0; see docs/wearable-health-parity.md.
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/health_sync/analysis/regularity_calculator.dart';

void main() {
  test('returns insufficient-data state with fewer than 3 nights', () {
    final result = calculateRegularityMetrics([
      RegularityNightInput(
        nightDate: DateTime.utc(2026, 3, 1),
        bedtimeMinutes: 23 * 60,
        wakeMinutes: 7 * 60,
      ),
      RegularityNightInput(
        nightDate: DateTime.utc(2026, 3, 2),
        bedtimeMinutes: 23 * 60 + 30,
        wakeMinutes: 7 * 60 + 15,
      ),
    ]);
    expect(result.state, RegularityDataState.insufficientData);
    expect(result.regularityMinutes, isNull);
  });

  test('handles midnight wrap and partial state with 3-6 nights', () {
    final result = calculateRegularityMetrics([
      RegularityNightInput(
        nightDate: DateTime.utc(2026, 3, 1),
        bedtimeMinutes: 23 * 60 + 30,
        wakeMinutes: 6 * 60 + 30,
      ),
      RegularityNightInput(
        nightDate: DateTime.utc(2026, 3, 2),
        bedtimeMinutes: 15,
        wakeMinutes: 6 * 60 + 20,
      ),
      RegularityNightInput(
        nightDate: DateTime.utc(2026, 3, 3),
        bedtimeMinutes: 23 * 60 + 50,
        wakeMinutes: 6 * 60 + 40,
      ),
    ]);
    expect(result.state, RegularityDataState.partialLowConfidence);
    expect(result.averageBedtimeMinutes, isNotNull);
    expect(result.regularityMinutes, isNotNull);
  });
  test('identical 07:00 wake times never produce NaN from rounding', () {
    final result = calculateRegularityMetrics(
      List.generate(
        7,
        (i) => RegularityNightInput(
          nightDate: DateTime(2026, 10, 19 + i),
          bedtimeMinutes: 23 * 60,
          wakeMinutes: 7 * 60,
        ),
      ),
    );
    expect(result.regularityMinutes, closeTo(0, .001));
    expect(result.wakeSdMinutes!.isFinite, isTrue);
    expect(result.bedSdMinutes!.isFinite, isTrue);
  });
}
