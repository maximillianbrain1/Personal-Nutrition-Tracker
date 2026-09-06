import 'dart:typed_data';

import 'package:equatable/equatable.dart';

class SmartScaleDevice extends Equatable {
  final String id;
  final String name;
  final int? rssi;
  final Uint8List addressBytes;

  const SmartScaleDevice({
    required this.id,
    required this.name,
    required this.addressBytes,
    this.rssi,
  });

  @override
  List<Object?> get props => [id, name, rssi, addressBytes.toList()];
}
