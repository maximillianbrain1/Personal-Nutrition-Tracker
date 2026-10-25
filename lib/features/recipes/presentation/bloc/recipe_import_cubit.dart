import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/features/recipes/domain/estimated_recipe_portion.dart';
import 'package:opennutritracker/features/add_meal/util/resolver_relevance.dart';
import 'dart:convert';
import 'package:opennutritracker/core/ai/apple_intelligence_service.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/resolve_parsed_meals_usecase.dart';
import 'package:opennutritracker/features/add_meal/util/meal_text_parser.dart';
import 'package:opennutritracker/features/recipes/domain/recipe_import_draft.dart';
import 'package:opennutritracker/features/recipes/domain/recipe_assisted_match.dart';
import 'package:opennutritracker/features/recipes/domain/ingredient_portion_conversion.dart';

class RecipeImportState {
  final bool loading;
  final List<ResolvedMealItem> items;
  final List<RecipeAssistedMatch> assistedMatches;
  final bool failed;
  final int completed, total;
  const RecipeImportState({
    this.loading = false,
    this.items = const [],
    this.assistedMatches = const [],
    this.failed = false,
    this.completed = 0,
    this.total = 0,
  });
}

class RecipeImportCubit extends Cubit<RecipeImportState> {
  final ResolveParsedMealsUseCase resolver;
  final AppleIntelligenceService? apple;
  final List<RecipeEntity> Function()? savedRecipes;
  AppleIntelligenceRequest? _request;
  int _generation = 0;
  RecipeImportCubit(this.resolver, {this.apple, this.savedRecipes})
    : super(const RecipeImportState());

  @override
  Future<void> close() async {
    _generation++;
    await _request?.cancel();
    return super.close();
  }

  Future<Map<String, dynamic>> _ask(String task, Object content) async {
    final request = apple!.request(task, jsonEncode(content));
    _request = request;
    try {
      return await request.result;
    } finally {
      if (identical(_request, request)) _request = null;
    }
  }

