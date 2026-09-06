import 'dart:typed_data';

import 'package:opennutritracker/features/smart_scale/domain/entity/scale_reading.dart';

class CosoriFrame {
  final int flags;
  final int sequence;
  final int opcode;
  final int channel;
  final Uint8List payload;

  const CosoriFrame({
    required this.flags,
    required this.sequence,
    required this.opcode,
    required this.channel,
    required this.payload,
  });
}

class CosoriFrameReassembler {
  final List<int> _buffer = [];

  List<CosoriFrame> add(List<int> bytes) {
    _buffer.addAll(bytes);
    final frames = <CosoriFrame>[];
    while (_buffer.isNotEmpty) {
      if (_buffer.first != 0xa5) {
        _buffer.clear();
        throw const FormatException(
          'COSORI stream is not aligned to an A5 frame',
        );
      }
      if (_buffer.length < 5) break;
      final size = _buffer[3] | (_buffer[4] << 8);
      final total = size + 6;
      if (total < 11 || total > 4096) {
        _buffer.clear();
        throw const FormatException('Invalid COSORI frame size');
      }
      if (_buffer.length < total) break;
      final raw = Uint8List.fromList(_buffer.sublist(0, total));
      _buffer.removeRange(0, total);
      frames.add(parseCosoriFrame(raw));
    }
    return frames;
  }
}

CosoriFrame parseCosoriFrame(Uint8List raw) {
  if (raw.length < 11 || raw[0] != 0xa5) {
    throw const FormatException('Invalid COSORI A5 header');
  }
  if ((raw[3] | (raw[4] << 8)) + 6 != raw.length) {
    throw const FormatException('COSORI frame length mismatch');
  }
  if (raw.fold<int>(0, (sum, byte) => sum + byte) & 0xff != 0xff) {
    throw const FormatException('COSORI frame checksum mismatch');
  }
  if (raw[6] != 1 || raw[9] != 0) {
    throw const FormatException('Unsupported COSORI envelope version');
  }
  return CosoriFrame(
    flags: raw[1],
    sequence: raw[2],
    opcode: raw[7] | (raw[8] << 8),
    channel: raw[10],
    payload: Uint8List.sublistView(raw, 11),
  );
}

Uint8List buildCosoriFrame({
  required int sequence,
  required int opcode,
  required Uint8List payload,
  required int channel,
  int flags = 0x23,
}) {
  if ((channel != 0 && channel != 1) || (flags != 0x03 && flags != 0x23)) {
    throw ArgumentError('Unsupported COSORI frame fields');
  }
  final body = <int>[1, opcode & 0xff, opcode >> 8, 0, channel, ...payload];
  final raw = Uint8List.fromList([
    0xa5,
    flags,
    sequence & 0xff,
    body.length & 0xff,
    body.length >> 8,
    0,
    ...body,
  ]);
  raw[5] = (0xff - raw.fold<int>(0, (sum, byte) => sum + byte)) & 0xff;
  return raw;
}

ScaleReading decodeCosoriMeasurement(
  Uint8List payload, {
  DateTime? timestamp,
  int? batteryPercent,
  bool? tared,
}) {
  if (payload.length != 7) {
    throw const FormatException(
      'Expected a seven-byte COSORI A187 measurement',
    );
  }
  if ((payload[0] != 0 && payload[0] != 1) || payload[3] != 0) {
    throw const FormatException('Unsupported COSORI sign or high-weight byte');
  }
  final (unit, divisor) = switch ((payload[4], payload[5])) {
    (0x02, 0x00) => (ScaleUnit.grams, 10.0),
    (0x03, 0x01) => (ScaleUnit.millilitres, 10.0),
    (0x04, 0x01) => (ScaleUnit.fluidOunces, 100.0),
    _ => throw const FormatException('Unsupported COSORI unit encoding'),
  };
  if (payload[6] != 0 && payload[6] != 1) {
    throw const FormatException('Unsupported COSORI stability flag');
  }
  if (batteryPercent != null && (batteryPercent < 0 || batteryPercent > 100)) {
    throw const FormatException('Invalid battery percentage');
  }
  var value = (payload[1] | (payload[2] << 8)) / divisor;
  if (payload[0] == 1) value = -value;
  return ScaleReading(
    value: value,
    unit: unit,
    stable: payload[6] == 1,
    timestamp: timestamp ?? DateTime.now().toUtc(),
    batteryPercent: batteryPercent,
    tared: tared,
  );
}
