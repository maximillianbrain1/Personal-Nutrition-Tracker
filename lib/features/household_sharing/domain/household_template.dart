import 'dart:convert';

import 'package:opennutritracker/core/data/dbo/meal_nutriments_dbo.dart';
import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/core/domain/entity/recipe_ingredient_entity.dart';
import 'package:opennutritracker/core/domain/usecase/compute_recipe_nutrition_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/training/domain/training_models.dart';
import 'package:uuid/uuid.dart';

enum HouseholdTemplateKind { recipe, routine }

bool isHouseholdUuid(String value) => RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
).hasMatch(value);

const householdNutrientKeys = <String>{
  'energyKcal100',
  'carbohydrates100',
  'fat100',
  'proteins100',
  'sugars100',
  'saturatedFat100',
  'fiber100',
  'monounsaturatedFat100',
  'polyunsaturatedFat100',
  'transFat100',
  'cholesterol100',
  'sodium100',
  'potassium100',
  'magnesium100',
  'calcium100',
  'iron100',
  'zinc100',
  'phosphorus100',
  'vitaminA100',
  'vitaminC100',
  'vitaminD100',
  'vitaminB6100',
  'vitaminB12100',
  'niacin100',
};

/// An explicitly selected reusable definition, never a personal history record.
/// The private snapshot is validated and copied on every boundary. Do not add
/// generic DBO/session JSON, local paths, profile IDs or export archives here.
class HouseholdTemplate {
  final String id;
  final String title;
  final HouseholdTemplateKind kind;
  final Map<String, dynamic> _snapshot;
  HouseholdTemplate._(this.id, this.title, this.kind, this._snapshot);

  Map<String, dynamic> toJson() => _copy(_snapshot);

  factory HouseholdTemplate.fromJson(Map<String, dynamic> value) {
    final json = _copy(value);
    _keys(json, {'schemaVersion', 'id', 'title', 'kind', 'content'});
    final version = json['schemaVersion'];
    if ((version != 1 && version != 2) ||
        json['id'] is! String ||
        !isHouseholdUuid(json['id'] as String)) {
      _invalid();
    }
    _text(json['title'], 200);
    final kind = HouseholdTemplateKind.values
        .where((k) => k.name == json['kind'])
        .firstOrNull;
    if (kind == null) _invalid();
    final content = _map(json['content']);
    if (kind == HouseholdTemplateKind.recipe) {
      _keys(content, {'batchWeightG', 'servings', 'ingredients'});
      _number(content['batchWeightG'], 0.000001, 1000000);
      _integer(content['servings'], 1, 10000, nullable: true);
      for (final raw in _list(content['ingredients'], 1, 100)) {
        final i = _map(raw);
        _keys(
          {...i}
            ..remove('estimatedWeightBasis')
            ..remove('sourceQuantityLine'),
          {'name', 'brands', 'amount', 'unit', 'grams', 'nutrients'},
        );
        _text(i['estimatedWeightBasis'], 1500, nullable: true);
        _text(i['sourceQuantityLine'], 1000, nullable: true);
        _text(i['name'], 200);
        _text(i['brands'], 200, nullable: true);
        _text(i['unit'], 30);
        _number(i['amount'], 0.000001, 1000000);
        _number(i['grams'], 0.000001, 1000000);
        final nutrients = _map(i['nutrients']);
        _keys(nutrients, householdNutrientKeys);
        for (final v in nutrients.values) {
          if (v != null) _number(v, 0, 1000000000);
        }
      }
    } else {
      _keys(content, {'exercises'});
      for (final raw in _list(content['exercises'], 1, 100)) {
        final e = _map(raw);
        _keys(e, {
          'name',
          'equipment',
          'measurement',
          'loadConvention',
          'muscles',
          'group',
          'sets',
          if (version == 2) 'attribution',
        });
        if (version == 2 && e['attribution'] != null) {
          _checkAttribution(_map(e['attribution']));
        }
        _text(e['name'], 200);
        _text(e['equipment'], 100);
        if (!ExerciseMeasurement.values.any(
              (v) => v.name == e['measurement'],
            ) ||
            !LoadConvention.values.any((v) => v.name == e['loadConvention'])) {
          _invalid();
        }
        _integer(e['group'], 0, 100, nullable: true);
        final muscles = _map(e['muscles']);
        if (!muscles.keys.every(
          (k) => MuscleGroup.values.any((v) => v.name == k),
        )) {
          _invalid();
        }
        for (final v in muscles.values) {
          _number(v, 0, 1);
        }
        for (final raw in _list(e['sets'], 1, 100)) {
          final s = _map(raw);
          _keys(s, {'type', 'targetRepsMin', 'targetRepsMax', 'restSeconds'});
          if (!TrainingSetType.values.any((v) => v.name == s['type'])) {
            _invalid();
          }
          _integer(s['targetRepsMin'], 0, 10000, nullable: true);
          _integer(s['targetRepsMax'], 0, 10000, nullable: true);
          if (s['targetRepsMin'] != null &&
              s['targetRepsMax'] != null &&
              (s['targetRepsMin'] as int) > (s['targetRepsMax'] as int)) {
            _invalid();
          }
          _number(s['restSeconds'], 0, 86400);
        }
      }
    }
    if (utf8.encode(jsonEncode(json)).length > 256 * 1024) _invalid();
    return HouseholdTemplate._(
      json['id'] as String,
      json['title'] as String,
      kind,
      json,
    );
  }

