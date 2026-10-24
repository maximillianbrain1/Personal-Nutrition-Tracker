import 'package:html/parser.dart' as html;
import 'package:html/dom.dart' as dom;
import 'dart:convert';

/// Extraction contains no nutrition estimates. Original lines survive review.
class RecipeImportDraft {
  final String name;
  final int? servings;
  final List<String> ingredients;
  final String instructions;
  final String? source;

  const RecipeImportDraft({
    required this.name,
    required this.ingredients,
    this.servings,
    this.instructions = '',
    this.source,
  });

  static String plain(String value) => html.parseFragment(value).text ?? '';

  static RecipeImportDraft fromText(String text, {String? source}) {
    final lines = text
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    if (lines.isEmpty) throw const FormatException('Empty recipe');
    final ingredients = <String>[];
    final instructions = <String>[];
    var inIngredients = false;
    var inInstructions = false;
    int? servings;
    String? name;
    for (final line in lines) {
      final lower = line.toLowerCase().replaceAll(RegExp(r'[:：]$'), '');
      if (RegExp(
        r'^(ingredients|ingredient list|zutaten|ingrédients|ingredienti|ingredientes)$',
      ).hasMatch(lower)) {
        inIngredients = true;
        inInstructions = false;
        continue;
      }
      if (RegExp(
        r'^(instructions|directions|method|preparation|steps|zubereitung)$',
      ).hasMatch(lower)) {
        inInstructions = true;
        inIngredients = false;
        continue;
      }
      final yieldMatch = RegExp(
        r'^(?:serves|servings|yield|makes)\s*:?\s*(\d+)',
        caseSensitive: false,
      ).firstMatch(line);
      if (yieldMatch != null) {
        servings = int.tryParse(yieldMatch.group(1)!);
        continue;
      }
      if (inInstructions) {
        instructions.add(line);
      } else if (inIngredients ||
          RegExp(r'^[•*\-]?\s*[\d¼½¾⅓⅔⅛⅜⅝⅞]').hasMatch(line)) {
        ingredients.add(line.replaceFirst(RegExp(r'^(?:[•*]\s*|-\s+)'), ''));
      } else {
        name ??= line;
      }
    }
    if (ingredients.isEmpty) throw const FormatException('No ingredients');
    if (ingredients.length > 80) {
      throw const FormatException('Too many ingredients');
    }
    return RecipeImportDraft(
      name: name ?? '',
      ingredients: ingredients,
      servings: servings,
      instructions: instructions.join('\n'),
      source: source,
    );
  }

  static List<RecipeImportDraft> fromHtml(String body, String source) {
    final document = html.parse(body);
    final recipes = <RecipeImportDraft>[];
    void walk(dynamic value) {
      if (value is List) {
        for (final item in value) {
          walk(item);
        }
      } else if (value is Map) {
        final types = value['@type'];
        if (types == 'Recipe' || types is List && types.contains('Recipe')) {
          final raw = value['recipeIngredient'];
          if (raw is List && raw.isNotEmpty && raw.length <= 80) {
            final steps = <String>[];
            void readSteps(dynamic node) {
              if (node is String) {
                steps.add(plain(node));
              } else if (node is List) {
                for (final item in node) {
                  readSteps(item);
                }
              } else if (node is Map) {
                if (node['text'] is String) steps.add(plain(node['text']));
                readSteps(node['itemListElement']);
              }
            }

            readSteps(value['recipeInstructions']);
            final yieldText = value['recipeYield']?.toString() ?? '';
            final count = int.tryParse(
              RegExp(r'\d+').firstMatch(yieldText)?.group(0) ?? '',
            );
            recipes.add(
              RecipeImportDraft(
                name: plain(value['name']?.toString() ?? ''),
                ingredients: raw
                    .whereType<String>()
                    .map(plain)
                    .where((s) => s.trim().isNotEmpty)
                    .toList(),
                servings: count,
                instructions: steps.join('\n'),
                source: source,
              ),
            );
          }
        }
        for (final entry in value.entries) {
          if (entry.key == '@graph' ||
              entry.key == 'mainEntity' ||
              entry.key == 'itemListElement' ||
              entry.key == 'item') {
            walk(entry.value);
          }
        }
      }
    }

    for (final script in document.querySelectorAll(
      'script[type="application/ld+json"]',
    )) {
      try {
        walk(jsonDecode(script.text));
      } on FormatException {
        /* Try remaining blocks. */
      }
    }
    if (recipes.isNotEmpty) return recipes;
    // Keep fallback focused on recipe content; never parse navigation/ad copy.
    final container = document.querySelector(
      '[itemtype*="schema.org/Recipe"], .wprm-recipe-container, .tasty-recipes, .recipe-card',
    );
    if (container == null) throw const FormatException('Recipe data not found');
    for (final element in container.querySelectorAll('script, style, nav')) {
      element.remove();
    }
    for (final element in container.querySelectorAll('li, p, h1, h2, h3, br')) {
      element.nodes.add(dom.Text('\n'));
    }
    return [fromText(container.text, source: source)];
  }
}

