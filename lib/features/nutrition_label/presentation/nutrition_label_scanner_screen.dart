import 'package:opennutritracker/core/ai/apple_intelligence_service.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/nutrition_label/data/apple_label_interpreter.dart';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/features/nutrition_label/data/nutrition_label_ocr_service.dart';
import 'package:opennutritracker/features/nutrition_label/domain/entity/nutrition_label_candidate.dart';
import 'package:opennutritracker/features/nutrition_label/domain/parser/nutrition_label_parser.dart';
import 'package:opennutritracker/generated/l10n.dart';

class NutritionLabelScannerScreen extends StatefulWidget {
  const NutritionLabelScannerScreen({super.key});

  @override
  State<NutritionLabelScannerScreen> createState() =>
      _NutritionLabelScannerScreenState();
}

class _NutritionLabelScannerScreenState
    extends State<NutritionLabelScannerScreen> {
  final _log = Logger('NutritionLabelScannerScreen');
  final _ocr = const NutritionLabelOcrService();
  final _parser = const NutritionLabelParser();
  bool _processing = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _capture(ImageSource.camera),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(S.of(context).nutritionLabelScanTitle)),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(Dimens.spacing24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.document_scanner_outlined,
                size: 64,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(height: Dimens.spacing16),
              if (_processing) ...[
                const CircularProgressIndicator(),
                const SizedBox(height: Dimens.spacing16),
                Text(S.of(context).nutritionLabelProcessing),
              ] else ...[
                Text(
                  _error ?? S.of(context).nutritionLabelPrivacyHint,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: Dimens.spacing24),
                Wrap(
                  spacing: Dimens.spacing12,
                  runSpacing: Dimens.spacing12,
                  alignment: WrapAlignment.center,
                  children: [
                    Semantics(
                      identifier: 'nutrition-label-camera',
                      child: FilledButton.icon(
                        onPressed: () => _capture(ImageSource.camera),
                        icon: const Icon(Icons.photo_camera_outlined),
                        label: Text(S.of(context).nutritionLabelCaptureAction),
                      ),
                    ),
                    Semantics(
                      identifier: 'nutrition-label-gallery',
                      child: OutlinedButton.icon(
                        onPressed: () => _capture(ImageSource.gallery),
                        icon: const Icon(Icons.photo_library_outlined),
                        label: Text(S.of(context).recipeImportPhotos),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _capture(ImageSource source) async {
    if (_processing) return;
    XFile? image;
    try {
      image = await ImagePicker().pickImage(
        source: source,
        imageQuality: 95,
      );
      if (image == null || !mounted) return;
      setState(() {
        _processing = true;
        _error = null;
      });
      final rawText = await _ocr.recognize(image.path);
      final result = locator.isRegistered<AppleIntelligenceService>()
          ? await AppleLabelInterpreter(
              locator<AppleIntelligenceService>(),
            ).read(rawText)
          : _parser.parse(rawText);
      if (!result.hasNutrition) {
        throw const FormatException('No nutrition fields recognized');
      }
      final selected = result.requiresColumnSelection
          ? await _chooseColumn(result.candidates)
          : result.candidates.single;
      if (selected != null && mounted) Navigator.of(context).pop(selected);
    } catch (error, stackTrace) {
      _log.warning('Nutrition label OCR failed', error, stackTrace);
      if (mounted) {
        setState(() => _error = S.of(context).nutritionLabelScanFailed);
      }
    } finally {
      // image_picker camera captures live in app-owned temporary storage. OCR
      // needs only the path above, so remove camera photos immediately afterward.
      if (image != null && source == ImageSource.camera) {
        try {
          await File(image.path).delete();
        } catch (_) {
          // Best effort: the OS may already have reclaimed the temporary file.
        }
      }
      if (mounted) setState(() => _processing = false);
    }
  }

  Future<NutritionLabelCandidate?> _chooseColumn(
    List<NutritionLabelCandidate> candidates,
  ) {
    return showDialog<NutritionLabelCandidate>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: Text(S.of(context).nutritionLabelChooseColumnTitle),
        content: Text(S.of(context).nutritionLabelChooseColumnBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(S.of(context).dialogCancelLabel),
          ),
          for (final candidate in candidates)
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(candidate),
              child: Text(_localizedColumnLabel(candidate.columnLabel)),
            ),
        ],
      ),
    );
  }

  String _localizedColumnLabel(String? label) {
    final s = S.of(context);
    return switch (label) {
      'per serving' => s.perServingLabel,
      'per 100 g' => s.recipeNutritionPer100Label,
      'per container' => s.nutritionLabelPerContainer,
      'as packaged' => s.nutritionLabelAsPackaged,
      'as prepared' => s.nutritionLabelAsPrepared,
      _ => s.nutritionLabelUnknownColumn,
    };
  }
}
