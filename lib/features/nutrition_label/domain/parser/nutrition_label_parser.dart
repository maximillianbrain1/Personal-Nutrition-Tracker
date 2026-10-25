import 'package:opennutritracker/features/nutrition_label/domain/entity/nutrition_label_candidate.dart';

class NutritionLabelParser {
  const NutritionLabelParser();

  static final _columnHeaders = <List<String>>[
    ['per serving', 'per container'],
    ['as packaged', 'as prepared'],
  ];

  NutritionLabelParseResult parse(String rawText) {
    final text = _normalize(rawText);
    final serving = _parseServing(text);
    final headers = _detectColumnHeaders(text);
    final columnCount = headers?.length ?? 1;
    final valuesByNutrient = <NutritionLabelNutrient, List<double>>{};

    for (final spec in _specs) {
      final values = _findValues(text, spec, columnCount);
      if (values.isNotEmpty) valuesByNutrient[spec.nutrient] = values;
    }

    final candidates = List.generate(columnCount, (column) {
      final values = <NutritionLabelNutrient, double>{};
      for (final entry in valuesByNutrient.entries) {
        if (column < entry.value.length) {
          values[entry.key] = entry.value[column];
        }
      }
      return NutritionLabelCandidate(
        columnLabel: headers?[column],
        servingDescription: serving.$1,
        // A second column can describe a whole container or a prepared food,
        // whose mass is not necessarily the printed serving mass. Leave it
        // blank for explicit review instead of silently applying column one.
        servingGrams: headers?[column] == 'per 100 g'
            ? 100
            : headers?[column] == 'per serving'
            ? serving.$2
            : column == 0
            ? serving.$2
            : null,
        perServing: values,
      );
    });
    return NutritionLabelParseResult(candidates);
  }

  (String?, double?) _parseServing(String text) {
    final match = RegExp(
      r'serving\s*size\s*:?\s*(.*?)\s*\(?\s*(\d+(?:\.\d+)?)\s*g\b',
      caseSensitive: false,
    ).firstMatch(text);
    if (match == null) return (null, null);
    var description = match.group(1)?.trim();
    description = description
        ?.replaceAll(RegExp(r'[\s,(]+$'), '')
        .replaceAll(RegExp(r'^[:\s]+'), '');
    return (
      description == null || description.isEmpty ? null : description,
      double.tryParse(match.group(2)!),
    );
  }

  List<String>? _detectColumnHeaders(String text) {
    final per100 = RegExp(r'per\s*100\s*g\b').firstMatch(text);
    if (per100 != null) {
      final serving = text.indexOf('per serving');
      if (serving < 0) return ['per 100 g'];
      return serving < per100.start
          ? ['per serving', 'per 100 g']
          : ['per 100 g', 'per serving'];
    }
    for (final pair in _columnHeaders) {
      if (pair.every(text.contains)) return pair;
    }
    return null;
  }

  List<double> _findValues(String text, _NutrientSpec spec, int columnCount) {
    final match = spec.pattern.firstMatch(text);
    if (match == null) return const [];
    final tailStart = match.end;
    final lineEnd = text.indexOf('\n', tailStart);
    final tail = text.substring(
      tailStart,
      lineEnd == -1 ? (tailStart + 70).clamp(tailStart, text.length) : lineEnd,
    );
    final matches = spec.unit == null
        ? RegExp(r'\d+(?:\.\d+)?').allMatches(tail)
        : RegExp(r'(\d+(?:\.\d+)?)\s*(mcg|µg|ug|mg|g)\b').allMatches(tail);
    final values = <double>[];
    for (final valueMatch in matches) {
      final raw = double.tryParse(
        spec.unit == null ? valueMatch.group(0)! : valueMatch.group(1)!,
      );
      if (raw == null) continue;
      if (spec.unit == null) {
        values.add(raw);
      } else {
        values.add(_convertUnit(raw, valueMatch.group(2)!, spec.unit!));
      }
      if (values.length == columnCount) break;
    }
    if (values.isEmpty && spec.nutrient == NutritionLabelNutrient.addedSugars) {
      final prefix = text.substring(
        (match.start - 24).clamp(0, match.start),
        match.start,
      );
      final preceding = RegExp(
        r'(\d+(?:\.\d+)?)\s*(mcg|µg|ug|mg|g)\s*$',
      ).firstMatch(prefix);
      final raw = double.tryParse(preceding?.group(1) ?? '');
      if (raw != null) {
        values.add(_convertUnit(raw, preceding!.group(2)!, spec.unit!));
      }
    }
    return values;
  }

