import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:opennutritracker/features/smart_scale/domain/entity/scale_reading.dart';

/// Pure decoders for standard GATT Weight Scale (`0x181D` / `0x2A9D`),
/// Decent Scale (`0xFFF0` / `0xFFF4`), Acaia (`0x1820`), and common
/// ASCII/binary BLE kitchen scales (`0xFFE0` / `0xFFF0`).
class GenericScalePacketDecoder {
  static const gattWeightServiceUuid = '0000181d-0000-1000-8000-00805f9b34fb';
  static const gattWeightCharUuid = '00002a9d-0000-1000-8000-00805f9b34fb';
  static const decentServiceUuid = '0000fff0-0000-1000-8000-00805f9b34fb';
  static const decentNotifyUuid = '0000fff4-0000-1000-8000-00805f9b34fb';
  static const genericBleServiceUuid = '0000ffe0-0000-1000-8000-00805f9b34fb';
  static const genericBleNotifyUuid = '0000ffe1-0000-1000-8000-00805f9b34fb';
  static const acaiaServiceUuid = '49535343-fe7d-4ae5-8fa9-9fafd205e455';
  static const acaiaNotifyUuid = '49535343-1e4d-4bd9-ba61-23c647249616';

  /// Decodes Bluetooth SIG Weight Measurement (`0x2A9D`).
  ///
  /// Bit 0 of flags: 0 = SI (0.005 kg per LSB => 5 g), 1 = Imperial (0.01 lb).
  /// Special value `0xFFFF` denotes invalid/unmeasured weight.
  static ScaleReading? decodeGattWeightMeasurement(
    Uint8List payload, {
    DateTime? timestamp,
    int? batteryPercent,
  }) {
    if (payload.length < 3) return null;
    final flags = payload[0];
    final raw = payload[1] | (payload[2] << 8);
    if (raw == 0xffff) return null;
    final imperial = (flags & 0x01) != 0;
    final grams = imperial ? (raw * 0.01) * 453.59237 : (raw * 5.0);
    return ScaleReading(
      value: double.parse(grams.toStringAsFixed(1)),
      unit: ScaleUnit.grams,
      stable: true,
      timestamp: (timestamp ?? DateTime.now()).toUtc(),
      batteryPercent: batteryPercent,
    );
  }

  /// Decodes Decent Scale 7- or 10-byte frames starting with `0x03`.
  ///
  /// Byte 1: `0xCE` = stable weight, `0xCA` = changing weight (tenths of gram,
  /// signed big-endian int16 in bytes 2..3).
  static ScaleReading? decodeDecentFrame(
    Uint8List payload, {
    DateTime? timestamp,
    int? batteryPercent,
  }) {
    if (payload.length < 7 || payload[0] != 0x03) return null;
    final type = payload[1];
    if (type != 0xce && type != 0xca) return null;
    final data = ByteData.sublistView(payload);
    final tenths = data.getInt16(2, Endian.big);
    return ScaleReading(
      value: tenths / 10.0,
      unit: ScaleUnit.grams,
      stable: type == 0xce,
      timestamp: (timestamp ?? DateTime.now()).toUtc(),
      batteryPercent: batteryPercent,
    );
  }

  /// Decodes Acaia `0xEF 0xDD` weight event frames (cmd `0x0C`, event `0x05`).
  static ScaleReading? decodeAcaiaFrame(
    Uint8List payload, {
    DateTime? timestamp,
    int? batteryPercent,
  }) {
    if (payload.length < 10 || payload[0] != 0xef || payload[1] != 0xdd) {
      return null;
    }
    if (payload[2] != 0x0c) return null;
    // Event type 5 starts at byte 4 in standard Acaia status/event payloads.
    final offset = payload[4] == 0x05 ? 5 : (payload[3] == 0x05 ? 4 : -1);
    if (offset < 0 || offset + 5 >= payload.length) return null;
    final raw =
        payload[offset] |
        (payload[offset + 1] << 8) |
        (payload[offset + 2] << 16);
    final divisorPow = payload[offset + 4];
    final status = payload[offset + 5];
    final negative = (status & 0x02) != 0;
    final unstable = (status & 0x01) != 0;
    final scale = math.pow(10, divisorPow.clamp(0, 4));
    final magnitude = raw / scale;
    final value = negative ? -magnitude : magnitude;
    return ScaleReading(
      value: double.parse(value.toStringAsFixed(1)),
      unit: ScaleUnit.grams,
      stable: !unstable,
      timestamp: (timestamp ?? DateTime.now()).toUtc(),
      batteryPercent: batteryPercent,
    );
  }

  /// Decodes common unencrypted BLE kitchen scales (ASCII lines such as
  /// `ST,GS,+  142.5 g`, `-  32.0 g`, `185 ml`, `4.2 fl oz` or compact 6-byte
  /// `0xCF`/`0xAB` kitchen scale packets).
  static ScaleReading? decodeGenericKitchenFrame(
    Uint8List payload, {
    DateTime? timestamp,
    int? batteryPercent,
  }) {
    if (payload.isEmpty) return null;

    // 1. Try Decent format first if header matches.
    final decent = decodeDecentFrame(
      payload,
      timestamp: timestamp,
      batteryPercent: batteryPercent,
    );
    if (decent != null) return decent;

    // 2. Try Acaia format if header matches.
    final acaia = decodeAcaiaFrame(
      payload,
      timestamp: timestamp,
      batteryPercent: batteryPercent,
    );
    if (acaia != null) return acaia;

    // 3. Try printable ASCII representation (very common on FFE1 UART scales).
    final printableCount = payload
        .where((b) => (b >= 0x20 && b <= 0x7e) || b == 0x0a || b == 0x0d)
        .length;
    if (printableCount == payload.length) {
      final text = ascii.decode(payload, allowInvalid: true).trim();
      final match = RegExp(
        r'([+-]?\s*\d+(?:\.\d+)?)\s*(g|ml|fl\.?\s*oz|oz)?',
        caseSensitive: false,
      ).firstMatch(text);
      if (match != null) {
        final numberText = match.group(1)!.replaceAll(RegExp(r'\s+'), '');
        final parsed = double.tryParse(numberText);
        if (parsed != null && parsed.isFinite) {
          final rawUnit = (match.group(2) ?? 'g').toLowerCase();
          final lowerText = text.toLowerCase();
          final unstable =
              lowerText.contains('us') || lowerText.contains('unstab');
          ScaleUnit unit = ScaleUnit.grams;
          double val = parsed;
          if (rawUnit == 'ml') {
            unit = ScaleUnit.millilitres;
          } else if (rawUnit.contains('fl')) {
            unit = ScaleUnit.fluidOunces;
          } else if (rawUnit == 'oz') {
            unit = ScaleUnit.grams;
            val = double.parse((parsed * 28.349523125).toStringAsFixed(1));
          }
          return ScaleReading(
            value: val,
            unit: unit,
            stable: !unstable,
            timestamp: (timestamp ?? DateTime.now()).toUtc(),
            batteryPercent: batteryPercent,
          );
        }
      }
    }
    return null;
  }
}
