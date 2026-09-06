import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/smart_scale/data/cosori_crypto.dart';
import 'package:opennutritracker/features/smart_scale/data/cosori_packet_decoder.dart';

Uint8List _hex(String value) => Uint8List.fromList([
  for (var index = 0; index < value.length; index += 2)
    int.parse(value.substring(index, index + 2), radix: 16),
]);

void main() {
  group('A187 measurement decoder', () {
    test('decodes captured plaintext fixtures', () async {
      final fixtureFile = File(
        'test/features/smart_scale/fixtures/cosori_a187_measurements.json',
      );
      final cases = jsonDecode(await fixtureFile.readAsString()) as List;
      for (final item in cases.cast<Map<String, dynamic>>()) {
        final reading = decodeCosoriMeasurement(
          _hex(item['plaintext'] as String),
        );
        expect(
          reading.value,
          item['value'],
          reason: item['plaintext'] as String,
        );
        expect(
          reading.unit.name,
          item['unit'],
          reason: item['plaintext'] as String,
        );
        expect(
          reading.stable,
          item['stable'],
          reason: item['plaintext'] as String,
        );
      }
    });

    test('rejects malformed and unknown variants', () {
      expect(
        () => decodeCosoriMeasurement(Uint8List(6)),
        throwsFormatException,
      );
      expect(
        () => decodeCosoriMeasurement(_hex('02000000020000')),
        throwsFormatException,
      );
      expect(
        () => decodeCosoriMeasurement(_hex('00000001020000')),
        throwsFormatException,
      );
      expect(
        () => decodeCosoriMeasurement(_hex('00000000030000')),
        throwsFormatException,
      );
      expect(
        () => decodeCosoriMeasurement(_hex('00000000020002')),
        throwsFormatException,
      );
    });
  });

  group('A5 framing', () {
    test('round trips and reassembles every split', () {
      final raw = buildCosoriFrame(
        sequence: 8,
        opcode: 0xa187,
        payload: Uint8List(16),
        channel: 1,
        flags: 0x03,
      );
      final expected = parseCosoriFrame(raw);
      expect(expected.opcode, 0xa187);
      for (var split = 1; split < raw.length; split++) {
        final reassembler = CosoriFrameReassembler();
        expect(reassembler.add(raw.sublist(0, split)), isEmpty);
        expect(
          reassembler.add(raw.sublist(split)).single.opcode,
          expected.opcode,
        );
      }
    });

    test('rejects checksum damage', () {
      final raw = buildCosoriFrame(
        sequence: 1,
        opcode: 0x4201,
        payload: Uint8List(1),
        channel: 0,
      );
      raw[raw.length - 1] ^= 1;
      expect(() => parseCosoriFrame(raw), throwsFormatException);
    });
  });

  test('session encryption round trips and rejects bad lengths', () {
    final key = deriveCosoriKey(12345, _hex('010203040506'));
    final iv = Uint8List.fromList(List<int>.generate(16, (index) => index));
    final plain = _hex('008c0000020001');
    expect(decryptCosori(key, iv, encryptCosori(key, iv, plain)), plain);
    expect(() => decryptCosori(key, iv, Uint8List(15)), throwsFormatException);
  });
}
