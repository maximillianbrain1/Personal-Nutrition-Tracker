import 'package:opennutritracker/core/domain/usecase/get_all_recipes_usecase.dart';
import 'package:opennutritracker/features/recipes/domain/ingredient_portion_conversion.dart';
import 'package:opennutritracker/core/ai/apple_intelligence_service.dart';
import 'package:opennutritracker/features/recipes/data/apple_recipe_interpreter.dart';
import 'dart:io';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:image_picker/image_picker.dart';
import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/core/domain/entity/recipe_ingredient_entity.dart';
import 'package:opennutritracker/core/domain/usecase/compute_recipe_nutrition_usecase.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/resolve_parsed_meals_usecase.dart';
import 'package:opennutritracker/features/nutrition_label/data/nutrition_label_ocr_service.dart';
import 'package:opennutritracker/features/recipes/data/recipe_website_reader.dart';
import 'package:opennutritracker/features/recipes/domain/recipe_import_draft.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipe_import_cubit.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/recipe_builder_screen.dart';
import 'package:opennutritracker/features/recipes/presentation/widgets/imported_ingredient_review.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Website, pasted text, and local OCR all converge on the same review flow.
class RecipeImportScreen extends StatefulWidget {
  const RecipeImportScreen({super.key});
  @override
  State<RecipeImportScreen> createState() => _RecipeImportScreenState();
}

class _RecipeImportScreenState extends State<RecipeImportScreen> {
  final _input = TextEditingController();
  final _apple = locator.isRegistered<AppleIntelligenceService>()
      ? locator<AppleIntelligenceService>()
      : AppleIntelligenceService();
  AppleIntelligenceRequest? _request;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _loadApple();
  }

  Future<void> _loadApple() async {
    final enabled = await _apple.isEnabled();
    if (enabled) unawaited(_apple.prewarm());
  }

  String? _error;
  int _pages = 0;
  final List<String> _photos = [];
  final List<String> _cameraFiles = [];

  Future<void> _deleteCaptures() async {
    final paths = List<String>.of(_cameraFiles);
    _cameraFiles.clear();
    for (final path in paths) {
      try {
        await File(path).delete();
      } catch (_) {
        /* OS may reclaim cache. */
      }
    }
  }

  @override
  void dispose() {
    unawaited(_request?.cancel());
    _input.dispose();
    unawaited(_deleteCaptures());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.recipeImportTitle)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              s.recipeImportIntro,
              style: Theme.of(context).textTheme.bodyLarge,
            ),
            const SizedBox(height: 20),
            Semantics(
              identifier: 'recipe-import-input',
              child: TextField(
                controller: _input,
                enabled: !_busy,
                minLines: 6,
                maxLines: 14,
                decoration: InputDecoration(
                  labelText: s.recipeImportInput,
                  hintText: s.recipeImportExample,
                  border: const OutlineInputBorder(),
                  alignLabelWithHint: true,
                ),
              ),
            ),
            const SizedBox(height: 16),
            if (_pages > 0) Text(s.recipeImportPages(_pages)),
            if (_photos.isNotEmpty) _SourcePhotos(paths: _photos),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                Semantics(
                  identifier: 'recipe-import-camera',
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : () => _scan(ImageSource.camera),
                    icon: const Icon(Icons.document_scanner_outlined),
                    label: Text(s.recipeImportCamera),
                  ),
                ),
                Semantics(
                  identifier: 'recipe-import-photos',
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : () => _scan(ImageSource.gallery),
                    icon: const Icon(Icons.photo_library_outlined),
                    label: Text(s.recipeImportPhotos),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              s.recipeImportPrivacy,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 20),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            if (_busy)
              const Center(child: CircularProgressIndicator())
            else
              Semantics(
                identifier: 'recipe-import-review',
                child: FilledButton.icon(
                  onPressed: _read,
                  icon: const Icon(Icons.fact_check_outlined),
                  label: Text(s.recipeImportReview),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _scan(ImageSource source) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final images = <XFile>[];
    try {
      final picker = ImagePicker();
      if (source == ImageSource.gallery) {
        images.addAll(await picker.pickMultiImage(limit: 10));
      } else {
        final image = await picker.pickImage(source: source, imageQuality: 95);
        if (image != null) {
          images.add(image);
          _cameraFiles.add(image.path);
        }
      }
      for (final image in images) {
        final text = await const NutritionLabelOcrService().recognize(
          image.path,
        );
        if (!mounted) return;
        if (text.trim().isEmpty) {
          _error = S.of(context).recipeImportScanError;
          continue;
        }
        _input.text = [
          _input.text.trim(),
          text.trim(),
        ].where((s) => s.isNotEmpty).join('\n\n');
        _pages++;
        _photos.add(image.path);
      }
    } catch (_) {
      if (mounted) _error = S.of(context).recipeImportScanError;
    } finally {
      // Camera copies live only for this review, allowing source comparison.
      // Gallery originals are never deleted.
      if (!mounted) await _deleteCaptures();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _read() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final text = _input.text.trim();
      final uri = Uri.tryParse(text);
      final isLink = uri != null && uri.hasScheme && !text.contains('\n');
      List<RecipeImportDraft> drafts;
      if (isLink) {
        drafts = await RecipeWebsiteReader().read(text);
      } else {
        RecipeImportDraft? assisted;
        if (await _apple.isEnabled()) {
          try {
            _request = _apple.request('recipeImport', text);
            final response = await _request!.result;
            assisted = AppleRecipeInterpreter.decode(
              response,
              sourceText: text,
            );
          } catch (_) {
            // Keep the source editable and use the existing parser when possible.
          } finally {
            _request = null;
          }
        }
        drafts = [assisted ?? RecipeImportDraft.fromText(text)];
      }
      if (!mounted) return;
      RecipeImportDraft? selected = drafts.first;
      if (drafts.length > 1) {
        selected = await showDialog<RecipeImportDraft>(
          context: context,
          builder: (ctx) => SimpleDialog(
            title: Text(S.of(ctx).recipeImportChoose),
            children: [
              for (final draft in drafts)
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(ctx, draft),
                  child: Text(draft.name),
                ),
            ],
          ),
        );
      }
      if (selected == null || !mounted) return;
      final saved = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) =>
              RecipeImportReviewScreen(draft: selected!, photos: _photos),
        ),
      );
      if (saved == true && mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) setState(() => _error = S.of(context).recipeImportReadError);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}

