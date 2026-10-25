import 'package:opennutritracker/features/recipes/domain/recipe_import_draft.dart';

/// Deliberately approximate kitchen defaults. Not a replacement for weighing.
/// Volumes follow the FDA household convention: cup 240 ml, tbsp 15, tsp 5.
/// Food weights and handfuls are editable product defaults, not measurements.
class EstimatedRecipePortion {
  final double grams;
  final String basis;
  final double? density;
  const EstimatedRecipePortion(this.grams, this.basis, this.density);

  static const categories = {
    // grams/cup, grams/handful, grams/piece, grams/bunch, grams/sprig
    'oil': [216.0, 0.0, 0.0, 0.0, 0.0],
    'wine': [240.0, 0.0, 0.0, 0.0, 0.0],
    'water': [240.0, 0.0, 0.0, 0.0, 0.0],
    'milk': [247.0, 0.0, 0.0, 0.0, 0.0],
    'juice': [248.0, 0.0, 0.0, 0.0, 0.0],
    'butter': [227.0, 0.0, 0.0, 0.0, 0.0],
    'honey': [340.0, 0.0, 0.0, 0.0, 0.0],
    'syrup': [320.0, 0.0, 0.0, 0.0, 0.0],
    'flour': [125.0, 0.0, 0.0, 0.0, 0.0],
    'sugar': [200.0, 0.0, 0.0, 0.0, 0.0],
    'salt': [288.0, 0.0, 0.0, 0.0, 0.0],
    'pepper': [112.0, 0.0, 0.0, 0.0, 0.0],
    'freshHerbs': [60.0, 10.0, 0.0, 30.0, 1.0],
    'leafyGreens': [30.0, 25.0, 0.0, 0.0, 0.0],
    'nuts': [140.0, 28.0, 0.0, 0.0, 0.0],
    'gratedCheese': [100.0, 25.0, 0.0, 0.0, 0.0],
    'shreddedCheese': [113.0, 28.0, 0.0, 0.0, 0.0],
    'dryRice': [185.0, 40.0, 0.0, 0.0, 0.0],
    'cookedRice': [158.0, 40.0, 0.0, 0.0, 0.0],
    'berries': [150.0, 75.0, 0.0, 0.0, 0.0],
    'vegetables': [140.0, 60.0, 0.0, 0.0, 0.0],
    'garlic': [136.0, 0.0, 3.0, 0.0, 0.0],
    'shallot': [160.0, 0.0, 40.0, 0.0, 0.0],
    'onion': [160.0, 0.0, 110.0, 0.0, 0.0],
    'lemonJuice': [248.0, 0.0, 30.0, 0.0, 0.0],
    'lemonZest': [96.0, 0.0, 6.0, 0.0, 0.0],
  };
  static double? millilitres(String? unit) => switch (unit) {
    'cup' => 240,
    'tbsp' => 15,
    'tsp' => 5,
    'ml' => 1,
    'l' => 1000,
    _ => null,
  };

  static String? category(String text, {String? hint}) {
    final value = text.toLowerCase();
    bool has(String pattern) =>
        RegExp(pattern, caseSensitive: false).hasMatch(value);
    if (has(r'\blemon\b.*\bzest\b|\bzest\b.*\blemon\b')) return 'lemonZest';
    if (has(r'\blemon\b.*\bjuice\b|\bjuice\b.*\blemon\b')) return 'lemonJuice';
    if (has(r'\boils?\b')) return 'oil';
    if (has(r'\bwine\b')) return 'wine';
    if (has(r'\b(?:water|vinegar|broth|stock)\b')) return 'water';
    if (has(r'\bmilk\b')) return 'milk';
    if (has(r'\bjuice\b')) return 'juice';
    if (has(r'\bbutter\b')) return 'butter';
    if (has(r'\bhoney\b')) return 'honey';
    if (has(r'\bsyrup\b')) return 'syrup';
    if (has(r'\bflour\b')) return 'flour';
    if (has(r'\bsugar\b')) return 'sugar';
    if (has(r'\bsalt\b')) return 'salt';
    if (has(r'\b(?:black pepper|pepper flakes|ground pepper)\b')) {
      return 'pepper';
    }
    if (has(r'\b(?:parsley|cilantro|coriander|dill|chives)\b') &&
        !has(r'\b(?:dry|dried|ground|seed)\b')) {
      return 'freshHerbs';
    }
    if (has(r'\b(?:basil|mint)\b') && !has(r'\b(?:dry|dried|ground)\b')) {
      return 'leafyGreens';
    }
    if (has(r'\b(?:spinach|lettuce|arugula|kale)\b')) return 'leafyGreens';
    if (has(r'\b(?:nuts|almonds|walnuts|cashews|peanuts|pecans)\b')) {
      return 'nuts';
    }
    if (has(r'\b(?:parmigiano|parmesan|grated cheese)\b')) {
      return 'gratedCheese';
    }
    if (has(r'\bshredded\b.*\bcheese\b|\bcheese\b.*\bshredded\b')) {
      return 'shreddedCheese';
    }
    if (has(r'\brice\b') && has(r'\b(?:uncooked|dry|raw)\b')) return 'dryRice';
    if (has(r'\brice\b') && has(r'\bcooked\b')) return 'cookedRice';
    if (has(r'\b(?:berries|strawberries|blueberries|raspberries)\b')) {
      return 'berries';
    }
    if (has(r'\bgarlic\b')) return 'garlic';
    if (has(r'\bshallot\b')) return 'shallot';
    if (has(r'\bonion\b')) return 'onion';
    return categories.containsKey(hint) ? hint : null;
  }

  static double? densityFor(String? kind) => switch (kind) {
    'oil' ||
    'wine' ||
    'water' ||
    'milk' ||
    'juice' ||
    'lemonJuice' ||
    'honey' ||
    'syrup' => categories[kind]![0] / 240,
    _ => null,
  };

  static EstimatedRecipePortion? estimate(
    String original,
    String food, {
    String? categoryHint,
  }) {
    final line = ImportedIngredientLine.parse(original);
    final kind = category('$food ${line.query}', hint: categoryHint);
    final defaults = categories[kind];
    if (defaults == null || line.amount == null || line.unit == null) {
      return null;
    }
    final unit = line.unit!;
    if (kind == 'garlic' && unit == 'piece') return null;
    final ml = millilitres(unit);
    double? perUnit = ml == null
        ? switch (unit) {
            'handful' => defaults[1],
            'piece' || 'clove' => defaults[2],
            'bunch' => defaults[3],
            'sprig' => defaults[4],
            'pinch' => defaults[0] / 240 * .3,
            'dash' => defaults[0] / 240 * .6,
            'drizzle' => kind == 'oil' ? 4.5 : null,
            _ => null,
          }
        : defaults[0] * ml / 240;
    if (perUnit == null || perUnit <= 0) return null;
    if (RegExp(r'\b(?:dry|dried)\b', caseSensitive: false).hasMatch(original) &&
        ['freshHerbs', 'leafyGreens'].contains(kind)) {
      return null;
    }
    final grams = line.amount! * perUnit;
    if (!grams.isFinite || grams <= 0 || grams > 10000) return null;
    return EstimatedRecipePortion(
      grams,
      '$original · ${perUnit.toStringAsFixed(1)} g/$unit',
      densityFor(kind),
    );
  }
}
