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
  test(
    'published gram equivalents override household measures without polluting food searches',
    () {
      for (final entry in <String, double>{
        '8 tablespoons (113g) unsalted butter, at cool room temperature': 113,
        '1 1/2 cups (340g) bananas, mashed': 340,
        '2/3 cup (142g) brown sugar, packed': 142,
      }.entries) {
        final parsed = ImportedIngredientLine.parse(entry.key);
        expect(parsed.grams, entry.value);
        expect(parsed.query, isNot(contains('g)')));
      }
      expect(ImportedIngredientLine.parse('1 (400 g) can beans').grams, isNull);
      expect(
        ImportedIngredientLine.parse('1-2 cups (150g) rice').grams,
        isNull,
      );
    },
  );
  test(
    'editorial ingredient and instruction lists exclude nutrition and sidebar content',
    () {
      final draft = RecipeImportDraft.fromHtml(
        '<main><h1>Example soup</h1><div><h2>Ingredients</h2><ul><li>1 cup beans</li><li>2 tbsp oil</li></ul><h2>Instructions</h2><ol><li>Cook the beans.</li></ol><h2>Nutrition</h2><ul><li>Calories 200</li></ul></div></main>',
        'https://example.org',
      ).single;
      expect(draft.name, 'Example soup');
      expect(draft.ingredients, ['1 cup beans', '2 tbsp oil']);
      expect(draft.instructions, 'Cook the beans.');
      expect(draft.servings, isNull);
    },
  );
  test(
    'food lookup removes costs and preparation notes but keeps ingredient identity',
    () {
      for (final entry in {
        '2 Tbsp olive oil (\$0.22)': 'olive oil',
        '1 yellow onion (about ½ cup when diced, \$0.70)': 'yellow onion',
        '3 15 oz. cans black beans (with liquid, \$2.64*)': 'black beans',
        '1 1/2 cups (340g) bananas, mashed': 'bananas',
        '3 Tablespoons adobo sauce (from a can of chipotle peppers in adobo sauce)':
            'adobo sauce',
        '1 lime (for squeezing on top of cooked chicken)': 'lime',
        'salt (to taste, \$0.02)': 'salt',
        '150 g chicken thighs (boneless, skinless)':
            'chicken thighs boneless skinless',
      }.entries) {
        final parsed = ImportedIngredientLine.parse(entry.key);
        expect(parsed.query, entry.value, reason: entry.key);
        expect(parsed.original, entry.key);
      }
      final garlic = ImportedIngredientLine.parse(
        '9 garlic cloves (approx 1 small bulb of garlic)',
      );
      expect(garlic.unit, 'clove');
      expect(garlic.query, 'garlic');
      expect(garlic.amount, 9);
      expect(
        ImportedIngredientLine.parse('2 x 400g cans chickpeas drained').amount,
        isNull,
      );
      expect(
        ImportedIngredientLine.parse('2 x 400g cans chickpeas drained').grams,
        isNull,
      );
    },
  );
}
