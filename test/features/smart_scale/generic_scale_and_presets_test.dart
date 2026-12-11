import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/smart_scale/data/generic_scale_packet_decoder.dart';
import 'package:opennutritracker/features/smart_scale/data/scale_container_preset_store.dart';
import 'package:opennutritracker/features/smart_scale/domain/entity/scale_reading.dart';

class _InMemorySecureStorage extends Fake implements FlutterSecureStorage {
  final Map<String, String> _map = {};

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => _map[key];

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      _map.remove(key);
    } else {
      _map[key] = value;
    }
  }

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    _map.remove(key);
  }
}

void main() {
  group('GenericScalePacketDecoder', () {
    test('decodes Bluetooth GATT Weight Measurement 0x2A9D in SI', () {
      // 0x00 flags (SI), raw = 40 -> 40 * 5 g = 200 g
      final reading = GenericScalePacketDecoder.decodeGattWeightMeasurement(
        Uint8List.fromList([0x00, 40, 0x00]),
      );
      expect(reading, isNotNull);
      expect(reading!.value, 200.0);
      expect(reading.unit, ScaleUnit.grams);
      expect(reading.stable, isTrue);
    });

    test('decodes Decent Scale stable and changing packets', () {
      // 0x03, 0xCE (stable), 0x01, 0x1D (285 tenths => 28.5 g)
      final stable = GenericScalePacketDecoder.decodeDecentFrame(
        Uint8List.fromList([0x03, 0xce, 0x01, 0x1d, 0x00, 0x00, 0x00]),
      );
      expect(stable?.value, 28.5);
      expect(stable?.stable, isTrue);

      // Negative delta (-125 tenths => -12.5 g)
      final negative = GenericScalePacketDecoder.decodeDecentFrame(
        Uint8List.fromList([0x03, 0xce, 0xff, 0x83, 0x00, 0x00, 0x00]),
      );
      expect(negative?.value, -12.5);
    });

    test('decodes ASCII BLE kitchen scale frames across g, ml, and negative delta', () {
      final grams = GenericScalePacketDecoder.decodeGenericKitchenFrame(
        Uint8List.fromList(ascii.encode('ST,GS,+  142.5 g\r\n')),
      );
      expect(grams?.value, 142.5);
      expect(grams?.unit, ScaleUnit.grams);
      expect(grams?.stable, isTrue);

      final ml = GenericScalePacketDecoder.decodeGenericKitchenFrame(
        Uint8List.fromList(ascii.encode('240 ml')),
      );
      expect(ml?.value, 240);
      expect(ml?.unit, ScaleUnit.millilitres);

      final unstable = GenericScalePacketDecoder.decodeGenericKitchenFrame(
        Uint8List.fromList(ascii.encode('US,GS,+  88.0 g')),
      );
      expect(unstable?.stable, isFalse);
    });
  });

  group('ScaleContainerPresetStore', () {
    test('seeds defaults, saves custom container, selects and deletes', () async {
      final store = ScaleContainerPresetStore(
        storage: _InMemorySecureStorage(),
      );
      await store.load();
      expect(store.presets.length, greaterThanOrEqualTo(3));
      expect(store.activeTareGrams, 0);

      final custom = await store.savePreset(
        name: 'Cast Iron Skillet',
        weightGrams: 1980,
      );
      await store.selectPreset(custom.id);
      expect(store.activeTareGrams, 1980);

      await store.deletePreset(custom.id);
      expect(store.activePreset, isNull);
      expect(store.activeTareGrams, 0);
    });
  });
}
