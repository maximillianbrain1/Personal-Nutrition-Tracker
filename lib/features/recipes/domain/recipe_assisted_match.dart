import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_nutriments_dbo.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/recipes/domain/estimated_recipe_portion.dart';
import 'package:opennutritracker/core/domain/entity/recipe_ingredient_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/resolve_parsed_meals_usecase.dart';
import 'package:opennutritracker/features/recipes/domain/ingredient_portion_conversion.dart';
import 'package:opennutritracker/features/recipes/domain/recipe_import_draft.dart';

/// A model selects identities and portion records; code computes every weight.
class RecipeAssistedMatch {
  final ResolvedMealItem item;
  final bool selectedByModel;
  final bool requiresChoice;
  final int? portionIndex;
  final String? portionCategory;
  final double? preferredGramsPerUnit;
  const RecipeAssistedMatch(
    this.item, {
    this.selectedByModel = false,
    this.requiresChoice = false,
    this.portionIndex,
    this.portionCategory,
    this.preferredGramsPerUnit,
  });

  RecipeIngredientEntity? suggestion(String original) {
    final meal = item.selected;
    if (requiresChoice ||
        meal == null ||
        (!selectedByModel && item.confidence < 0.8) ||
        meal.nutriments.energyKcal100 == null) {
      return null;
    }
    final line = ImportedIngredientLine.parse(original);
    final options = IngredientPortionConversion.forFood(meal);
    final explicit = portionIndex;
    IngredientPortionConversion? measure;
    if (explicit != null &&
        explicit >= 0 &&
        explicit < options.length &&
        options[explicit].unit == line.unit) {
      measure = options[explicit];
    }
    measure ??= IngredientPortionConversion.suggest(line, options);
    final estimate = EstimatedRecipePortion.estimate(
      original,
      meal.name ?? item.parsed.query,
      categoryHint: portionCategory,
    );
    final documented =
        line.grams ??
        (line.amount != null && measure != null
            ? line.amount! * measure.gramsPerUnit
            : null);
    final preferred =
        preferredGramsPerUnit != null &&
            line.amount != null &&
            line.grams == null
        ? preferredGramsPerUnit! * line.amount!
        : null;
    final grams = preferred ?? documented ?? estimate?.grams;
    var basis = preferred != null
        ? '$original · ${preferredGramsPerUnit!.toStringAsFixed(1)} g/${line.unit} ↺'
        : documented == null
        ? estimate?.basis
        : null;
    var snapshot = meal;
    if (meal.isLiquid) {
      final ml = EstimatedRecipePortion.millilitres(measure?.unit);
      final preferredMl = EstimatedRecipePortion.millilitres(line.unit);
      final measuredDensity =
          preferredGramsPerUnit != null && preferredMl != null
          ? preferredGramsPerUnit! / preferredMl
          : measure != null && ml != null
          ? measure.gramsPerUnit / ml
          : null;
      final kind = EstimatedRecipePortion.category(
        '${meal.name} ${item.parsed.query}',
        hint: portionCategory,
      );
      final density =
          measuredDensity ?? EstimatedRecipePortion.densityFor(kind);
      if (density == null || !density.isFinite || density <= 0) return null;
      snapshot = _perGramSnapshot(meal, density);
      if (measuredDensity == null) {
        basis = '${basis ?? original} · ${density.toStringAsFixed(3)} g/ml';
      }
    }
    if (grams == null || !grams.isFinite || grams <= 0) return null;
    return RecipeIngredientEntity(
      snapshotMeal: snapshot,
      amount: grams,
      unit: 'g',
      convertedAmountG: grams,
      estimatedWeightBasis: basis,
      sourceQuantityLine: basis == null ? null : original,
    );
  }

  RecipeAssistedMatch remembering(String original, List<RecipeEntity> recipes) {
    final meal = item.selected;
    final line = ImportedIngredientLine.parse(original);
    if (meal == null || line.unit == null || line.grams != null) return this;
    final newest = [...recipes]
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    for (final recipe in newest) {
      for (final ingredient in recipe.ingredients) {
        if (ingredient.isPending ||
            ingredient.isEstimated ||
            ingredient.sourceQuantityLine == null) {
          continue;
        }
        final previous = ImportedIngredientLine.parse(
          ingredient.sourceQuantityLine!,
        );
        final sameFood =
            meal.code != null && ingredient.snapshotMeal.code != null
            ? meal.source == ingredient.snapshotMeal.source &&
                  meal.code == ingredient.snapshotMeal.code
            : meal.name == ingredient.snapshotMeal.name;
        if (!sameFood ||
            previous.unit != line.unit ||
            previous.query.toLowerCase() != line.query.toLowerCase() ||
            previous.amount == null ||
            previous.amount! <= 0) {
          continue;
        }
        final perUnit = ingredient.convertedAmountG / previous.amount!;
        if (!perUnit.isFinite || perUnit <= 0 || perUnit > 10000) continue;
        return RecipeAssistedMatch(
          item,
          selectedByModel: selectedByModel,
          requiresChoice: requiresChoice,
          portionIndex: portionIndex,
          portionCategory: portionCategory,
          preferredGramsPerUnit: perUnit,
        );
      }
    }
    return this;
  }

  MealEntity _perGramSnapshot(MealEntity meal, double density) {
    // Liquid records publish nutrients per 100 ml. Convert every known field
    // to per 100 g, so multiplying by estimated grams preserves nutrition.
    final nutrients = MealNutrimentsDBO.fromProductNutrimentsEntity(
      meal.nutriments,
    ).toJson();
    final scaled = {
      for (final entry in nutrients.entries)
        entry.key: entry.value is num
            ? (entry.value as num) / density
            : entry.value,
    };
    final json = MealDBO.fromMealEntity(meal).toJson();
    json['nutriments'] = scaled;
    json['mealUnit'] = 'g';
    json['mealQuantity'] = '100';
    json['servingQuantity'] = null;
    json['servingUnit'] = null;
    json['servingSize'] = null;
    return MealEntity.fromMealDBO(MealDBO.fromJson(json));
  }

  String? conversionBasis(String original) {
    final meal = item.selected;
    if (meal == null) return null;
    final line = ImportedIngredientLine.parse(original);
    if (line.grams != null) return null;
    final options = IngredientPortionConversion.forFood(meal);
    final index = portionIndex;
    if (index != null &&
        index >= 0 &&
        index < options.length &&
        options[index].unit == line.unit) {
      return options[index].sourceLabel;
    }
    return IngredientPortionConversion.suggest(line, options)?.sourceLabel;
  }
}
