import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/smart_scale/domain/entity/scale_reading.dart';
import 'package:opennutritracker/features/smart_scale/domain/scale_quantity_policy.dart';

ScaleReading _reading(
  double value, {
  bool stable = true,
  ScaleUnit unit = ScaleUnit.grams,
}) => ScaleReading(
  value: value,
  unit: unit,
  stable: stable,
  timestamp: DateTime.utc(2026),
);

void main() {
  test('applies settled grams without losing the scale decimal', () {
    expect(mealQuantityFromScale(_reading(83.4)), '83.4');
    expect(mealQuantityFromScale(_reading(20)), '20');
  });

  test('does not apply changing, zero, negative, or non-gram readings', () {
    expect(mealQuantityFromScale(_reading(83.4, stable: false)), isNull);
    expect(mealQuantityFromScale(_reading(0)), isNull);
    expect(mealQuantityFromScale(_reading(-3.8)), isNull);
    expect(
      mealQuantityFromScale(_reading(18, unit: ScaleUnit.millilitres)),
      isNull,
    );
  });
}
