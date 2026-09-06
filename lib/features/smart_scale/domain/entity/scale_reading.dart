import 'package:equatable/equatable.dart';

enum ScaleUnit { grams, millilitres, fluidOunces }

class ScaleReading extends Equatable {
  final double value;
  final ScaleUnit unit;
  final bool stable;
  final DateTime timestamp;
  final int? batteryPercent;
  final bool? tared;

  const ScaleReading({
    required this.value,
    required this.unit,
    required this.stable,
    required this.timestamp,
    this.batteryPercent,
    this.tared,
  });

  double? get grams => unit == ScaleUnit.grams ? value : null;

  @override
  List<Object?> get props => [
    value,
    unit,
    stable,
    timestamp,
    batteryPercent,
    tared,
  ];
}