  double _convertUnit(double value, String input, String output) {
    final normalizedInput = switch (input) {
      'ug' || 'µg' => 'mcg',
      _ => input,
    };
    if (normalizedInput == output) return value;
    final milligrams = switch (normalizedInput) {
      'g' => value * 1000,
      'mg' => value,
      'mcg' => value / 1000,
      _ => value,
    };
    return switch (output) {
      'g' => milligrams / 1000,
      'mg' => milligrams,
      'mcg' => milligrams * 1000,
      _ => value,
    };
  }

  String _normalize(String input) => input
      .toLowerCase()
      .replaceAll('\r', '\n')
      .replaceAll('’', "'")
      .replaceAll(',', '.')
      .replaceAll(RegExp(r'tota[i|]'), 'total')
      .replaceAll(RegExp(r'sod(?:i|l|\|)um'), 'sodium')
      .replaceAll(RegExp(r'prote(?:i|l|\|)n'), 'protein')
      .replaceAll(RegExp(r'carbohydrat[e|c]'), 'carbohydrate')
      .replaceAll(RegExp(r'\bo(?=\s*(?:g|mg|mcg|µg))'), '0')
      .replaceAll(RegExp(r'(?<=\d)[oO](?=\s*(?:g|mg|mcg|µg))'), '0')
      .replaceAll(RegExp(r'[ \t]+'), ' ');
}

class _NutrientSpec {
  final NutritionLabelNutrient nutrient;
  final RegExp pattern;
  final String? unit;

  _NutrientSpec(this.nutrient, String aliases, this.unit)
    : pattern = RegExp(aliases, caseSensitive: false);
}

final _specs = <_NutrientSpec>[
  _NutrientSpec(NutritionLabelNutrient.addedSugars, r'added\s+sugars?', 'g'),
  _NutrientSpec(NutritionLabelNutrient.saturatedFat, r'saturated\s+fat', 'g'),
  _NutrientSpec(NutritionLabelNutrient.transFat, r'trans\s+fat', 'g'),
  _NutrientSpec(NutritionLabelNutrient.fat, r'total\s+fat', 'g'),
  _NutrientSpec(NutritionLabelNutrient.cholesterol, r'cholesterol', 'mg'),
  _NutrientSpec(NutritionLabelNutrient.sodium, r'sodium', 'mg'),
  _NutrientSpec(
    NutritionLabelNutrient.carbohydrates,
    r'total\s+(?:carbohydrates?|carbs?)',
    'g',
  ),
  _NutrientSpec(NutritionLabelNutrient.fiber, r'dietary\s+fib(?:er|re)', 'g'),
  _NutrientSpec(NutritionLabelNutrient.sugars, r'total\s+sugars?', 'g'),
  _NutrientSpec(NutritionLabelNutrient.protein, r'protein', 'g'),
  _NutrientSpec(NutritionLabelNutrient.calcium, r'calcium', 'mg'),
  _NutrientSpec(NutritionLabelNutrient.iron, r'iron', 'mg'),
  _NutrientSpec(NutritionLabelNutrient.potassium, r'potassium', 'mg'),
  _NutrientSpec(NutritionLabelNutrient.magnesium, r'magnesium', 'mg'),
  _NutrientSpec(NutritionLabelNutrient.vitaminA, r'vitamin\s+a', 'mcg'),
  _NutrientSpec(NutritionLabelNutrient.vitaminC, r'vitamin\s+c', 'mg'),
  _NutrientSpec(NutritionLabelNutrient.vitaminD, r'vitamin\s+d', 'mcg'),
  _NutrientSpec(NutritionLabelNutrient.vitaminB6, r'vitamin\s+b\s*6', 'mg'),
  _NutrientSpec(NutritionLabelNutrient.vitaminB12, r'vitamin\s+b\s*12', 'mcg'),
  _NutrientSpec(NutritionLabelNutrient.zinc, r'zinc', 'mg'),
  _NutrientSpec(NutritionLabelNutrient.phosphorus, r'phosphorus', 'mg'),
  _NutrientSpec(NutritionLabelNutrient.niacin, r'niacin', 'mg'),
  _NutrientSpec(NutritionLabelNutrient.calories, r'calories?', null),
];
