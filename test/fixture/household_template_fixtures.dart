import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/core/domain/entity/recipe_ingredient_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/training/domain/training_catalog.dart';
import 'package:opennutritracker/features/training/domain/training_models.dart';

RecipeEntity householdRecipeFixture() {
  final ingredients = [
    RecipeIngredientEntity(
      snapshotMeal: MealEntity(
        code: 'private-food-id',
        name: 'Rice',
        brands: '',
        url: 'https://private.invalid',
        thumbnailImageUrl: 'file:///private/photo',
        mealQuantity: null,
        mealUnit: 'g',
        servingQuantity: null,
        servingUnit: null,
        servingSize: null,
        source: MealSourceEntity.custom,
        nutriments: const MealNutrimentsEntity(
          energyKcal100: 400,
          carbohydrates100: 80,
          fat100: 1,
          proteins100: 10,
          sugars100: null,
          saturatedFat100: null,
          fiber100: 3,
          iron100: 2.5,
        ),
      ),
      amount: 100,
      unit: 'g',
      convertedAmountG: 100,
    ),
  ];
  return RecipeEntity(
    id: 'private-recipe-id',
    name: 'Rice bowl',
    description: 'private notes',
    ingredients: ingredients,
    totalWeightG: 80,
    aggregatedNutrimentsPer100: MealNutrimentsEntity.empty(),
    createdAt: DateTime(2020),
    updatedAt: DateTime(2020),
    servingsCount: 2,
    tags: const ['private tag'],
    imagePath: 'private-photo.webp',
    cookedYieldSource: 'private-device',
    cookedYieldMeasuredAt: DateTime(2020),
    cookedYieldIngredientFingerprint: RecipeEntity.ingredientFingerprint(
      ingredients,
    ),
  );
}

TrainingRoutine householdRoutineFixture() => TrainingRoutine(
  id: 'private-routine-id',
  name: 'Bench routine',
  notes: 'private notes',
  progressionIncrementKg: 17,
  exercises: [
    RoutineExercise(
      id: 'private-exercise-id',
      exercise: TrainingCatalog.exercises.first,
      groupId: 'private-superset-id',
      notes: 'private exercise notes',
      sets: [
        TrainingSet(
          id: 'private-set-id',
          status: TrainingSetStatus.completed,
          loadKg: 99,
          reps: 7,
          rpe: 9,
          repsInReserve: 1,
          targetLoadKg: 120,
          completedAt: DateTime(2020),
          notes: 'private set notes',
          targetRepsMin: 6,
          targetRepsMax: 10,
          restSeconds: 90,
        ),
      ],
    ),
  ],
);
