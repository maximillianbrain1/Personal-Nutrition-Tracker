import 'dart:convert';
import 'dart:typed_data';

import 'package:opennutritracker/features/smart_scale/domain/entity/scale_food_profile.dart';

Uint8List encodeCosoriFoodDisplay(
  ScaleFoodProfile profile,
  double weightGrams,
) {
  final name = utf8.encode(profile.name);
  final safeWeight = weightGrams.isFinite && weightGrams > 0
      ? weightGrams
      : 0.0;
  final factor = safeWeight / 100;
  final output = BytesBuilder(copy: false)
    ..addByte(name.length)
    ..add(name);
  for (final per100g in profile.nutrientsPer100g) {
    final tenths = (per100g * factor * 10).round().clamp(0, 0xffffff);
    output.add([tenths & 0xff, (tenths >> 8) & 0xff, tenths >> 16]);
  }
  return output.takeBytes();
}
