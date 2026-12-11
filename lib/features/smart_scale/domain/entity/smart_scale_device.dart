import 'dart:typed_data';

import 'package:equatable/equatable.dart';

enum ScaleProtocol {
  cosori,
  gattWeightScale,
  decent,
  acaia,
  genericBle;

  bool get supportsFoodDisplay => this == ScaleProtocol.cosori;

  String get displayLabel => switch (this) {
    ScaleProtocol.cosori => 'COSORI Nutrition Scale',
    ScaleProtocol.gattWeightScale => 'Bluetooth GATT Weight Scale',
    ScaleProtocol.decent => 'Decent Scale',
    ScaleProtocol.acaia => 'Acaia Scale',
    ScaleProtocol.genericBle => 'BLE Kitchen Scale',
  };
}

class SmartScaleDevice extends Equatable {
  final String id;
  final String name;
  final int? rssi;
  final Uint8List addressBytes;
  final ScaleProtocol protocol;

  const SmartScaleDevice({
    required this.id,
    required this.name,
    required this.addressBytes,
    this.rssi,
    this.protocol = ScaleProtocol.cosori,
  });

  bool get supportsFoodDisplay => protocol.supportsFoodDisplay;

  @override
  List<Object?> get props => [id, name, rssi, addressBytes.toList(), protocol];
}
