import 'package:equatable/equatable.dart';
import 'package:opennutritracker/features/smart_scale/domain/entity/scale_reading.dart';

class ScaleCapturedQuantity extends Equatable {
  final double value;
  final ScaleUnit unit;
  final bool isReverseDelta;

  const ScaleCapturedQuantity({
    required this.value,
    required this.unit,
    this.isReverseDelta = false,
  });

  String get formattedValue =>
      value.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '');

  String get unitSymbol => switch (unit) {
    ScaleUnit.grams => 'g',
    ScaleUnit.millilitres => 'ml',
    ScaleUnit.fluidOunces => 'fl oz',
  };

  @override
  List<Object?> get props => [value, unit, isReverseDelta];
}

/// Extracts a usable food quantity from a stable [ScaleReading], supporting
/// `g`, `ml`, and `fl oz`, optional container/pot tare subtraction, and
/// reverse weighing (scooping out of a tared jar or pot -> negative delta).
ScaleCapturedQuantity? extractScaleQuantity(
  ScaleReading reading, {
  bool reverseMode = false,
  double containerTareGrams = 0,
}) {
  if (!reading.stable) return null;

  if (reverseMode && reading.value < 0) {
    final removed = double.parse(reading.value.abs().toStringAsFixed(1));
    if (removed <= 0) return null;
    return ScaleCapturedQuantity(
      value: removed,
      unit: reading.unit,
      isReverseDelta: true,
    );
  }

  final tareOffset =
      (containerTareGrams > 0 &&
          (reading.unit == ScaleUnit.grams ||
              reading.unit == ScaleUnit.millilitres))
      ? containerTareGrams
      : 0.0;
  final net = double.parse((reading.value - tareOffset).toStringAsFixed(1));
  if (net <= 0) return null;

  return ScaleCapturedQuantity(
    value: net,
    unit: reading.unit,
    isReverseDelta: false,
  );
}

/// Backwards-compatible grams-only helper used by existing tests and callers.
String? mealQuantityFromScale(
  ScaleReading reading, {
  bool reverseMode = false,
  double containerTareGrams = 0,
  bool allowLiquidUnits = false,
}) {
  if (!allowLiquidUnits && reading.unit != ScaleUnit.grams) {
    return null;
  }
  final captured = extractScaleQuantity(
    reading,
    reverseMode: reverseMode,
    containerTareGrams: containerTareGrams,
  );
  return captured?.formattedValue;
}
