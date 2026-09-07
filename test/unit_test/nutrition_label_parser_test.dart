import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/nutrition_label/domain/entity/nutrition_label_candidate.dart';
import 'package:opennutritracker/features/nutrition_label/domain/parser/nutrition_label_parser.dart';

String _fixture(String name) =>
    File('test/fixtures/nutrition_labels/$name.txt').readAsStringSync();

void main() {
  const parser = NutritionLabelParser();

  test('extracts a clean US label and its serving description', () {
    final result = parser.parse(_fixture('clean_us'));
    final label = result.candidates.single;

    expect(label.servingDescription, '2/3 cup');
    expect(label.servingGrams, 55);
    expect(label.value(NutritionLabelNutrient.calories), 230);
    expect(label.value(NutritionLabelNutrient.fat), 8);
    expect(label.value(NutritionLabelNutrient.saturatedFat), 1);
    expect(label.value(NutritionLabelNutrient.carbohydrates), 37);
    expect(label.value(NutritionLabelNutrient.fiber), 4);
    expect(label.value(NutritionLabelNutrient.sugars), 12);
    expect(label.value(NutritionLabelNutrient.addedSugars), 10);
    expect(label.value(NutritionLabelNutrient.protein), 3);
    expect(label.value(NutritionLabelNutrient.sodium), 160);
    expect(label.value(NutritionLabelNutrient.vitaminD), 2);
    expect(
      label.valuePer100(NutritionLabelNutrient.calories),
      closeTo(418.1818, 0.0001),
    );
  });

  test('repairs common OCR substitutions and British fibre spelling', () {
    final label = parser.parse(_fixture('noisy_ocr')).candidates.single;

    expect(label.servingGrams, 185);
    expect(label.value(NutritionLabelNutrient.fat), 2);
    expect(label.value(NutritionLabelNutrient.saturatedFat), 0);
    expect(label.value(NutritionLabelNutrient.sodium), 150);
    expect(label.value(NutritionLabelNutrient.carbohydrates), 17);
    expect(label.value(NutritionLabelNutrient.fiber), 2);
    expect(label.value(NutritionLabelNutrient.protein), 10);
  });

  test('extracts compact labels without relying on fixed line numbers', () {
    final label = parser.parse(_fixture('compact')).candidates.single;

    expect(label.servingDescription, '1 pouch');
    expect(label.servingGrams, 30);
    expect(label.value(NutritionLabelNutrient.calories), 100);
    expect(label.value(NutritionLabelNutrient.sodium), 150);
  });

  test('returns both columns and requires an explicit user selection', () {
    final result = parser.parse(_fixture('multiple_columns'));

    expect(result.requiresColumnSelection, isTrue);
    expect(result.candidates.map((candidate) => candidate.columnLabel), [
      'per serving',
      'per container',
    ]);
    expect(result.candidates[0].value(NutritionLabelNutrient.calories), 150);
    expect(result.candidates[1].value(NutritionLabelNutrient.calories), 300);
    expect(result.candidates[1].servingGrams, isNull);
  });
}
