import 'package:opennutritracker/core/ai/apple_intelligence_service.dart';
import 'package:opennutritracker/features/nutrition_label/domain/entity/nutrition_label_candidate.dart';
import 'package:opennutritracker/features/nutrition_label/domain/parser/nutrition_label_parser.dart';

/// Reorders exact OCR snippets, then delegates numbers and units to the parser.
/// A model cannot add or change a number in this path.
class AppleLabelInterpreter {
  final AppleIntelligenceService service;
  AppleLabelInterpreter(this.service);

  static String validatedText(Map<String, dynamic> reply, String source) {
    final lines = reply['lines'];
    if (lines is! List || lines.isEmpty || lines.length > 80) {
      throw const FormatException('Invalid label lines');
    }
    for (final line in lines) {
      if (line is! String || line.trim().isEmpty || !source.contains(line)) {
        throw const FormatException('Label text must come from source');
      }
    }
    return lines.join('\n');
  }

  Future<NutritionLabelParseResult> read(String source) async {
    const parser = NutritionLabelParser();
    final baseline = parser.parse(source);
    if (baseline.hasNutrition || !await service.isEnabled()) return baseline;
    try {
      final reply = await service.request('label', source).result;
      return parser.parse(validatedText(reply, source));
    } catch (_) {
      return baseline;
    }
  }
}