  factory HouseholdTemplate.fromRecipe(RecipeEntity recipe) {
    if (recipe.hasPendingIngredients ||
        (recipe.cookedYieldIngredientFingerprint != null &&
            !recipe.hasValidCookedYield)) {
      throw const FormatException(
        'Confirm recipe ingredients and cooked yield',
      );
    }
    return HouseholdTemplate.fromJson({
      'schemaVersion': 1,
      'id': const Uuid().v4(),
      'title': recipe.name,
      'kind': 'recipe',
      'content': {
        'batchWeightG': recipe.totalWeightG,
        'servings': recipe.servingsCount,
        'ingredients': [
          for (final i in recipe.ingredients)
            {
              'name': i.snapshotMeal.name,
              'brands': (i.snapshotMeal.brands?.trim().isEmpty ?? true)
                  ? null
                  : i.snapshotMeal.brands,
              'amount': i.amount,
              'unit': i.unit,
              'grams': i.convertedAmountG,
              if (i.estimatedWeightBasis != null)
                'estimatedWeightBasis': i.estimatedWeightBasis,
              if (i.sourceQuantityLine != null)
                'sourceQuantityLine': i.sourceQuantityLine,
              'nutrients': _nutrients(i.snapshotMeal.nutriments),
            },
        ],
      },
    });
  }

  factory HouseholdTemplate.fromRoutine(TrainingRoutine routine) {
    final groups = <String, int>{};
    return HouseholdTemplate.fromJson({
      'schemaVersion': 2,
      'id': const Uuid().v4(),
      'title': routine.name,
      'kind': 'routine',
      'content': {
        'exercises': [
          for (final e in routine.exercises)
            {
              'name': e.exercise.name,
              'attribution': e.exercise.attribution?.toJson(),
              'equipment': e.exercise.equipment,
              'measurement': e.exercise.measurement.name,
              'loadConvention': e.exercise.loadConvention.name,
              'muscles': e.exercise.muscles.map((k, v) => MapEntry(k.name, v)),
              'group': e.groupId == null || e.groupId!.isEmpty
                  ? null
                  : groups.putIfAbsent(e.groupId!, () => groups.length),
              'sets': [
                for (final s in e.sets)
                  {
                    'type': s.type.name,
                    'targetRepsMin': s.targetRepsMin,
                    'targetRepsMax': s.targetRepsMax,
                    'restSeconds': s.restSeconds,
                  },
              ],
            },
        ],
      },
    });
  }

  /// Fresh local definitions: no link to the sender's IDs or personal history.
  RecipeEntity toRecipe() {
    if (kind != HouseholdTemplateKind.recipe) throw StateError('Not a recipe');
    final content = _snapshot['content'] as Map;
    final ingredients = [
      for (final raw in content['ingredients'] as List)
        RecipeIngredientEntity(
          snapshotMeal: MealEntity(
            code: const Uuid().v4(),
            name: raw['name'],
            brands: raw['brands'],
            url: null,
            mealQuantity: null,
            mealUnit: raw['unit'],
            servingQuantity: null,
            servingUnit: null,
            servingSize: null,
            source: MealSourceEntity.custom,
            nutriments: MealNutrimentsEntity.fromMealNutrimentsDBO(
              MealNutrimentsDBO.fromJson(_map(raw['nutrients'])),
            ),
          ),
          amount: (raw['amount'] as num).toDouble(),
          unit: raw['unit'] as String,
          convertedAmountG: (raw['grams'] as num).toDouble(),
          estimatedWeightBasis: raw['estimatedWeightBasis'] as String?,
          sourceQuantityLine: raw['sourceQuantityLine'] as String?,
        ),
    ];
    final result = ComputeRecipeNutritionUseCase().compute(
      ingredients,
      totalWeightOverride: (content['batchWeightG'] as num).toDouble(),
    );
    final now = DateTime.now();
    return RecipeEntity(
      id: const Uuid().v4(),
      name: title,
      description: null,
      ingredients: ingredients,
      totalWeightG: result.totalWeightG,
      aggregatedNutrimentsPer100: result.perHundredG,
      createdAt: now,
      updatedAt: now,
      servingsCount: content['servings'] as int?,
      cookedYieldIngredientFingerprint: RecipeEntity.ingredientFingerprint(
        ingredients,
      ),
    );
  }

