// Adapted conceptually 2026-10-25 from Train Libre's DepthScaleCalculator
// (5e20bca4a11239dda85d5f37e6e95256ba31012a), GPL-3.0. Size is an
// approximate camera-plane reference, never a measurement of nutrition.
import 'dart:math' as math;

enum PortionShape { box, ellipsoid }

class FoodDensityPreset {
  final String id;
  final String label;
  final double densityGPerMl;

  const FoodDensityPreset({
    required this.id,
    required this.label,
    required this.densityGPerMl,
  });

  static const presets = <FoodDensityPreset>[
    FoodDensityPreset(
      id: 'leafy',
      label: 'Leafy greens (0.20)',
      densityGPerMl: 0.20,
    ),
    FoodDensityPreset(
      id: 'bread',
      label: 'Bread / baked (0.35)',
      densityGPerMl: 0.35,
    ),
    FoodDensityPreset(
      id: 'produce',
      label: 'Chopped veg / berries (0.55)',
      densityGPerMl: 0.55,
    ),
    FoodDensityPreset(
      id: 'nuts',
      label: 'Nuts / cereal (0.65)',
      densityGPerMl: 0.65,
    ),
    FoodDensityPreset(
      id: 'grains',
      label: 'Cooked rice / pasta (0.80)',
      densityGPerMl: 0.80,
    ),
    FoodDensityPreset(
      id: 'cheese',
      label: 'Cheese / butter (0.95)',
      densityGPerMl: 0.95,
    ),
    FoodDensityPreset(
      id: 'stew',
      label: 'Soup / stew / sauce (1.02)',
      densityGPerMl: 1.02,
    ),
    FoodDensityPreset(
      id: 'protein',
      label: 'Meat / fish / tofu (1.05)',
      densityGPerMl: 1.05,
    ),
  ];
}

class DepthReference {
  final double frameWidthCm, frameHeightCm, distanceCm, validFraction;
  final double? suggestedHeightCm;
  const DepthReference({
    required this.frameWidthCm,
    required this.frameHeightCm,
    required this.distanceCm,
    required this.validFraction,
    this.suggestedHeightCm,
  });
  bool get valid =>
      [
        frameWidthCm,
        frameHeightCm,
        distanceCm,
        validFraction,
      ].every((v) => v.isFinite) &&
      frameWidthCm > 0 &&
      frameWidthCm < 500 &&
      frameHeightCm > 0 &&
      frameHeightCm < 500 &&
      distanceCm >= 15 &&
      distanceCm <= 120 &&
      validFraction >= .5 &&
      validFraction <= 1;
  factory DepthReference.fromMap(Map<String, dynamic> data) {
    final result = DepthReference(
      frameWidthCm: (data['widthCm'] as num).toDouble(),
      frameHeightCm: (data['heightCm'] as num).toDouble(),
      distanceCm: (data['distanceCm'] as num).toDouble(),
      validFraction: (data['validFraction'] as num).toDouble(),
      suggestedHeightCm: (data['suggestedHeightCm'] as num?)?.toDouble(),
    );
    if (!result.valid) throw const FormatException('Unusable depth reference');
    return result;
  }

  /// Full calibrated image dimensions from optical distance and intrinsics.
  /// fx/fy correspond to the original, unrotated image pixel dimensions.
  static DepthReference fromIntrinsics({
    required double distanceMetres,
    required double fx,
    required double fy,
    required int widthPixels,
    required int heightPixels,
    required double validFraction,
    bool portrait = true,
  }) {
    if (!fx.isFinite ||
        !fy.isFinite ||
        fx <= 0 ||
        fy <= 0 ||
        widthPixels <= 0 ||
        heightPixels <= 0) {
      throw const FormatException('Invalid camera intrinsics');
    }
    final width = distanceMetres * 100 * widthPixels / fx,
        height = distanceMetres * 100 * heightPixels / fy;
    final result = DepthReference(
      frameWidthCm: portrait ? height : width,
      frameHeightCm: portrait ? width : height,
      distanceCm: distanceMetres * 100,
      validFraction: validFraction,
    );
    if (!result.valid) throw const FormatException('Unusable depth reference');
    return result;
  }
}

class DepthPortion {
  final double widthCm, lengthCm, heightCm, densityGPerMl;
  final PortionShape shape;
  const DepthPortion({
    required this.widthCm,
    required this.lengthCm,
    required this.heightCm,
    required this.densityGPerMl,
    this.shape = PortionShape.ellipsoid,
  });
  double? get grams {
    if (![
          widthCm,
          lengthCm,
          heightCm,
          densityGPerMl,
        ].every((v) => v.isFinite && v > 0) ||
        widthCm > 100 ||
        lengthCm > 100 ||
        heightCm > 50 ||
        densityGPerMl > 3) {
      return null;
    }
    final value =
        widthCm *
        lengthCm *
        heightCm *
        densityGPerMl *
        (shape == PortionShape.ellipsoid ? math.pi / 6 : 1);
    return value.isFinite && value >= .1 && value <= 10000 ? value : null;
  }
}
