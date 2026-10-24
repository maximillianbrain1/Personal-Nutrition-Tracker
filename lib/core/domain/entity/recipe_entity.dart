import 'package:equatable/equatable.dart';
import 'package:opennutritracker/core/data/dbo/meal_nutriments_dbo.dart';
import 'package:opennutritracker/core/data/dbo/recipe_dbo.dart';
import 'package:opennutritracker/core/domain/entity/recipe_ingredient_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';

class RecipeEntity extends Equatable {
  final String id;
  final String name;
  final String? description;
  final List<RecipeIngredientEntity> ingredients;
  final double totalWeightG;
  final MealNutrimentsEntity aggregatedNutrimentsPer100;
  final DateTime createdAt;
  final DateTime updatedAt;
  final int? servingsCount;
  // Free-text categorization. Empty list = uncategorized. Stored on the
  // entity as non-nullable for ergonomics; the DBO carries a nullable list
  // for backwards compat with older saved records.
  final List<String> tags;
  // Relative slug (e.g. `recipe_images/<id>.webp`) under the app's private
  // documents directory. Null when no photo has been attached. Callers
  // resolve the absolute path via `path_provider` at read/write time so
  // we never persist a stale sandbox-specific prefix.
  final String? imagePath;
  final String? cookedYieldIngredientFingerprint;
  final DateTime? cookedYieldMeasuredAt;
  final String? cookedYieldSource;

  const RecipeEntity({
    required this.id,
    required this.name,
    required this.description,
    required this.ingredients,
    required this.totalWeightG,
    required this.aggregatedNutrimentsPer100,
    required this.createdAt,
    required this.updatedAt,
    required this.servingsCount,
    this.tags = const [],
    this.imagePath,
    this.cookedYieldIngredientFingerprint,
    this.cookedYieldMeasuredAt,
    this.cookedYieldSource,
  });

  bool get hasPendingIngredients => ingredients.any((i) => i.isPending);

  String get currentIngredientFingerprint => ingredientFingerprint(ingredients);

  double get ingredientWeightG => ingredients.fold(
    0,
    (total, ingredient) => total + ingredient.convertedAmountG,
  );

  bool get hasValidCookedYield =>
      totalWeightG > 0 &&
      cookedYieldIngredientFingerprint != null &&
      cookedYieldIngredientFingerprint == currentIngredientFingerprint;

  // Recipes saved before cooked-yield revision tracking may already contain a
  // deliberate total-weight override. Preserve that value and migrate it to a
  // fingerprint the next time the recipe is saved.
  bool get hasLegacyWeightOverride =>
      cookedYieldIngredientFingerprint == null &&
      totalWeightG > 0 &&
      (totalWeightG - ingredientWeightG).abs() > 0.01;

  bool get hasUsableCookedYield =>
      hasValidCookedYield || hasLegacyWeightOverride;

