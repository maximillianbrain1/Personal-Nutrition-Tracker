import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/smart_scale/data/cosori_food_codec.dart';
import 'package:opennutritracker/features/smart_scale/domain/entity/scale_food_profile.dart';

Uint8List _hex(String value) => Uint8List.fromList([
  for (var index = 0; index < value.length; index += 2)
    int.parse(value.substring(index, index + 2), radix: 16),
]);

void main() {
  test('encodes the captured Eggs 4444 plaintext', () {
    final profile = ScaleFoodProfile(
      name: 'Eggs, Grade A Large',
      nutrientsPer100g: const [
        140,
        11.6667,
        10,
        3.3333,
        0,
        0,
        0,
        0,
        370,
        140,
        1.6667,
      ],
    );
    expect(
      encodeCosoriFoodDisplay(profile, 12),
      _hex(
        '13456767732c2047726164652041204c61726765'
        'a800000e00000c0000040000000000000000000000000000bc0100a80000020000',
      ),
    );
  });

  test('truncates names on UTF-8 boundaries and clamps invalid values', () {
    final profile = ScaleFoodProfile(
      name: '123456789012345678émore',
      nutrientsPer100g: [double.nan, -1, ...List.filled(9, 1)],
    );
    expect(profile.name, '123456789012345678é');
    final encoded = encodeCosoriFoodDisplay(profile, -4);
    expect(encoded.first, 20);
    expect(encoded.skip(21), everyElement(0));
  });
}
