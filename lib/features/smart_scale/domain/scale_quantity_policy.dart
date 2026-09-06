import 'package:opennutritracker/features/smart_scale/domain/entity/scale_reading.dart';

/// A scale can show zero, a negative value after removing a tared container,
/// or a non-mass unit. None is a valid food quantity. Returning null keeps the
/// existing manual value untouched.
String? mealQuantityFromScale(ScaleReading reading) {
  if (!reading.stable ||
      reading.unit != ScaleUnit.grams ||
      reading.value <= 0) {
    return null;
  }
  return reading.value.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '');
}
