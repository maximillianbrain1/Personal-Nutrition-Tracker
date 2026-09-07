enum NutritionLabelNutrient {
  calories,
  fat,
  saturatedFat,
  transFat,
  cholesterol,
  sodium,
  carbohydrates,
  fiber,
  sugars,
  addedSugars,
  protein,
  calcium,
  iron,
  potassium,
  magnesium,
  vitaminA,
  vitaminC,
  vitaminD,
  vitaminB6,
  vitaminB12,
  zinc,
  phosphorus,
  niacin,
}

class NutritionLabelCandidate {
  final String? columnLabel;
  final String? servingDescription;
  final double? servingGrams;
  final Map<NutritionLabelNutrient, double> perServing;

  const NutritionLabelCandidate({
    this.columnLabel,
    this.servingDescription,
    this.servingGrams,
    required this.perServing,
  });

  double? value(NutritionLabelNutrient nutrient) => perServing[nutrient];

  double? valuePer100(NutritionLabelNutrient nutrient) {
    final amount = value(nutrient);
    final grams = servingGrams;
    if (amount == null || grams == null || grams <= 0) return null;
    return amount * 100 / grams;
  }
}

class NutritionLabelParseResult {
  final List<NutritionLabelCandidate> candidates;

  const NutritionLabelParseResult(this.candidates);

  bool get requiresColumnSelection => candidates.length > 1;
  bool get hasNutrition =>
      candidates.any((candidate) => candidate.perServing.isNotEmpty);
}