  TrainingRoutine toRoutine() {
    if (kind != HouseholdTemplateKind.routine) {
      throw StateError('Not a routine');
    }
    return TrainingRoutine(
      id: const Uuid().v4(),
      name: title,
      exercises: [
        for (final raw in (_snapshot['content'] as Map)['exercises'] as List)
          RoutineExercise(
            id: const Uuid().v4(),
            groupId: raw['group'] == null
                ? null
                : 'template-group-${raw['group']}',
            exercise: TrainingExercise(
              id: const Uuid().v4(),
              name: raw['name'],
              equipment: raw['equipment'],
              isCustom: true,
              attribution: raw['attribution'] == null
                  ? null
                  : TrainingAttribution.fromJson(_map(raw['attribution'])),
              measurement: ExerciseMeasurement.values.byName(
                raw['measurement'],
              ),
              loadConvention: LoadConvention.values.byName(
                raw['loadConvention'],
              ),
              muscles: _map(raw['muscles']).map(
                (k, v) => MapEntry(
                  MuscleGroup.values.byName(k),
                  (v as num).toDouble(),
                ),
              ),
            ),
            sets: [
              for (final s in raw['sets'] as List)
                TrainingSet(
                  id: const Uuid().v4(),
                  type: TrainingSetType.values.byName(s['type']),
                  targetRepsMin: s['targetRepsMin'],
                  targetRepsMax: s['targetRepsMax'],
                  restSeconds: (s['restSeconds'] as num).toDouble(),
                ),
            ],
          ),
      ],
    );
  }
}

Map<String, Object?> _nutrients(MealNutrimentsEntity n) => {
  'energyKcal100': n.energyKcal100,
  'carbohydrates100': n.carbohydrates100,
  'fat100': n.fat100,
  'proteins100': n.proteins100,
  'sugars100': n.sugars100,
  'saturatedFat100': n.saturatedFat100,
  'fiber100': n.fiber100,
  'monounsaturatedFat100': n.monounsaturatedFat100,
  'polyunsaturatedFat100': n.polyunsaturatedFat100,
  'transFat100': n.transFat100,
  'cholesterol100': n.cholesterol100,
  'sodium100': n.sodium100,
  'potassium100': n.potassium100,
  'magnesium100': n.magnesium100,
  'calcium100': n.calcium100,
  'iron100': n.iron100,
  'zinc100': n.zinc100,
  'phosphorus100': n.phosphorus100,
  'vitaminA100': n.vitaminA100,
  'vitaminC100': n.vitaminC100,
  'vitaminD100': n.vitaminD100,
  'vitaminB6100': n.vitaminB6100,
  'vitaminB12100': n.vitaminB12100,
  'niacin100': n.niacin100,
};
Map<String, dynamic> _copy(Map<String, dynamic> v) =>
    jsonDecode(jsonEncode(v)) as Map<String, dynamic>;
Never _invalid() => throw const FormatException('Invalid household template');
Map<String, dynamic> _map(dynamic v) {
  if (v is! Map || !v.keys.every((k) => k is String)) _invalid();
  return Map<String, dynamic>.from(v);
}

void _keys(Map<String, dynamic> v, Set<String> allowed) {
  if (v.length != allowed.length || !v.keys.every(allowed.contains)) _invalid();
}

List<dynamic> _list(dynamic v, int min, int max) {
  if (v is! List || v.length < min || v.length > max) _invalid();
  return v;
}

void _text(dynamic v, int max, {bool nullable = false}) {
  if (nullable && v == null) return;
  if (v is! String || v.trim().isEmpty || v.length > max) _invalid();
}

void _number(dynamic v, double min, double max) {
  if (v is! num || !v.isFinite || v < min || v > max) _invalid();
}

void _integer(dynamic v, int min, int max, {bool nullable = false}) {
  if (nullable && v == null) return;
  if (v is! int || v < min || v > max) _invalid();
}

void _checkAttribution(Map<String, dynamic> a) {
  _keys(a, {
    'sourceUrl',
    'license',
    'author',
    'translationLicense',
    'translationAuthor',
  });
  const licenses = {'CC-BY-SA-3.0', 'CC-BY-SA-4.0', 'CC0-1.0'};
  if (!licenses.contains(a['license']) ||
      !licenses.contains(a['translationLicense'])) {
    _invalid();
  }
  _text(a['sourceUrl'], 500);
  final uri = Uri.tryParse(a['sourceUrl'] as String);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host != 'github.com' ||
      !uri.path.startsWith('/rfivesix/OpenExerciseDB/')) {
    _invalid();
  }
  for (final key in ['author', 'translationAuthor']) {
    if (a[key] is! String || (a[key] as String).length > 2000) _invalid();
  }
}
