import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/depth_capture/depth_portion.dart';

void main() {
  test('FoodDensityPreset covers common food categories within valid bounds', () {
    expect(FoodDensityPreset.presets.length, greaterThanOrEqualTo(6));
    for (final preset in FoodDensityPreset.presets) {
      final portion = DepthPortion(
        widthCm: 10,
        lengthCm: 10,
        heightCm: 3,
        densityGPerMl: preset.densityGPerMl,
        shape: PortionShape.ellipsoid,
      );
      expect(portion.grams, isNotNull);
      expect(portion.grams, greaterThan(10));
    }
  });
}
