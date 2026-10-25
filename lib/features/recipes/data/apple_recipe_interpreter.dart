import 'package:opennutritracker/core/ai/apple_intelligence_service.dart';
import 'package:opennutritracker/features/recipes/domain/recipe_import_draft.dart';

/// Keeps extraction grounded in original lines. Creation is explicitly separate.
class AppleRecipeInterpreter {
  final AppleIntelligenceService service;
  AppleRecipeInterpreter(this.service);

  static RecipeImportDraft decode(
    Map<String, dynamic> response, {
    required String sourceText,
    bool generated = false,
    String? source,
  }) {
    final name = response['name'];
    final lines = response['ingredients'];
    final instructions = response['instructions'];
    final servings = response['servings'];
    if (name is! String ||
        name.length > 300 ||
        lines is! List ||
        lines.isEmpty ||
        lines.length > 80 ||
        instructions is! String ||
        instructions.length > 14000 ||
        servings != null &&
            (servings is! int || servings <= 0 || servings > 1000)) {
      throw const FormatException('Invalid recipe draft');
    }
    final ingredients = <String>[];
    final occurrences = <String, int>{};
    for (final line in lines) {
      if (line is! String ||
          line.trim().isEmpty ||
          line.length > 1000 ||
          !generated && !sourceText.contains(line)) {
        throw const FormatException('Ingredient is not grounded in source');
      }
      occurrences[line] = (occurrences[line] ?? 0) + 1;
      if (!generated &&
          occurrences[line]! > sourceText.split(line).length - 1) {
        throw const FormatException(
          'Repeated ingredient not present in source',
        );
      }
      ingredients.addAll(splitIngredientLine(line));
    }
    if (ingredients.length > 80) {
      throw const FormatException('Too many ingredients');
    }
    // Keep every line the existing parser identified, even if the model missed it.
    if (!generated) {
      try {
        final baseline = RecipeImportDraft.fromText(sourceText);
        final expected = <String, int>{};
        for (final line in baseline.ingredients) {
          expected[line] = (expected[line] ?? 0) + 1;
          if (ingredients.where((value) => value == line).length <
              expected[line]!) {
            ingredients.add(line);
          }
        }
      } on FormatException {
        // Messy OCR may have no deterministic interpretation.
      }
    }
    if (ingredients.length > 80) {
      throw const FormatException('Too many ingredients');
    }
    return RecipeImportDraft(
      name: name.trim(),
      ingredients: ingredients,
      servings: servings as int?,
      instructions: instructions,
      source: source,
      originalText: sourceText,
      generated: generated,
      tags: response['tags'] is List
          ? (response['tags'] as List)
                .whereType<String>()
                .where((tag) => tag.trim().isNotEmpty && tag.length <= 40)
                .map((tag) => tag.trim())
                .toSet()
                .take(5)
                .toList()
          : const [],
    );
  }
}
