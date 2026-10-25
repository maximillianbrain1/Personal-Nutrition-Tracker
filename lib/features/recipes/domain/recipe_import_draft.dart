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
  final String? originalText;
  final bool generated;
  final List<String> tags;

  const RecipeImportDraft({
    required this.name,
    required this.ingredients,
    this.servings,
    this.instructions = '',
    this.source,
    this.originalText,
    this.generated = false,
    this.tags = const [],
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
        ingredients.addAll(
          splitIngredientLine(
            line.replaceFirst(RegExp(r'^(?:[•*]\s*|-\s+)'), ''),
          ),
        );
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
                    .expand(splitIngredientLine)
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
    if (container == null) {
      // Some editorial recipes publish ordinary headings and lists rather
      // than JSON-LD. Only read the adjacent recipe sections, not article
      // recommendations, navigation, or the nutrition panel.
      bool inArticle(dom.Element heading) {
        dom.Element? ancestor = heading.parent;
        var inContent = false;
        while (ancestor != null) {
          if ([
            'nav',
            'aside',
            'header',
            'footer',
          ].contains(ancestor.localName)) {
            return false;
          }
          if (['main', 'article'].contains(ancestor.localName)) {
            inContent = true;
          }
          ancestor = ancestor.parent;
        }
        return inContent;
      }

      final ingredientHeading = document
          .querySelectorAll('h2,h3,h4')
          .where(inArticle)
          .where(
            (h) => RegExp(
              r'^ingredients\s*:?$',
              caseSensitive: false,
            ).hasMatch(h.text.trim()),
          )
          .firstOrNull;
      if (ingredientHeading == null) {
        throw const FormatException('Recipe data not found');
      }
      final lines = <String>[];
      var sibling = ingredientHeading.nextElementSibling;
      while (sibling != null &&
          !RegExp(r'^h[1-6]$').hasMatch(sibling.localName ?? '')) {
        if (sibling.localName == 'ul' || sibling.localName == 'ol') {
          lines.addAll(
            sibling.children
                .where((e) => e.localName == 'li')
                .map((e) => e.text.trim()),
          );
        }
        sibling = sibling.nextElementSibling;
      }
      if (lines.isEmpty || lines.length > 80) {
        throw const FormatException('Recipe ingredients not found');
      }
      final steps = <String>[];
      if (sibling != null &&
          RegExp(
            r'^(instructions|directions|method|preparation)\s*:?$',
            caseSensitive: false,
          ).hasMatch(sibling.text.trim())) {
        sibling = sibling.nextElementSibling;
        while (sibling != null &&
            !RegExp(r'^h[1-6]$').hasMatch(sibling.localName ?? '')) {
          if (sibling.localName == 'ol' || sibling.localName == 'ul') {
            steps.addAll(
              sibling.children
                  .where((e) => e.localName == 'li')
                  .map((e) => e.text.trim()),
            );
          } else if (sibling.localName == 'p') {
            steps.add(sibling.text.trim());
          }
          sibling = sibling.nextElementSibling;
        }
      }
      return [
        RecipeImportDraft(
          name: document.querySelector('h1')?.text.trim() ?? '',
          ingredients: lines.expand(splitIngredientLine).toList(),
          instructions: steps.join('\n'),
          source: source,
        ),
      ];
    }
    for (final element in container.querySelectorAll('script, style, nav')) {
      element.remove();
    }
    for (final element in container.querySelectorAll('li, p, h1, h2, h3, br')) {
      element.nodes.add(dom.Text('\n'));
    }
    return [fromText(container.text, source: source)];
  }
}