  static String ingredientFingerprint(
    List<RecipeIngredientEntity> ingredients,
  ) {
    final canonical = ingredients
        .map((ingredient) {
          final meal = ingredient.snapshotMeal;
          return [
            meal.source.name,
            meal.code ?? '',
            meal.name ?? '',
            ingredient.unit,
            if (ingredient.pendingImportLine != null) ingredient.pendingImportLine!,
            ingredient.amount.toStringAsPrecision(15),
            ingredient.convertedAmountG.toStringAsPrecision(15),
          ].join('|');
        })
        .join('\n');
    // FNV-1a produces a compact deterministic revision marker. This is not a
    // security hash; it only detects whether the ingredient snapshot changed.
    var hash = 0x811c9dc5;
    for (final unit in canonical.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }

  factory RecipeEntity.fromDBO(RecipeDBO dbo) {
    return RecipeEntity(
      id: dbo.id,
      name: dbo.name,
      description: dbo.description,
      ingredients: dbo.ingredients.map(RecipeIngredientEntity.fromDBO).toList(),
      totalWeightG: dbo.totalWeightG,
      aggregatedNutrimentsPer100: MealNutrimentsEntity.fromMealNutrimentsDBO(
        dbo.aggregatedNutrimentsPer100,
      ),
      createdAt: dbo.createdAt,
      updatedAt: dbo.updatedAt,
      servingsCount: dbo.servingsCount,
      tags: dbo.tags ?? const [],
      imagePath: dbo.imagePath,
      cookedYieldIngredientFingerprint: dbo.cookedYieldIngredientFingerprint,
      cookedYieldMeasuredAt: dbo.cookedYieldMeasuredAt,
      cookedYieldSource: dbo.cookedYieldSource,
    );
  }

  RecipeDBO toDBO() {
    return RecipeDBO(
      id: id,
      name: name,
      description: description,
      ingredients: ingredients.map((i) => i.toDBO()).toList(),
      totalWeightG: totalWeightG,
      aggregatedNutrimentsPer100: MealNutrimentsDBO.fromProductNutrimentsEntity(
        aggregatedNutrimentsPer100,
      ),
      createdAt: createdAt,
      updatedAt: updatedAt,
      servingsCount: servingsCount,
      tags: tags.isEmpty ? null : tags,
      imagePath: imagePath,
      cookedYieldIngredientFingerprint: cookedYieldIngredientFingerprint,
      cookedYieldMeasuredAt: cookedYieldMeasuredAt,
      cookedYieldSource: cookedYieldSource,
    );
  }

  // Adapts the recipe to a MealEntity so it slots into the existing search
  // results, MealDetailScreen, and IntakeDBO snapshot pipeline with no
  // special-case branches downstream. When `servingsCount` is set, the
  // returned MealEntity exposes serving values so the unit dropdown offers
  // "serving" alongside grams.
  MealEntity toMealEntity() {
    if (hasPendingIngredients) throw StateError('Complete draft ingredients before logging');
    final hasServings = servingsCount != null && servingsCount! > 0;
    return MealEntity(
      code: id,
      name: name,
      brands: null,
      thumbnailImageUrl: null,
      mainImageUrl: null,
      url: null,
      mealQuantity: totalWeightG.toString(),
      mealUnit: 'g',
      servingQuantity: hasServings ? totalWeightG / servingsCount! : null,
      servingUnit: hasServings ? 'g' : null,
      servingSize: hasServings ? '$servingsCount servings' : null,
      nutriments: aggregatedNutrimentsPer100,
      source: MealSourceEntity.recipe,
    );
  }

  RecipeEntity copyWith({
    String? id,
    String? name,
    String? description,
    List<RecipeIngredientEntity>? ingredients,
    double? totalWeightG,
    MealNutrimentsEntity? aggregatedNutrimentsPer100,
    DateTime? createdAt,
    DateTime? updatedAt,
    int? servingsCount,
    List<String>? tags,
    String? imagePath,
    String? cookedYieldIngredientFingerprint,
    DateTime? cookedYieldMeasuredAt,
    String? cookedYieldSource,
    bool clearServingsCount = false,
    bool clearDescription = false,
    bool clearImagePath = false,
    bool clearCookedYield = false,
  }) {
    return RecipeEntity(
      id: id ?? this.id,
      name: name ?? this.name,
      description: clearDescription ? null : (description ?? this.description),
      ingredients: ingredients ?? this.ingredients,
      totalWeightG: totalWeightG ?? this.totalWeightG,
      aggregatedNutrimentsPer100:
          aggregatedNutrimentsPer100 ?? this.aggregatedNutrimentsPer100,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      servingsCount: clearServingsCount
          ? null
          : (servingsCount ?? this.servingsCount),
      tags: tags ?? this.tags,
      imagePath: clearImagePath ? null : (imagePath ?? this.imagePath),
      cookedYieldIngredientFingerprint: clearCookedYield
          ? null
          : (cookedYieldIngredientFingerprint ??
                this.cookedYieldIngredientFingerprint),
      cookedYieldMeasuredAt: clearCookedYield
          ? null
          : (cookedYieldMeasuredAt ?? this.cookedYieldMeasuredAt),
      cookedYieldSource: clearCookedYield
          ? null
          : (cookedYieldSource ?? this.cookedYieldSource),
    );
  }

  @override
  List<Object?> get props => [
    id,
    name,
    description,
    ingredients,
    totalWeightG,
    aggregatedNutrimentsPer100,
    createdAt,
    updatedAt,
    servingsCount,
    tags,
    imagePath,
    cookedYieldIngredientFingerprint,
    cookedYieldMeasuredAt,
    cookedYieldSource,
  ];
}