  Future<void> resolve(RecipeImportDraft draft) async {
    final generation = ++_generation;
    await _request?.cancel();
    if (isClosed || generation != _generation) return;
    emit(RecipeImportState(loading: true, total: draft.ingredients.length));
    try {
      final enabled = apple != null && await apple!.isEnabled();
      final items = <ResolvedMealItem>[];
      final assisted = <RecipeAssistedMatch>[];
      // Every row is processed, in small batches that fit the on-device model.
      for (var offset = 0; offset < draft.ingredients.length; offset += 4) {
        if (isClosed || generation != _generation) return;
        final lines = draft.ingredients.skip(offset).take(4).toList();
        final queries = [
          for (final line in lines) ImportedIngredientLine.parse(line).query,
        ];
        final choices = [
          for (final line in lines)
            RegExp(
              r'\b(?:sub|substitute|instead|or)\b',
              caseSensitive: false,
            ).hasMatch(line),
        ];
        final categories = List<String?>.filled(lines.length, null);
        if (enabled) {
          try {
            final reply = await _ask('recipeQueries', {
              'ingredients': [
                for (var i = 0; i < lines.length; i++)
                  {'ingredientIndex': i, 'source': lines[i]},
              ],
            });
            final rows = reply['queries'];
            if (rows is List) {
              final indices = <int>{};
              final duplicates = <int>{};
              for (final row in rows) {
                if (row is Map &&
                    row['ingredientIndex'] is int &&
                    !indices.add(row['ingredientIndex'] as int)) {
                  duplicates.add(row['ingredientIndex'] as int);
                }
              }
              for (final row in rows) {
                if (row is! Map) continue;
                final index = row['ingredientIndex'], query = row['query'];
                if (index is! int ||
                    index < 0 ||
                    index >= lines.length ||
                    duplicates.contains(index) ||
                    query is! String ||
                    query.trim().isEmpty ||
                    query.length > 160) {
                  continue;
                }
                queries[index] = query.trim();
                final category = row['portionCategory'];
                if (category is String &&
                    EstimatedRecipePortion.categories.containsKey(category)) {
                  categories[index] = category;
                }
                choices[index] =
                    choices[index] || row['requiresChoice'] == true;
              }
            }
          } catch (_) {
            /* Search the deterministic queries on failure. */
          }
        }
        if (isClosed || generation != _generation) return;
        final resolved = await resolver.resolve([
          for (final query in queries) ParsedMealItem(query: query),
        ]);
        if (isClosed || generation != _generation) return;
        final batch = [
          for (var i = 0; i < resolved.length; i++)
            RecipeAssistedMatch(
              resolved[i],
              requiresChoice: choices[i],
              portionCategory: categories[i],
            ),
        ];
        if (enabled && resolved.any((row) => row.candidates.isNotEmpty)) {
          try {
            final reply = await _ask('recipeMatches', {
              'ingredients': [
                for (var i = 0; i < resolved.length; i++)
                  {
                    'ingredientIndex': i,
                    'source': lines[i],
                    'candidates': [
                      for (
                        var j = 0;
                        j < resolved[i].candidates.take(5).length;
                        j++
                      )
                        {
                          'candidateIndex': j,
                          'name': resolved[i].candidates[j].name,
                          'brand': resolved[i].candidates[j].brands,
                          'baseUnit': resolved[i].candidates[j].mealUnit,
                          'portions': [
                            for (final entry
                                in IngredientPortionConversion.forFood(
                                  resolved[i].candidates[j],
                                ).asMap().entries.take(12))
                              {
                                'portionIndex': entry.key,
                                'label': entry.value.label,
                                'unit': entry.value.unit,
                              },
                          ],
                        },
                    ],
                  },
              ],
            });
            final matches = reply['matches'];
            if (matches is List) {
              final indices = <int>{};
              final duplicates = <int>{};
              for (final match in matches) {
                if (match is Map &&
                    match['ingredientIndex'] is int &&
                    !indices.add(match['ingredientIndex'] as int)) {
                  duplicates.add(match['ingredientIndex'] as int);
                }
              }
              for (final match in matches) {
                if (match is! Map) continue;
                final index = match['ingredientIndex'];
                final selected = match['candidateIndex'];
                final portion = match['portionIndex'];
                if (index is! int ||
                    index < 0 ||
                    index >= resolved.length ||
                    duplicates.contains(index) ||
                    selected is! int) {
                  continue;
                }
                final row = resolved[index];
                if (selected == -1) {
                  batch[index] = RecipeAssistedMatch(row, requiresChoice: true);
                } else if (selected >= 0 &&
                    selected < row.candidates.take(5).length) {
                  batch[index] = RecipeAssistedMatch(
                    ResolvedMealItem(
                      parsed: row.parsed,
                      candidates: row.candidates,
                      selectedIndex: selected,
                      confidence: scoreMealForResolution(
                        row.candidates[selected],
                        row.parsed.query,
                      ),
                    ),
                    selectedByModel: true,
                    requiresChoice: choices[index],
                    portionCategory: categories[index],
                    portionIndex: portion is int && portion >= 0 && portion < 12
                        ? portion
                        : null,
                  );
                }
              }
            }
          } catch (_) {
            /* Keep search results and their normal review policy. */
          }
        }
        if (isClosed || generation != _generation) return;
        if (enabled && savedRecipes != null) {
          final saved = savedRecipes!();
          for (var i = 0; i < batch.length; i++) {
            batch[i] = batch[i].remembering(lines[i], saved);
          }
        }
        items.addAll([for (final match in batch) match.item]);
        if (enabled) assisted.addAll(batch);
        emit(
          RecipeImportState(
            loading: true,
            items: List.of(items),
            assistedMatches: List.of(assisted),
            completed: items.length,
            total: draft.ingredients.length,
          ),
        );
      }
      if (!isClosed && generation == _generation) {
        emit(
          RecipeImportState(
            items: items,
            assistedMatches: assisted,
            completed: items.length,
            total: draft.ingredients.length,
          ),
        );
      }
    } catch (_) {
      if (!isClosed && generation == _generation) {
        emit(const RecipeImportState(failed: true));
      }
    }
  }
}