class RecipeImportReviewScreen extends StatefulWidget {
  final RecipeImportDraft draft;
  final List<String> photos;
  const RecipeImportReviewScreen({
    super.key,
    required this.draft,
    this.photos = const [],
  });
  @override
  State<RecipeImportReviewScreen> createState() =>
      _RecipeImportReviewScreenState();
}

class _RecipeImportReviewScreenState extends State<RecipeImportReviewScreen> {
  late final RecipeImportCubit _cubit;
  late final TextEditingController _name;
  late final TextEditingController _servings;
  final Map<int, RecipeIngredientEntity> _confirmed = {};
  final Set<int> _excluded = {};

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.draft.name);
    _servings = TextEditingController(
      text: widget.draft.servings?.toString() ?? '',
    );
    _cubit = RecipeImportCubit(
      locator<ResolveParsedMealsUseCase>(),
      savedRecipes: locator.isRegistered<GetAllRecipesUseCase>()
          ? () => locator<GetAllRecipesUseCase>().getAll()
          : null,
      apple: locator.isRegistered<AppleIntelligenceService>()
          ? locator<AppleIntelligenceService>()
          : null,
    )..resolve(widget.draft);
  }

  @override
  void dispose() {
    _cubit.close();
    _name.dispose();
    _servings.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.recipeImportReview)),
      body: BlocBuilder<RecipeImportCubit, RecipeImportState>(
        bloc: _cubit,
        builder: (context, state) {
          if (state.loading) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(),
                  const SizedBox(height: 16),
                  Text(s.recipeImportMatching),
                  if (state.total > 0)
                    Text('${state.completed} / ${state.total}'),
                ],
              ),
            );
          }
          if (state.failed) {
            return Center(
              child: Semantics(
                identifier: 'recipe-import-retry',
                child: FilledButton(
                  onPressed: () => _cubit.resolve(widget.draft),
                  child: Text(s.recipeImportRetry),
                ),
              ),
            );
          }
          final ready =
              _excluded.length < widget.draft.ingredients.length &&
              _name.text.trim().isNotEmpty &&
              (_servings.text.trim().isEmpty ||
                  (int.tryParse(_servings.text) ?? 0) > 0);
          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text(
                state.assistedMatches.isNotEmpty
                    ? s.recipeAssistReviewHint
                    : s.recipeImportReviewHint,
              ),
              if (widget.draft.generated) Text(s.appleAssistSuggestedRecipe),
              if (widget.draft.originalText != null)
                Semantics(
                  identifier: 'recipe-import-original-text',
                  child: ExpansionTile(
                    title: Text(s.appleAssistSource),
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: SelectableText(widget.draft.originalText!),
                      ),
                    ],
                  ),
                ),
              if (state.items.asMap().entries.any(
                (entry) =>
                    !_confirmed.containsKey(entry.key) &&
                    !_excluded.contains(entry.key) &&
                    (entry.key >= state.assistedMatches.length ||
                        _suggestion(entry.key, entry.value) == null),
              ))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(s.recipeDraftHint),
                ),
              if (widget.photos.isNotEmpty) _SourcePhotos(paths: widget.photos),
              const SizedBox(height: 16),
              Semantics(
                identifier: 'recipe-import-name',
                child: TextField(
                  controller: _name,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: s.recipeNameLabel,
                    border: const OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Semantics(
                identifier: 'recipe-import-servings',
                child: TextField(
                  controller: _servings,
                  keyboardType: TextInputType.number,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: s.recipeServingsCountLabel,
                    border: const OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              if (state.items.asMap().entries.any(
                (entry) =>
                    !_confirmed.containsKey(entry.key) &&
                    !_excluded.contains(entry.key) &&
                    _suggestion(entry.key, entry.value) != null,
              ))
                Semantics(
                  identifier: 'recipe-import-accept-suggestions',
                  child: OutlinedButton.icon(
                    onPressed: () => setState(() {
                      for (var i = 0; i < state.items.length; i++) {
                        if (_confirmed.containsKey(i) ||
                            _excluded.contains(i)) {
                          continue;
                        }
                        final suggestion = _suggestion(i, state.items[i]);
                        if (suggestion != null) _confirmed[i] = suggestion;
                      }
                    }),
                    icon: const Icon(Icons.done_all),
                    label: Text(s.appleAssistAcceptMatches),
                  ),
                ),
              Semantics(
                identifier: 'recipe-import-ingredients',
                child: Column(
                  children: [
                    for (var i = 0; i < state.items.length; i++)
                      _ingredient(i, state.items[i]),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              if (widget.draft.instructions.isNotEmpty)
                ExpansionTile(
                  title: Text(s.recipeImportInstructions),
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: SelectableText(widget.draft.instructions),
                    ),
                  ],
                ),
              if (widget.draft.source != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: SelectableText(widget.draft.source!),
                ),
              Semantics(
                identifier: 'recipe-import-edit',
                child: FilledButton(
                  onPressed: ready ? _edit : null,
                  child: Text(s.recipeImportContinue),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  RecipeIngredientEntity? _suggestion(int index, ResolvedMealItem item) {
    final assisted = _cubit.state.assistedMatches;
    if (index < assisted.length) {
      return assisted[index].suggestion(widget.draft.ingredients[index]);
    }
    if (item.confidence < 0.8 ||
        item.selected == null ||
        item.selected!.isLiquid) {
      return null;
    }
    final meal = item.selected!;
    final line = ImportedIngredientLine.parse(widget.draft.ingredients[index]);
    final measure = IngredientPortionConversion.suggest(
      line,
      IngredientPortionConversion.forFood(meal),
    );
    final grams =
        line.grams ??
        (measure != null && line.amount != null
            ? measure.gramsPerUnit * line.amount!
            : null);
    if (grams == null ||
        !grams.isFinite ||
        grams <= 0 ||
        meal.nutriments.energyKcal100 == null) {
      return null;
    }
    return RecipeIngredientEntity(
      snapshotMeal: meal,
      amount: grams,
      unit: 'g',
      convertedAmountG: grams,
    );
  }

  Widget _ingredient(int index, ResolvedMealItem item) {
    final confirmed = _confirmed[index];
    final suggestion = _suggestion(index, item);
    final displayed = confirmed ?? suggestion;
    final excluded = _excluded.contains(index);
    final s = S.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.draft.ingredients[index],
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 4),
            Text(
              excluded
                  ? s.recipeImportExcluded
                  : confirmed != null
                  ? '${confirmed.snapshotMeal.name} · ${confirmed.isEstimated ? '≈ ' : ''}${confirmed.convertedAmountG.toStringAsFixed(1)} g'
                  : item.selected?.name ?? s.recipeImportNoMatch,
            ),
            if (!excluded && confirmed == null && suggestion != null) ...[
              Text(
                '${suggestion.isEstimated ? '≈ ' : ''}${suggestion.convertedAmountG.toStringAsFixed(1)} g',
              ),
              if (index < _cubit.state.assistedMatches.length &&
                  _cubit.state.assistedMatches[index].conversionBasis(
                        widget.draft.ingredients[index],
                      ) !=
                      null)
                Text(
                  _cubit.state.assistedMatches[index].conversionBasis(
                    widget.draft.ingredients[index],
                  )!,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
            ],
            if (!excluded && displayed != null && displayed.isEstimated)
              Text(
                '${s.recipeEstimatedWeight}: ${displayed.estimatedWeightBasis}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            if (!excluded && confirmed == null && suggestion == null)
              Text(
                s.recipeImportNeedsCheck,
                style: TextStyle(color: Theme.of(context).colorScheme.primary),
              ),
            Wrap(
              spacing: 8,
              children: [
                TextButton(
                  onPressed: excluded ? null : () => _confirm(index, item),
                  child: Text(s.recipeImportCheck),
                ),
                TextButton(
                  onPressed: () => setState(() {
                    if (excluded) {
                      _excluded.remove(index);
                    } else {
                      _confirmed.remove(index);
                      _excluded.add(index);
                    }
                  }),
                  child: Text(
                    excluded ? s.recipeImportRestore : s.recipeImportExclude,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirm(int index, ResolvedMealItem item) async {
    final line = ImportedIngredientLine.parse(widget.draft.ingredients[index]);
    final previous = _confirmed[index];
    final result = await showImportedIngredientReview(
      context,
      line: line,
      candidates: [
        if (item.selected != null) item.selected!,
        for (var i = 0; i < item.candidates.length; i++)
          if (i != item.selectedIndex) item.candidates[i],
      ],
      previous:
          previous ??
          (index < _cubit.state.assistedMatches.length
              ? _suggestion(index, item)
              : null),
    );
    if (result != null && mounted) setState(() => _confirmed[index] = result);
  }

  Future<void> _edit() async {
    final ingredients = <RecipeIngredientEntity>[];
    for (var i = 0; i < widget.draft.ingredients.length; i++) {
      if (_excluded.contains(i)) continue;
      final confirmed =
          _confirmed[i] ??
          (i < _cubit.state.assistedMatches.length
              ? _suggestion(i, _cubit.state.items[i])
              : null);
      if (confirmed != null) {
        ingredients.add(confirmed);
        continue;
      }
      final raw = widget.draft.ingredients[i];
      final parsed = ImportedIngredientLine.parse(raw);
      final matched = _cubit.state.items[i].selected;
      ingredients.add(
        RecipeIngredientEntity(
          snapshotMeal:
              matched ??
              MealEntity(
                code: null,
                name: parsed.query,
                url: null,
                mealQuantity: null,
                mealUnit: null,
                servingQuantity: null,
                servingUnit: null,
                servingSize: null,
                nutriments: MealNutrimentsEntity.empty(),
                source: MealSourceEntity.custom,
              ),
          amount: parsed.amount ?? 0,
          unit: parsed.unit ?? 'g',
          convertedAmountG: 0,
          pendingImportLine: raw,
        ),
      );
    }
    final computed = ComputeRecipeNutritionUseCase().compute(ingredients);
    final now = DateTime.now();
    final draft = RecipeEntity(
      id: '',
      name: _name.text.trim(),
      tags: widget.draft.tags,
      description: [
        widget.draft.instructions,
        if (widget.draft.generated) S.of(context).appleAssistSuggestedRecipe,
        if (widget.draft.originalText != null)
          '${S.of(context).appleAssistSource}:\n${widget.draft.originalText}',
        if (widget.draft.source != null) widget.draft.source!,
      ].where((s) => s.isNotEmpty).join('\n\n'),
      ingredients: ingredients,
      totalWeightG: computed.totalWeightG,
      aggregatedNutrimentsPer100: computed.perHundredG,
      createdAt: now,
      updatedAt: now,
      servingsCount: int.tryParse(_servings.text),
    );
    final saved = await Navigator.of(context).pushNamed(
      NavigationOptions.recipeBuilderRoute,
      arguments: RecipeBuilderArguments(existing: draft),
    );
    if (saved == true && mounted) Navigator.pop(context, true);
  }
}

class _SourcePhotos extends StatelessWidget {
  final List<String> paths;
  const _SourcePhotos({required this.paths});

  @override
  Widget build(BuildContext context) => Semantics(
    identifier: 'recipe-import-source-photos',
    child: SizedBox(
      height: 100,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        itemCount: paths.length,
        itemBuilder: (context, index) => Padding(
          padding: const EdgeInsets.all(6),
          child: InkWell(
            onTap: () => showDialog<void>(
              context: context,
              builder: (ctx) => Dialog.fullscreen(
                child: Scaffold(
                  appBar: AppBar(title: Text(S.of(ctx).recipeImportPhotos)),
                  body: Center(
                    child: InteractiveViewer(
                      child: Image.file(File(paths[index])),
                    ),
                  ),
                ),
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.file(
                File(paths[index]),
                width: 88,
                height: 88,
                fit: BoxFit.cover,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
