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

  test('extractScaleQuantity supports ml, fl oz, container tare, and reverse weighing', () {
    final ml = extractScaleQuantity(
      _reading(250, unit: ScaleUnit.millilitres),
    );
    expect(ml?.value, 250);
    expect(ml?.unit, ScaleUnit.millilitres);

    final flOz = extractScaleQuantity(
      _reading(6.5, unit: ScaleUnit.fluidOunces),
    );
    expect(flOz?.value, 6.5);
    expect(flOz?.unitSymbol, 'fl oz');

    final potNet = extractScaleQuantity(
      _reading(3050),
      containerTareGrams: 2410,
    );
    expect(potNet?.value, 640);
    expect(potNet?.isReverseDelta, isFalse);

    final scooped = extractScaleQuantity(
      _reading(-32.5),
      reverseMode: true,
    );
    expect(scooped?.value, 32.5);
    expect(scooped?.isReverseDelta, isTrue);
  });
}
