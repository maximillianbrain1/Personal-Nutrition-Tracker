import 'package:opennutritracker/features/smart_scale/domain/entity/scale_reading.dart';

/// Each ingredient requires its own observed zero and a fresh stable reading.
class IngredientScaleCapture {
  final DateTime openedAt;
  bool _sawZero = false;
  IngredientScaleCapture(this.openedAt);

  void observe(ScaleReading? reading, {required bool connected}) {
    if (!connected) {
      _sawZero = false;
      return;
    }
    if (reading != null &&
        reading.timestamp.isAfter(openedAt) &&
        reading.unit == ScaleUnit.grams &&
        reading.stable &&
        reading.value == 0) {
      _sawZero = true;
    }
  }

  double? capture(
    ScaleReading? reading, {
    required bool connected,
    required DateTime now,
  }) {
    if (!_sawZero ||
        !connected ||
        reading == null ||
        !reading.timestamp.isAfter(openedAt) ||
        now.difference(reading.timestamp).isNegative ||
        now.difference(reading.timestamp) > const Duration(seconds: 5) ||
        reading.unit != ScaleUnit.grams ||
        !reading.stable ||
        !reading.value.isFinite ||
        reading.value <= 0 ||
        reading.value > 10000) {
      return null;
    }
    return reading.value;
  }
}
