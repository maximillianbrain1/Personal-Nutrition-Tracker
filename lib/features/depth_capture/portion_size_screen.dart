import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/presentation/widgets/app_card.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'depth_portion.dart';

/// Local camera geometry plus explicitly reviewed dimensions and density
/// presets. No image or depth data is sent to a provider or saved with the meal.
class PortionSizeScreen extends StatefulWidget {
  const PortionSizeScreen({super.key});
  @override
  State<PortionSizeScreen> createState() => _PortionSizeScreenState();
}

class _PortionSizeScreenState extends State<PortionSizeScreen> {
  static const channel = MethodChannel('breakscale/depth-capture');
  final _log = Logger('PortionSizeScreen');
  final width = TextEditingController(),
      length = TextEditingController(),
      height = TextEditingController(),
      density = TextEditingController(text: '0.80');
  DepthReference? reference;
  Uint8List? photo;
  PortionShape shape = PortionShape.ellipsoid;
  String? selectedPresetId = 'grains';
  double horizontal = .5, vertical = .5;
  double centerX = .5, centerY = .5;
  double _baseScaleW = .5, _baseScaleH = .5;
  bool busy = false, unavailable = false, invalid = false;

  double? get grams => DepthPortion(
    widthCm: _value(width),
    lengthCm: _value(length),
    heightCm: _value(height),
    densityGPerMl: _value(density),
    shape: shape,
  ).grams;

  double _value(TextEditingController c) =>
      double.tryParse(c.text.replaceAll(',', '.')) ?? double.nan;

  @override
  void dispose() {
    for (final c in [width, length, height, density]) {
      c.dispose();
    }
    super.dispose();
  }

  void _resize() {
    final ref = reference;
    if (ref == null) return;
    width.text = (ref.frameWidthCm * horizontal).toStringAsFixed(1);
    length.text = (ref.frameHeightCm * vertical).toStringAsFixed(1);
  }

