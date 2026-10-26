import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'depth_portion.dart';

/// Local camera geometry plus explicitly reviewed dimensions and density.
/// No image or depth data is sent to a provider or saved with the meal.
class PortionSizeScreen extends StatefulWidget {
  const PortionSizeScreen({super.key});
  @override
  State<PortionSizeScreen> createState() => _PortionSizeScreenState();
}

class _PortionSizeScreenState extends State<PortionSizeScreen> {
  static const channel = MethodChannel('breakscale/depth-capture');
  final width = TextEditingController(),
      length = TextEditingController(),
      height = TextEditingController(),
      density = TextEditingController();
  DepthReference? reference;
  Uint8List? photo;
  PortionShape shape = PortionShape.ellipsoid;
  double horizontal = .5, vertical = .5;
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
    width.text = (reference!.frameWidthCm * horizontal).toStringAsFixed(1);
    length.text = (reference!.frameHeightCm * vertical).toStringAsFixed(1);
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
        _resize();
        final suggestion = next.suggestedHeightCm;
        if (suggestion != null &&
            suggestion.isFinite &&
            suggestion > 0 &&
            suggestion <= 20) {
          height.text = suggestion.toStringAsFixed(1);
        }
      });
    } on Exception {
      if (mounted) setState(() => unavailable = true);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _field(String id, String label, TextEditingController controller) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Semantics(
          identifier: id,
          child: TextField(
            controller: controller,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: label),
            onChanged: (_) => setState(() => invalid = false),
          ),
        ),
      );
  @override
  Widget build(BuildContext context) {
    final s = S.of(context), result = grams;
    return Scaffold(
      appBar: AppBar(title: Text(s.portionSizeTitle)),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(s.portionSizeHelp),
          const SizedBox(height: 12),
          Semantics(
            identifier: 'portion-capture',
            child: OutlinedButton.icon(
              onPressed: busy ? null : _capture,
              icon: const Icon(Icons.camera_alt),
              label: Text(s.portionDepthCapture),
            ),
          ),
          if (busy) const LinearProgressIndicator(),
          if (unavailable) Text(s.portionDepthUnavailable),
          if (photo != null && reference != null) ...[
            const SizedBox(height: 12),
            AspectRatio(
              aspectRatio: reference!.frameWidthCm / reference!.frameHeightCm,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Image.memory(
                    photo!,
                    fit: BoxFit.fill,
                    excludeFromSemantics: true,
                  ),
                  Center(
                    child: FractionallySizedBox(
                      widthFactor: horizontal,
                      heightFactor: vertical,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          border: Border.all(color: Colors.yellow, width: 3),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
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
          _field('portion-width', '${s.portionWidth} (cm)', width),
          _field('portion-length', '${s.portionLength} (cm)', length),
          _field('portion-height', '${s.portionHeight} (cm)', height),
          _field('portion-density', '${s.portionDensity} (g/mL)', density),
          Semantics(
            identifier: 'portion-shape',
            child: DropdownButtonFormField<PortionShape>(
              initialValue: shape,
              isExpanded: true,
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
          const SizedBox(height: 16),
          Text(
            result == null ? '— g' : '≈ ${result.toStringAsFixed(1)} g',
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          if (invalid)
            Text(
              s.portionInvalid,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          Semantics(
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
        ],
      ),
    );
  }
}
