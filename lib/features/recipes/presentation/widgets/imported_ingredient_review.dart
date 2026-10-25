import 'package:flutter/material.dart';
import 'package:opennutritracker/core/domain/entity/recipe_ingredient_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/recipes/domain/recipe_import_draft.dart';
import 'package:opennutritracker/features/recipes/domain/ingredient_portion_conversion.dart';
import 'package:opennutritracker/features/recipes/presentation/widgets/food_search_tab_view.dart';
import 'package:opennutritracker/generated/l10n.dart';

Future<RecipeIngredientEntity?> showImportedIngredientReview(
  BuildContext context, {
  required ImportedIngredientLine line,
  required List<MealEntity> candidates,
  RecipeIngredientEntity? previous,
}) => showModalBottomSheet<RecipeIngredientEntity>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => _IngredientReviewSheet(
    line: line,
    candidates: candidates,
    previous: previous,
  ),
);

class _IngredientReviewSheet extends StatefulWidget {
  final ImportedIngredientLine line;
  final List<MealEntity> candidates;
  final RecipeIngredientEntity? previous;
  const _IngredientReviewSheet({
    required this.line,
    required this.candidates,
    this.previous,
  });
  @override
  State<_IngredientReviewSheet> createState() => _IngredientReviewSheetState();
}

class _IngredientReviewSheetState extends State<_IngredientReviewSheet> {
  MealEntity? _meal;
  late final TextEditingController _grams;
  late final TextEditingController _quantity;
  int _measureIndex = -1;
  List<IngredientPortionConversion> get _measures =>
      _meal == null ? const [] : IngredientPortionConversion.forFood(_meal!);

  void _configureMeasure() {
    final options = _measures;
    final suggestion = IngredientPortionConversion.suggest(
      widget.line,
      options,
    );
    _measureIndex = suggestion == null ? -1 : options.indexOf(suggestion);
    _quantity.text = widget.line.amount?.toString() ?? '';
    _grams.text = widget.line.grams?.toStringAsFixed(2) ?? '';
    _syncGrams();
  }

  void _syncGrams() {
    if (_measureIndex < 0) return;
    final amount = double.tryParse(_quantity.text.replaceAll(',', '.'));
    final options = _measures;
    if (amount == null ||
        !amount.isFinite ||
        amount <= 0 ||
        _measureIndex >= options.length) {
      _grams.clear();
      return;
    }
    _grams.text = (amount * options[_measureIndex].gramsPerUnit)
        .toStringAsFixed(4);
  }

  void _selectMeal(MealEntity meal) => setState(() {
    _meal = meal;
    _configureMeasure();
  });
  @override
  void initState() {
    super.initState();
    _meal = widget.previous?.snapshotMeal ?? widget.candidates.firstOrNull;
    final grams = widget.previous?.convertedAmountG ?? widget.line.grams;
    _grams = TextEditingController(
      text: grams == null ? '' : grams.toStringAsFixed(2),
    );
    _quantity = TextEditingController(
      text: widget.line.amount?.toString() ?? '',
    );
    if (widget.previous == null) _configureMeasure();
  }

  @override
  void dispose() {
    _grams.dispose();
    _quantity.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final found = await showModalBottomSheet<MealEntity>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => SizedBox(
        height: MediaQuery.sizeOf(ctx).height * .85,
        child: FoodSearchTabView(
          onMealSelected: (meal) => Navigator.pop(ctx, meal),
        ),
      ),
    );
    if (found != null && mounted) _selectMeal(found);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final grams = double.tryParse(_grams.text.replaceAll(',', '.'));
    final meal = _meal;
    final valid =
        meal != null &&
        meal.nutriments.energyKcal100 != null &&
        grams != null &&
        grams.isFinite &&
        grams > 0 &&
        grams <= 100000;
    final candidates = {...widget.candidates, ?meal}.toList();
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        20,
        20,
        MediaQuery.viewInsetsOf(context).bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.line.original,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            Text(s.recipeImportMatchHint),
            const SizedBox(height: 12),
            if (candidates.isNotEmpty)
              Semantics(
                identifier: 'recipe-import-food-match',
                child: DropdownButtonFormField<int>(
                  key: ValueKey(meal),
                  initialValue: candidates.indexOf(meal!),
                  isExpanded: true,
                  items: [
                    for (var i = 0; i < candidates.length; i++)
                      DropdownMenuItem(
                        value: i,
                        child: Text(
                          candidates[i].name ?? '?',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (index) {
                    if (index != null) {
                      _selectMeal(candidates[index]);
                    }
                  },
                ),
              ),
            Semantics(
              identifier: 'recipe-import-search-food',
              child: TextButton.icon(
                onPressed: _search,
                icon: const Icon(Icons.search),
                label: Text(s.recipeImportSearch),
              ),
            ),
            const SizedBox(height: 8),
            if (_measures.isNotEmpty) ...[
              Text(s.recipeImportMeasureHint),
              const SizedBox(height: 8),
              Semantics(
                identifier: 'recipe-import-measure',
                child: DropdownButtonFormField<int>(
                  key: ValueKey('${meal?.code}-${meal?.name}-$_measureIndex'),
                  initialValue: _measureIndex,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: s.recipeIngredientUnitLabel,
                    border: const OutlineInputBorder(),
                  ),
                  items: [
                    const DropdownMenuItem(value: -1, child: Text('g')),
                    for (var i = 0; i < _measures.length; i++)
                      DropdownMenuItem(
                        value: i,
                        child: Text(
                          _measures[i].label,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (index) {
                    if (index != null) {
                      setState(() {
                        _measureIndex = index;
                        _syncGrams();
                      });
                    }
                  },
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (_measureIndex >= 0) ...[
              Semantics(
                identifier: 'recipe-import-quantity',
                child: TextField(
                  controller: _quantity,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  onChanged: (_) => setState(_syncGrams),
                  decoration: InputDecoration(
                    labelText: s.recipeIngredientAmountLabel,
                    border: const OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                s.recipeImportConverted(
                  _grams.text,
                  _measures[_measureIndex].sourceLabel,
                ),
              ),
            ] else
              Semantics(
                identifier: 'recipe-import-grams',
                child: TextField(
                  controller: _grams,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: s.recipeImportGrams,
                    helperText: s.recipeImportWeightHint,
                    helperMaxLines: 4,
                    border: const OutlineInputBorder(),
                  ),
                ),
              ),
            if (meal != null && meal.nutriments.energyKcal100 == null)
              Text(s.recipeImportNoNutrition),
            const SizedBox(height: 16),
            Semantics(
              identifier: 'recipe-import-confirm-ingredient',
              child: FilledButton(
                onPressed: valid
                    ? () => Navigator.pop(
                        context,
                        RecipeIngredientEntity(
                          snapshotMeal: meal,
                          amount: grams,
                          unit: 'g',
                          convertedAmountG: grams,
                          sourceQuantityLine: widget.line.original,
                          estimatedWeightBasis:
                              widget.previous?.isEstimated == true &&
                                  grams == widget.previous?.convertedAmountG &&
                                  meal == widget.previous?.snapshotMeal
                              ? widget.previous!.estimatedWeightBasis
                              : null,
                        ),
                      )
                    : null,
                child: Text(s.recipeImportConfirm),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