  Future<void> _capture() async {
    setState(() {
      busy = true;
      unavailable = false;
    });
    try {
      if (!Platform.isIOS ||
          await channel.invokeMethod<bool>('capability') != true) {
        if (mounted) setState(() => unavailable = true);
        return;
      }
      if (!mounted) return;
      final s = S.of(context);
      final raw = await channel.invokeMapMethod<String, dynamic>('capture', {
        'title': s.portionSizeTitle,
        'cancel': s.dialogCancelLabel,
        'capture': s.mealImageTakePhoto,
        'help': s.portionDepthHelp,
        'unavailable': s.portionDepthUnavailable,
      });
      if (raw == null || !mounted) return;
      final next = DepthReference.fromMap(raw);
      final bytes = raw['bytes'];
      if (bytes is! Uint8List || bytes.length > 12 * 1024 * 1024) {
        throw const FormatException();
      }
      setState(() {
        reference = next;
        photo = bytes;
        horizontal = .5;
        vertical = .5;
        centerX = .5;
        centerY = .5;
        _resize();
        final suggestion = next.suggestedHeightCm;
        if (suggestion != null &&
            suggestion.isFinite &&
            suggestion > 0 &&
            suggestion <= 20) {
          height.text = suggestion.toStringAsFixed(1);
        }
      });
    } on Exception catch (err, stackTrace) {
      _log.warning('Depth capture unavailable or failed', err, stackTrace);
      if (mounted) setState(() => unavailable = true);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _field(
    String id,
    String label,
    TextEditingController controller, {
    ValueChanged<String>? onChanged,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Semantics(
      identifier: id,
      child: TextField(
        controller: controller,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
          isDense: true,
        ),
        onChanged: (v) {
          onChanged?.call(v);
          setState(() => invalid = false);
        },
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final s = S.of(context), result = grams;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    return Scaffold(
      backgroundColor: palette.canvas,
      appBar: AppBar(title: Text(s.portionSizeTitle)),
      body: ListView(
        padding: const EdgeInsets.all(Dimens.spacing16),
        children: [
          Text(
            s.portionSizeHelp,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: palette.textMuted),
          ),
          const SizedBox(height: Dimens.spacing12),
          if (Platform.isIOS)
            Semantics(
              identifier: 'portion-capture',
              child: OutlinedButton.icon(
                onPressed: busy ? null : _capture,
                icon: const Icon(Icons.camera_alt_rounded),
                label: Text(s.portionDepthCapture),
              ),
            ),
          if (busy) const LinearProgressIndicator(),
          if (unavailable)
            Padding(
              padding: const EdgeInsets.only(top: Dimens.spacing8),
              child: Text(s.portionDepthUnavailable),
            ),
          if (photo != null && reference != null) ...[
            const SizedBox(height: Dimens.spacing12),
            _buildInteractivePhotoOverlay(context),
            Semantics(
              identifier: 'portion-width-region',
              label: s.portionWidth,
              child: Slider(
                value: horizontal,
                min: .05,
                max: .95,
                onChanged: (v) => setState(() {
                  horizontal = v;
                  _resize();
                }),
              ),
            ),
            Semantics(
              identifier: 'portion-length-region',
              label: s.portionLength,
              child: Slider(
                value: vertical,
                min: .05,
                max: .95,
                onChanged: (v) => setState(() {
                  vertical = v;
                  _resize();
                }),
              ),
            ),
          ],
          const SizedBox(height: Dimens.spacing12),
          AppCard(
            padding: const EdgeInsets.all(Dimens.spacing12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Food Type (prefills density)',
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: Dimens.spacing8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final preset in FoodDensityPreset.presets)
                        Padding(
                          padding: const EdgeInsets.only(right: Dimens.spacing8),
                          child: Semantics(
                            identifier: 'portion-preset-${preset.id}',
                            child: ChoiceChip(
                              visualDensity: VisualDensity.compact,
                              label: Text(preset.label),
                              selected: selectedPresetId == preset.id,
                              onSelected: (_) => setState(() {
                                selectedPresetId = preset.id;
                                density.text = preset.densityGPerMl
                                    .toStringAsFixed(2);
                                invalid = false;
                              }),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: Dimens.spacing12),
          AppCard(
            padding: const EdgeInsets.all(Dimens.spacing12),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: _field(
                        'portion-width',
                        '${s.portionWidth} (cm)',
                        width,
                      ),
                    ),
                    const SizedBox(width: Dimens.spacing12),
                    Expanded(
                      child: _field(
                        'portion-length',
                        '${s.portionLength} (cm)',
                        length,
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    Expanded(
                      child: _field(
                        'portion-height',
                        '${s.portionHeight} (cm)',
                        height,
                      ),
                    ),
                    const SizedBox(width: Dimens.spacing12),
                    Expanded(
                      child: _field(
                        'portion-density',
                        '${s.portionDensity} (g/mL)',
                        density,
                        onChanged: (_) => selectedPresetId = null,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: Dimens.spacing8),
                Semantics(
                  identifier: 'portion-shape',
                  child: DropdownButtonFormField<PortionShape>(
                    initialValue: shape,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: [
                      DropdownMenuItem(
                        value: PortionShape.ellipsoid,
                        child: Text(s.portionShapeRound),
                      ),
                      DropdownMenuItem(
                        value: PortionShape.box,
                        child: Text(s.portionShapeBox),
                      ),
                    ],
                    onChanged: (v) => setState(() => shape = v!),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: Dimens.spacing16),
          AppCard(
            padding: const EdgeInsets.all(Dimens.spacing16),
            child: Column(
              children: [
                Text(
                  result == null ? '— g' : '≈ ${result.toStringAsFixed(1)} g',
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
                if (invalid)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      s.portionInvalid,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                const SizedBox(height: Dimens.spacing12),
                SizedBox(
                  width: double.infinity,
                  child: Semantics(
                    identifier: 'portion-apply',
                    child: FilledButton(
                      onPressed: busy
                          ? null
                          : () {
                              if (result == null) {
                                setState(() => invalid = true);
                              } else {
                                Navigator.of(context).pop(result);
                              }
                            },
                      child: Text(s.portionApply),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInteractivePhotoOverlay(BuildContext context) {
    return ClipRRect(
      borderRadius: Dimens.borderRadiusM,
      child: AspectRatio(
        aspectRatio: reference!.frameWidthCm / reference!.frameHeightCm,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final frameW = constraints.maxWidth;
            final frameH = constraints.maxHeight;
            final boxW = frameW * horizontal;
            final boxH = frameH * vertical;
            final halfW = horizontal / 2;
            final halfH = vertical / 2;
            final clampedX = centerX.clamp(halfW, 1.0 - halfW);
            final clampedY = centerY.clamp(halfH, 1.0 - halfH);
            final left = clampedX * frameW - boxW / 2;
            final top = clampedY * frameH - boxH / 2;

            return GestureDetector(
              onScaleStart: (_) {
                _baseScaleW = horizontal;
                _baseScaleH = vertical;
              },
              onScaleUpdate: (details) {
                setState(() {
                  if (details.pointerCount > 1) {
                    horizontal = (_baseScaleW * details.horizontalScale).clamp(
                      0.05,
                      0.95,
                    );
                    vertical = (_baseScaleH * details.verticalScale).clamp(
                      0.05,
                      0.95,
                    );
                    _resize();
                  } else {
                    centerX = (centerX + details.focalPointDelta.dx / frameW)
                        .clamp(horizontal / 2, 1.0 - horizontal / 2);
                    centerY = (centerY + details.focalPointDelta.dy / frameH)
                        .clamp(vertical / 2, 1.0 - vertical / 2);
                  }
                });
              },
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Image.memory(
                    photo!,
                    fit: BoxFit.fill,
                    excludeFromSemantics: true,
                  ),
                  Positioned(
                    left: left,
                    top: top,
                    width: boxW,
                    height: boxH,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.amberAccent, width: 3),
                        color: Colors.amberAccent.withValues(alpha: 0.14),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
