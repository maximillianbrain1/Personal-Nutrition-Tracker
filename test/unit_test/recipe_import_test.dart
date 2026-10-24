import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/recipes/domain/recipe_import_draft.dart';

void main() {
  test(
    'extracts recipe from JSON-LD graph and nested instruction sections',
    () {
      final data = {
        '@graph': [
          {'@type': 'WebPage', 'name': 'Ignore navigation'},
          {
            '@type': ['Recipe'],
            'name': 'Chicken &amp; rice',
            'recipeYield': ['4 servings'],
            'recipeIngredient': ['300 g chicken, raw', '150 g dry rice'],
            'recipeInstructions': [
              {
                '@type': 'HowToSection',
                'itemListElement': [
                  {'@type': 'HowToStep', 'text': '<p>Cook the rice.</p>'},
                  {'@type': 'HowToStep', 'text': 'Cook chicken and serve.'},
                ],
              },
            ],
            'nutrition': {'calories': '99999 kcal'},
          },
        ],
      };
      final result = RecipeImportDraft.fromHtml(
        '<script type="application/ld+json">${jsonEncode(data)}</script>',
        'https://example.org/recipe',
      ).single;
      expect(result.name, 'Chicken & rice');
      expect(result.ingredients, ['300 g chicken, raw', '150 g dry rice']);
      expect(result.servings, 4);
      expect(result.instructions, 'Cook the rice.\nCook chicken and serve.');
      expect(result.source, 'https://example.org/recipe');
    },
  );

  test('malformed blocks do not hide later valid recipes', () {
    final result = RecipeImportDraft.fromHtml('''
      <script type="application/ld+json">{bad}</script>
      <script type="application/ld+json">[
        {"@type":"Recipe","name":"A","recipeIngredient":["100 g rice"]},
        {"@type":"Recipe","name":"B","recipeIngredient":["200 g chicken"]}
      ]</script>''', 'https://example.org');
    expect(result.map((r) => r.name), ['A', 'B']);
  });

  test('blocked pages fail instead of treating navigation as ingredients', () {
    expect(
      () => RecipeImportDraft.fromHtml(
        '<html>Sign in to read</html>',
        'https://example.org',
      ),
      throwsFormatException,
    );
  });

  test(
    'pasted text and OCR preserve ingredients and instructions separately',
    () {
      final result = RecipeImportDraft.fromText('''Chicken bowls
Serves 2
Ingredients
• 300 g chicken breast
150 g dry rice
Salt to taste
Instructions
1. Cook the rice.
2. Add the chicken.
''');
      expect(result.name, 'Chicken bowls');
      expect(result.servings, 2);
      expect(result.ingredients, [
        '300 g chicken breast',
        '150 g dry rice',
        'Salt to taste',
      ]);
      expect(result.instructions, '1. Cook the rice.\n2. Add the chicken.');
    },
  );

  test('metric, imperial, decimal, fraction and mixed quantities', () {
    for (final entry in <String, double>{
      '300 g chicken': 300,
      '1.5 kg potatoes': 1500,
      '0,5 kg rice': 500,
      '1/2 lb chicken': 226.796185,
      '1½ oz cheese': 42.5242846875,
      '½ kg flour': 500,
      '1 1/4 kg flour': 1250,
      '500 mg salt': .5,
    }.entries) {
      expect(
        ImportedIngredientLine.parse(entry.key).grams,
        closeTo(entry.value, .00001),
        reason: entry.key,
      );
    }
  });

  test('ambiguous weights never silently turn into grams', () {
    for (final line in [
      '1 cup rice',
      '2 eggs',
      '2 tbsp oil',
      '200 ml oil',
      '1 (400 g) can beans',
      '100-200 g chicken',
      '1 to 2 kg potatoes',
      '0 g salt',
      '-1 g salt',
      '1/0 kg rice',
      'Salt to taste',
    ]) {
      expect(ImportedIngredientLine.parse(line).grams, isNull, reason: line);
    }
  });

  test('food search retains raw/cooked qualifiers', () {
    expect(ImportedIngredientLine.parse('150 g dry rice').query, 'dry rice');
    expect(
      ImportedIngredientLine.parse('1 cup cooked rice').query,
      'cooked rice',
    );
  });
}
