import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/smart_scale/domain/ingredient_scale_capture.dart';
import 'package:opennutritracker/features/smart_scale/domain/entity/scale_reading.dart';

void main() {
  final opened = DateTime.utc(2026, 10, 25);
  ScaleReading reading(double grams, int second, {bool stable = true}) =>
      ScaleReading(
        value: grams,
        unit: ScaleUnit.grams,
        stable: stable,
        timestamp: opened.add(Duration(seconds: second)),
      );
  test('a bowl weight cannot be captured before a fresh zero', () {
    final capture = IngredientScaleCapture(opened);
    final food = reading(100, 2);
    expect(capture.capture(food, connected: true, now: food.timestamp), isNull);
    capture.observe(reading(0, -1), connected: true);
    expect(capture.capture(food, connected: true, now: food.timestamp), isNull);
    capture.observe(reading(0, 1), connected: true);
    expect(capture.capture(food, connected: true, now: food.timestamp), 100);
  });
  test(
    'unstable, stale and disconnected readings cannot overwrite quantity',
    () {
      final capture = IngredientScaleCapture(opened);
      capture.observe(reading(0, 1), connected: true);
      final food = reading(100, 2);
      expect(
        capture.capture(
          reading(100, 2, stable: false),
          connected: true,
          now: food.timestamp,
        ),
        isNull,
      );
      expect(
        capture.capture(
          food,
          connected: true,
          now: opened.add(const Duration(seconds: 9)),
        ),
        isNull,
      );
      capture.observe(food, connected: false);
      expect(
        capture.capture(food, connected: true, now: food.timestamp),
        isNull,
      );
    },
  );
  test('a new ingredient requires its own zero', () {
    final capture = IngredientScaleCapture(
      opened.add(const Duration(seconds: 3)),
    );
    final food = reading(200, 4);
    capture.observe(reading(0, 1), connected: true);
    expect(capture.capture(food, connected: true, now: food.timestamp), isNull);
  });
}