/// Split only when a connector introduces another explicit quantity.
/// "Salt and pepper" remains one line; peppers plus measured sauce do not.
List<String> splitIngredientLine(String line) => line
    .split(
      RegExp(
        r'(?:\s+(?:plus|plu|and)\s+|\s*\+\s*)(?=[\d¼½¾⅓⅔⅛⅜⅝⅞])',
        caseSensitive: false,
      ),
    )
    .map((part) => part.trim().replaceFirst(RegExp(r',\s*$'), ''))
    .where((part) => part.isNotEmpty)
    .toList();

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

  factory ImportedIngredientLine.parse(String original) {
    // Published mass equivalents are better than converting a household
    // measure. Preserve the original line, but remove the equivalence from
    // the food search. Do not interpret package counts or amount ranges here.
    final equivalent = RegExp(
      r'\(\s*(\d+(?:[.,]\d+)?)\s*(g|grams?|kg|kilograms?)\s*\)',
      caseSensitive: false,
    ).firstMatch(original);
    if (equivalent != null &&
        !RegExp(
          r'\b(?:cans?|packages?|packs?|jars?|bottles?)\b',
          caseSensitive: false,
        ).hasMatch(original)) {
      final cleaned = original
          .replaceRange(equivalent.start, equivalent.end, '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      final base = ImportedIngredientLine.parse(cleaned);
      if (base.amount != null &&
          base.unit != null &&
          !RegExp(
            r'\b(?:or|to)\s+\d',
            caseSensitive: false,
          ).hasMatch(cleaned)) {
        final weight = double.tryParse(
          equivalent.group(1)!.replaceAll(',', '.'),
        );
        final multiplier = equivalent.group(2)!.toLowerCase().startsWith('k')
            ? 1000
            : 1;
        if (weight != null && weight.isFinite && weight > 0) {
          return ImportedIngredientLine(
            original,
            base.query,
            weight * multiplier,
            'g',
          );
        }
      }
    }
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
    text = text.replaceFirst(
      RegExp(
        r'^a\s+(?=hand\s*full?|handful|pinch|dash|drizzle|bunch|sprig)',
        caseSensitive: false,
      ),
      '1 ',
    );
    if (RegExp(
      r'^(hand\s*full?|handful|pinch|dash|drizzle|bunch|sprig)\b',
      caseSensitive: false,
    ).hasMatch(text)) {
      text = '1 $text';
    }
    final citrus = RegExp(
      r'^(juice|zest)\s+of\s+(.+)$',
      caseSensitive: false,
    ).firstMatch(text);
    if (citrus != null) {
      text = '${citrus.group(2)} ${citrus.group(1)!.toLowerCase()}';
    }
    fractions.forEach((key, value) {
      text = text.replaceAll(key, ' $value');
    });
    final match = RegExp(
      r'^\s*(\d+\s+\d+/\d+|\d+/\d+|\d+(?:[.,]\d+)?)\s*(.*)$',
    ).firstMatch(text);
    if (match == null) {
      return ImportedIngredientLine(
        original,
        cleanRecipeFoodQuery(text),
        null,
        null,
      );
    }
    double? number(String raw) {
      if (raw.contains('/')) {
        final bits = raw.split('/');
        final denominator = double.tryParse(bits.last);
        if (denominator == null || denominator == 0) return null;
        return (double.tryParse(bits.first) ?? 0) / denominator;
      }
      return double.tryParse(raw.replaceAll(',', '.'));
    }

    final values = match
        .group(1)!
        .trim()
        .split(RegExp(r'\s+'))
        .map(number)
        .toList();
    final amount = values.contains(null)
        ? null
        : values.fold<double>(0, (a, b) => a + b!);
    var rest = match.group(2)!.trim();
    final unitMatch = RegExp(
      r'^(kilograms?|kg|grams?|g|milligrams?|mg|millilit(?:er|re)s?|ml|lit(?:er|re)s?|l|ounces?|oz|pounds?|lbs?|table\s*spoons?|tbsp|tbs|tea\s*spoons?|tsp|cups?|hand\s*full?s?|handfuls?|pinches|pinch|dashes|dash|drizzles?|bunches|bunch|sprigs?|cloves?|slices?|cans?|pieces?)\b\.?\s*(.*)$',
      caseSensitive: false,
    ).firstMatch(rest);
    String? unit;
    if (unitMatch != null) {
      unit = normalizedRecipeUnit(unitMatch.group(1)!);
      rest = unitMatch
          .group(2)!
          .trim()
          .replaceFirst(RegExp(r'^of\s+', caseSensitive: false), '');
    } else if (amount != null) {
      unit = 'piece';
      final suffix = RegExp(
        r'^(.*?)\s+(cloves?|slices?|pieces?)(?=\s|$)(.*)$',
        caseSensitive: false,
      ).firstMatch(rest);
      if (suffix != null) {
        unit = normalizedRecipeUnit(suffix.group(2)!);
        rest = '${suffix.group(1)} ${suffix.group(3)}'.trim();
      }
    }
    final ambiguous =
        rest.contains(RegExp(r'^(?:x\s*)?[-–/\d(]', caseSensitive: false)) ||
        rest.contains(RegExp(r'\b(?:to|or)\s+\d', caseSensitive: false));
    return ImportedIngredientLine(
      original,
      cleanRecipeFoodQuery(rest.isEmpty ? original : rest),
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
    // Volume and counts are resolved using this food's measured portions.
    _ => null,
  };
}

String? normalizedRecipeUnit(String text) {
  final word = text.toLowerCase().replaceAll(RegExp(r'[.\s]'), '');
  if (RegExp(r'^(tbsp|tbs|tablespoons?)$').hasMatch(word)) return 'tbsp';
  if (RegExp(r'^(tsp|teaspoons?)$').hasMatch(word)) return 'tsp';
  if (RegExp(r'^cups?$').hasMatch(word)) return 'cup';
  if (RegExp(r'^handfull?s?$').hasMatch(word)) return 'handful';
  if (word == 'pinch' || word == 'pinches') return 'pinch';
  if (word == 'dash' || word == 'dashes') return 'dash';
  if (word == 'bunch' || word == 'bunches') return 'bunch';
  if (RegExp(r'^drizzles?$').hasMatch(word)) return 'drizzle';
  if (RegExp(r'^sprigs?$').hasMatch(word)) return 'sprig';
  if (RegExp(r'^(kg|kilograms?)$').hasMatch(word)) return 'kg';
  if (RegExp(r'^(g|grams?)$').hasMatch(word)) return 'g';
  if (RegExp(r'^(mg|milligrams?)$').hasMatch(word)) return 'mg';
  if (RegExp(r'^(ml|milliliters?|millilitres?)$').hasMatch(word)) return 'ml';
  if (RegExp(r'^(l|liters?|litres?)$').hasMatch(word)) return 'l';
  if (RegExp(r'^(oz|ounces?)$').hasMatch(word)) return 'oz';
  if (RegExp(r'^(lb|lbs|pounds?)$').hasMatch(word)) return 'lb';
  for (final kind in ['clove', 'slice', 'can', 'piece']) {
    if (word == kind || word == '${kind}s') return kind;
  }
  return null;
}

/// Search food names, not shopping prices or cooking directions. Original
/// ingredient text is retained separately for review and unfinished drafts.
String cleanRecipeFoodQuery(String text) {
  var query = text.replaceAllMapped(RegExp(r'\([^)]*\)'), (match) {
    final note = match
        .group(0)!
        .substring(1, match.group(0)!.length - 1)
        .trim();
    if (RegExp(
      r'^(for|from|as|about|approx|optional|see|to|plus)\b',
      caseSensitive: false,
    ).hasMatch(note)) {
      return ' ';
    }
    final state = RegExp(
      r'\b(raw|cooked|uncooked|dry|dried|drained|boneless|skinless)\b',
      caseSensitive: false,
    ).allMatches(note).map((m) => m.group(0)!).join(' ');
    return ' $state ';
  });
  query = query.replaceFirst(
    RegExp(
      r',\s*(?:at\b|finely\b|chopped\b|minced\b|diced\b|mashed\b|packed\b|optional\b|peeled\b|divided\b|softened\b|melted\b|room\b|to taste\b|for serving\b|plus\b).*$',
      caseSensitive: false,
    ),
    '',
  );
  query = query.replaceFirst(
    RegExp(
      r'^(?:x\s*)?\d+(?:[.,]\d+)?\s*(?:oz|ounces?|g|grams?|kg|ml)\.?\s*(?:cans?|packages?|packs?|jars?|bottles?)\s+(?:of\s+)?',
      caseSensitive: false,
    ),
    '',
  );
  query = query.replaceFirst(
    RegExp(
      r'^(?:cans?|packages?|packs?|jars?|bottles?)\s+(?:of\s+)?',
      caseSensitive: false,
    ),
    '',
  );
  return query.replaceAll(RegExp(r'\s+'), ' ').trim();
}
