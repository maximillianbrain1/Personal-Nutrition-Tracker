import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/recipes/domain/recipe_import_draft.dart';

/// A conversion backed by the selected food's portion record or gram label.
/// No universal tablespoon density or average pepper weight is assumed.
class IngredientPortionConversion {
  final String label;
  final String unit;
  final double gramsPerUnit;
  final String sourceLabel;

  const IngredientPortionConversion({
    required this.label,
    required this.unit,
    required this.gramsPerUnit,
    required this.sourceLabel,
  });

  static List<IngredientPortionConversion> forFood(MealEntity meal) {
    final found = <IngredientPortionConversion>[];
    void add(String label, double weight) {
      if (!weight.isFinite || weight <= 0) return;
      final clean = label.replaceAll(RegExp(r'\([^)]*\)'), '').trim();
      if (clean.isEmpty) return;
      final header = RegExp(r'^\d|^[¼½¾⅓⅔⅛⅜⅝⅞]').hasMatch(clean)
          ? clean
          : '1 $clean';
      final parsed = ImportedIngredientLine.parse(header);
      final count = parsed.amount;
      final unit = parsed.unit;
      if (count == null || unit == null || parsed.grams != null) return;
      final name = header
          .replaceFirst(RegExp(r'^[\d.,/\s¼½¾⅓⅔⅛⅜⅝⅞]+'), '')
          .trim();
      // A bare "serving" is not a piece or a tablespoon of the recipe.
      if (RegExp(
        r'^(?:servings?|portions?)$',
        caseSensitive: false,
      ).hasMatch(name)) {
        return;
      }
      final grams = weight / count;
      if (!grams.isFinite || grams <= 0) return;
      if (found.any(
        (p) => p.label == name && (p.gramsPerUnit - grams).abs() < .0001,
      )) {
        return;
      }
      found.add(
        IngredientPortionConversion(
          label: name,
          unit: unit,
          gramsPerUnit: grams,
          sourceLabel: '$label · $weight g',
        ),
      );
    }

    for (final portion in meal.portions) {
      add(portion.label, portion.gramWeight);
    }
    final serving = meal.servingSize;
    if (serving != null) {
      // Only explicit mass is safe. A serving of 15 ml does not weigh 15 g.
      final match = RegExp(
        r'(\d+(?:[.,]\d+)?)\s*g\b',
        caseSensitive: false,
      ).allMatches(serving).lastOrNull;
      final grams = double.tryParse(
        match?.group(1)?.replaceAll(',', '.') ?? '',
      );
      if (grams != null) add(serving, grams);
    }
    return found;
  }

  /// Prefer one unambiguous matching measure. Size variants need a choice.
  static IngredientPortionConversion? suggest(
    ImportedIngredientLine line,
    List<IngredientPortionConversion> options,
  ) {
    if (line.amount == null || line.unit == null || line.grams != null) {
      return null;
    }
    var matches = options.where((option) => option.unit == line.unit).toList();
    if (line.unit == 'piece') {
      final query = _words(line.query);
      matches = matches.where((option) {
        final terms = _words(option.label);
        return terms.contains('piece') || terms.any(query.contains);
      }).toList();
    }
    if (matches.isEmpty) return null;
    final weight = matches.first.gramsPerUnit;
    if (matches.any((p) => (p.gramsPerUnit - weight).abs() > .0001)) {
      return null;
    }
    return matches.first;
  }

  static Set<String> _words(String value) => value
      .toLowerCase()
      .split(RegExp(r'[^\p{L}]+', unicode: true))
      .where((w) => w.isNotEmpty)
      .map(
        (word) => switch (word) {
          'chili' ||
          'chilis' ||
          'chile' ||
          'chiles' ||
          'chillies' ||
          'chilli' ||
          'chilies' ||
          'peppers' => 'pepper',
          _ => word.endsWith('s') ? word.substring(0, word.length - 1) : word,
        },
      )
      .toSet();
}