class ImportedIngredientLine {
  final String original;
  final String query;
  final double? amount;
  final String? unit;

  const ImportedIngredientLine(
    this.original,
    this.query,
    this.amount,
    this.unit,
  );

  /// Ranges, package sizes, cups, and counts deliberately need review.
  factory ImportedIngredientLine.parse(String original) {
    const fractions = {
      '¼': '1/4',
      '½': '1/2',
      '¾': '3/4',
      '⅓': '1/3',
      '⅔': '2/3',
      '⅛': '1/8',
      '⅜': '3/8',
      '⅝': '5/8',
      '⅞': '7/8',
    };
    var text = original.trim().replaceFirst(RegExp(r'^(?:[•*]\s*|-\s+)'), '');
    fractions.forEach((key, value) {
      text = text.replaceAll(key, ' $value');
    });
    final match = RegExp(
      r'^\s*(\d+\s+\d+/\d+|\d+/\d+|\d+(?:[.,]\d+)?)\s*(.*)$',
    ).firstMatch(text);
    if (match == null) {
      return ImportedIngredientLine(original, text, null, null);
    }
    final number = match.group(1)!;
    double? parseNumber(String raw) {
      if (raw.contains('/')) {
        final bits = raw.split('/');
        final denominator = double.tryParse(bits.last);
        if (denominator == null || denominator == 0) return null;
        return (double.tryParse(bits.first) ?? 0) / denominator;
      }
      return double.tryParse(raw.replaceAll(',', '.'));
    }

    final parts = number.trim().split(RegExp(r'\s+'));
    final values = parts.map(parseNumber).toList();
    final amount = values.contains(null)
        ? null
        : values.fold<double>(0, (a, b) => a + b!);
    var rest = match.group(2)!.trim();
    final unitMatch = RegExp(
      r'^(kilograms?|kg|grams?|g|milligrams?|mg|millilit(?:er|re)s?|ml|lit(?:er|re)s?|l|ounces?|oz|pounds?|lbs?)\b\.?\s*(.*)$',
      caseSensitive: false,
    ).firstMatch(rest);
    String? unit;
    if (unitMatch != null) {
      final word = unitMatch.group(1)!.toLowerCase();
      unit = word.startsWith('kg') || word.startsWith('kilogram')
          ? 'kg'
          : word.startsWith('mg') || word.startsWith('milligram')
          ? 'mg'
          : word.startsWith('ml') || word.startsWith('millilit')
          ? 'ml'
          : word == 'l' || word.startsWith('lit')
          ? 'l'
          : word.startsWith('oz') || word.startsWith('ounce')
          ? 'oz'
          : word.startsWith('lb') || word.startsWith('pound')
          ? 'lb'
          : 'g';
      rest = unitMatch.group(2)!.trim();
    }
    final ambiguous =
        rest.contains(RegExp(r'^[-–/\d(]')) ||
        rest.contains(RegExp(r'\b(?:to|or)\s+\d', caseSensitive: false));
    // Remove household units only from the search phrase, never infer weights.
    final query = rest
        .replaceFirst(
          RegExp(
            r'^(?:cups?|tablespoons?|tbsp|teaspoons?|tsp|cans?|cloves?|slices?)\s+(?:of\s+)?',
            caseSensitive: false,
          ),
          '',
        )
        .trim();
    return ImportedIngredientLine(
      original,
      query.isEmpty ? original : query,
      ambiguous || amount == null || !amount.isFinite || amount <= 0
          ? null
          : amount,
      ambiguous ? null : unit,
    );
  }

  double? get grams => switch (unit) {
    'g' => amount,
    'kg' => amount == null ? null : amount! * 1000,
    'mg' => amount == null ? null : amount! / 1000,
    'oz' => amount == null ? null : amount! * 28.349523125,
    'lb' => amount == null ? null : amount! * 453.59237,
    // Volume needs food-specific density; never assume oil weighs like water.
    _ => null,
  };
}
