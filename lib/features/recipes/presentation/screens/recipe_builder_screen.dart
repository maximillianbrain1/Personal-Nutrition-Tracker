import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:image_picker/image_picker.dart';
import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/core/presentation/widgets/user_image_picker_tile.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/user_image_storage.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipe_builder_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/widgets/food_search_tab_view.dart';
import 'package:opennutritracker/features/recipes/presentation/widgets/ingredient_list_item.dart';
import 'package:opennutritracker/features/recipes/presentation/widgets/ingredient_quantity_dialog.dart';
import 'package:opennutritracker/features/recipes/presentation/widgets/recipe_nutrition_summary.dart';
import 'package:opennutritracker/features/scanner/scanner_screen.dart';
import 'package:opennutritracker/features/smart_scale/data/scale_container_preset_store.dart';
import 'package:opennutritracker/features/smart_scale/domain/entity/scale_reading.dart';
import 'package:opennutritracker/features/smart_scale/domain/repository/scale_repository.dart';
import 'package:opennutritracker/features/smart_scale/domain/scale_quantity_policy.dart';
import 'package:opennutritracker/features/smart_scale/presentation/bloc/smart_scale_bloc.dart';
import 'package:opennutritracker/features/smart_scale/presentation/widgets/meal_scale_control.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:opennutritracker/features/recipes/domain/recipe_import_draft.dart';
import 'package:opennutritracker/features/recipes/presentation/widgets/imported_ingredient_review.dart';

class RecipeBuilderArguments {
  final RecipeEntity? existing;
  const RecipeBuilderArguments({this.existing});
}

class RecipeBuilderScreen extends StatefulWidget {
  const RecipeBuilderScreen({super.key});

  @override
  State<RecipeBuilderScreen> createState() => _RecipeBuilderScreenState();
}

class _RecipeBuilderScreenState extends State<RecipeBuilderScreen> {
  late RecipeBuilderBloc _bloc;
  late TextEditingController _nameController;
  late TextEditingController _descriptionController;
  late TextEditingController _servingsController;
  late TextEditingController _totalWeightController;
  late TextEditingController _tagsController;
  SmartScaleBloc? _smartScaleBloc;
  ScaleRepository? _scaleRepository;
  bool _useScaleForYield = false;

  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _bloc = locator<RecipeBuilderBloc>();
    _nameController = TextEditingController();
    _descriptionController = TextEditingController();
    _servingsController = TextEditingController();
    _totalWeightController = TextEditingController();
    _tagsController = TextEditingController();
    if (locator.isRegistered<ScaleRepository>() &&
        locator.isRegistered<SmartScaleBloc>()) {
      _scaleRepository = locator<ScaleRepository>()..acquireSession();
      _smartScaleBloc = locator<SmartScaleBloc>()
        ..add(const InitializeSmartScaleEvent(connect: true));
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      final args =
          ModalRoute.of(context)?.settings.arguments as RecipeBuilderArguments?;
      _bloc.add(InitializeBuilderEvent(existing: args?.existing));
      if (args?.existing != null) {
        final r = args!.existing!;
        _nameController.text = r.name;
        _descriptionController.text = r.description ?? '';
        _servingsController.text = r.servingsCount?.toString() ?? '';
        _totalWeightController.text = r.totalWeightG.toStringAsFixed(0);
        _tagsController.text = r.tags.join(', ');
      }
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descriptionController.dispose();
    _servingsController.dispose();
    _totalWeightController.dispose();
    _tagsController.dispose();
    final scaleRepository = _scaleRepository;
    final smartScaleBloc = _smartScaleBloc;
    if (scaleRepository != null) unawaited(scaleRepository.releaseSession());
    if (smartScaleBloc != null) unawaited(smartScaleBloc.close());
    super.dispose();
  }

  InputBorder _fieldBorder(AppPalette palette) {
    return OutlineInputBorder(
      borderRadius: Dimens.borderRadiusS,
      borderSide: BorderSide(color: palette.border, width: Dimens.hairline),
    );
  }

  @override
  Widget build(BuildContext context) {
    final smartScaleBloc = _smartScaleBloc;
    if (smartScaleBloc == null) return _buildScreen(context);
    return BlocProvider.value(
      value: smartScaleBloc,
      child: BlocListener<SmartScaleBloc, SmartScaleState>(
        listenWhen: (previous, current) => current.reading != previous.reading,
        listener: (context, state) => _applyScaleReading(state.reading),
        child: _buildScreen(context),
      ),
    );
  }

  Widget _buildScreen(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    final fieldBorder = _fieldBorder(palette);
    return BlocConsumer<RecipeBuilderBloc, RecipeBuilderState>(
      bloc: _bloc,
      listener: (context, state) {
        if (state.didSave) {
          Navigator.of(context).pop(true);
          return;
        }
        // Sync the auto-computed total weight into the controller so the
        // user sees the running sum until they manually override it.
        if (!state.totalWeightOverridden) {
          final newText = state.totalWeightG.toStringAsFixed(0);
          if (_totalWeightController.text != newText) {
            _totalWeightController.text = newText;
          }
        }
        if (state.saveError != null) {
          _showSaveError(context, state.saveError!);
        }
      },
      builder: (context, state) {
        return PopScope(
          canPop: !_hasUnsavedChanges(state),
          onPopInvokedWithResult: (didPop, _) async {
            if (didPop) return;
            final shouldDiscard = await _confirmDiscard(context);
            if (shouldDiscard == true && context.mounted) {
              Navigator.of(context).pop();
            }
          },
          child: Scaffold(
            appBar: AppBar(
              toolbarHeight: MediaQuery.textScalerOf(
                context,
              ).scale(kToolbarHeight),
              title: Text(
                state.isExistingRecipe
                    ? S.of(context).editRecipeTitle
                    : S.of(context).createRecipeTitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              actions: [
                if (state.isSaving)
                  const Padding(
                    padding: EdgeInsets.only(right: 16),
                    child: Center(
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  )
                else
                  Semantics(
                    identifier: 'recipe-builder-save',
                    child: TextButton.icon(
                      onPressed: () => _bloc.add(const SaveRecipeEvent()),
                      icon: const Icon(Icons.save_outlined),
                      label: Text(S.of(context).recipeSaveLabel),
                    ),
                  ),
              ],
            ),
            body: ListView(
              padding: const EdgeInsets.all(Dimens.spacing16),
              children: [
                UserImagePickerTile(
                  kind: UserImageKind.recipe,
                  imagePath: state.imagePath,
                  onPickFromGallery: () =>
                      _onPickImage(context, source: ImageSource.gallery),
                  onTakePhoto: () =>
                      _onPickImage(context, source: ImageSource.camera),
                  onRemove: () => _onRemoveImage(context),
                ),
                const SizedBox(height: Dimens.spacing16),
                TextField(
                  controller: _nameController,
                  decoration: InputDecoration(
                    labelText: S.of(context).recipeNameLabel,
                    border: fieldBorder,
                    enabledBorder: fieldBorder,
                  ),
                  onChanged: (v) => _bloc.add(UpdateNameEvent(v)),
                ),
                const SizedBox(height: Dimens.spacing12),
                TextField(
                  controller: _descriptionController,
                  maxLines: 2,
                  decoration: InputDecoration(
                    labelText: S.of(context).recipeDescriptionLabel,
                    border: fieldBorder,
                    enabledBorder: fieldBorder,
                  ),
                  onChanged: (v) => _bloc.add(UpdateDescriptionEvent(v)),
                ),
                const SizedBox(height: Dimens.spacing12),
                TextField(
                  controller: _servingsController,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: InputDecoration(
                    labelText: S.of(context).recipeServingsCountLabel,
                    helperText: S.of(context).recipeServingsCountHelper,
                    helperMaxLines: 2,
                    border: fieldBorder,
                    enabledBorder: fieldBorder,
                  ),
                  onChanged: (v) {
                    final parsed = v.trim().isEmpty ? null : int.tryParse(v);
                    _bloc.add(UpdateServingsCountEvent(parsed));
                  },
                ),
                const SizedBox(height: Dimens.spacing12),
                TextField(
                  controller: _tagsController,
                  decoration: InputDecoration(
                    labelText: S.of(context).recipeTagsLabel,
                    helperText: S.of(context).recipeTagsHelper,
                    helperMaxLines: 2,
                    border: fieldBorder,
                    enabledBorder: fieldBorder,
                  ),
                  onChanged: (v) {
                    final parsed = v
                        .split(',')
                        .map((t) => t.trim())
                        .where((t) => t.isNotEmpty)
                        .toList();
                    _bloc.add(UpdateTagsEvent(parsed));
                  },
                ),
                const SizedBox(height: Dimens.spacing24),
                Text(
                  S.of(context).recipeIngredientsLabel,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: Dimens.spacing8),
                if (state.ingredients.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: Dimens.spacing16,
                    ),
                    child: Center(
                      child: Text(
                        S.of(context).recipeNoIngredientsLabel,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: palette.textMuted,
                        ),
                      ),
                    ),
                  )
                else
                  ...List.generate(
                    state.ingredients.length,
                    (i) => IngredientListItem(
                      ingredient: state.ingredients[i],
                      onEdit: () => _onEditIngredient(context, i),
                      onRemove: () => _bloc.add(RemoveIngredientEvent(i)),
                    ),
                  ),
                const SizedBox(height: Dimens.spacing8),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      vertical: Dimens.spacing16,
                    ),
                    side: BorderSide(
                      color: palette.border,
                      width: Dimens.hairline,
                    ),
                    shape: Dimens.shapeM,
                  ),
                  onPressed: () => _onAddIngredient(context),
                  icon: const Icon(Icons.add_rounded),
                  label: Text(S.of(context).recipeAddIngredientLabel),
                ),
                const SizedBox(height: Dimens.spacing24),
                TextField(
                  controller: _totalWeightController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(
                      RegExp(r'^\d+([.,]\d{0,2})?$'),
                    ),
                  ],
                  decoration: InputDecoration(
                    labelText: S.of(context).recipeCookedYieldLabel,
                    helperText: S.of(context).recipeCookedYieldHelper,
                    helperMaxLines: 3,
                    border: fieldBorder,
                    enabledBorder: fieldBorder,
                  ),
                  onChanged: (v) {
                    final raw = v.replaceAll(',', '.');
                    _bloc.add(
                      UpdateTotalWeightEvent(double.tryParse(raw) ?? 0),
                    );
                  },
                ),
                if (state.cookedYieldInvalidated) ...[
                  const SizedBox(height: Dimens.spacing8),
                  Text(
                    S.of(context).recipeCookedYieldInvalidated,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
                if (state.totalWeightOverridden || state.cookedYieldInvalidated)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: () => _bloc.add(const ClearCookedYieldEvent()),
                      child: Text(
                        S.of(context).recipeUseIngredientWeightAction,
                      ),
                    ),
                  ),
                if (_smartScaleBloc != null)
                  Semantics(
                    identifier: 'recipe-use-scale-yield',
                    child: MealScaleControl(
                      active: _useScaleForYield,
                      onCapture: (captured) => _applyCapturedYield(
                        captured.formattedValue,
                        DateTime.now(),
                      ),
                      onActiveChanged: (active) {
                        setState(() => _useScaleForYield = active);
                        if (active) {
                          _smartScaleBloc?.add(
                            const ConnectSelectedScaleEvent(),
                          );
                        }
                      },
                    ),
                  ),
                const SizedBox(height: Dimens.spacing16),
                if (state.ingredients.any((i) => i.isPending))
                  Text(S.of(context).recipeDraftHint)
                else
                  RecipeNutritionSummary(
                    nutrimentsPer100: state.aggregatedNutrimentsPer100,
                    totalWeightG: state.totalWeightG,
                  ),
                const SizedBox(height: Dimens.spacing32),
              ],
            ),
          ),
        );
      },
    );
  }

  void _applyScaleReading(ScaleReading? reading) {
    if (!_useScaleForYield || reading == null) return;
    final tare = locator.isRegistered<ScaleContainerPresetStore>()
        ? locator<ScaleContainerPresetStore>().activeTareGrams
        : 0.0;
    final grams = mealQuantityFromScale(reading, containerTareGrams: tare);
    if (grams == null) return;
    _applyCapturedYield(grams, reading.timestamp);
  }

  void _applyCapturedYield(String grams, DateTime measuredAt) {
    _totalWeightController.value = TextEditingValue(
      text: grams,
      selection: TextSelection.collapsed(offset: grams.length),
    );
    _bloc.add(
      UpdateTotalWeightEvent(
        double.parse(grams),
        source: 'scale',
        measuredAt: measuredAt,
      ),
    );
  }

  bool _hasUnsavedChanges(RecipeBuilderState state) {
    if (state.didSave || state.isSaving) return false;
    return state.name.trim().isNotEmpty ||
        (state.description?.trim().isNotEmpty ?? false) ||
        state.ingredients.isNotEmpty ||
        state.servingsCount != null ||
        state.tags.isNotEmpty ||
        state.imagePath != null;
  }

  Future<bool?> _confirmDiscard(BuildContext context) {
    final s = S.of(context);
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.discardChangesTitle),
        content: Text(s.discardChangesContent),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(s.dialogCancelLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(s.discardChangesConfirmLabel),
          ),
        ],
      ),
    );
  }

  Future<void> _onAddIngredient(BuildContext context) async {
    final selectedMeal = await Navigator.of(context).push<MealEntity>(
      MaterialPageRoute(
        builder: (searchContext) => Scaffold(
          appBar: AppBar(title: Text(S.of(context).recipeAddIngredientLabel)),
          body: FoodSearchTabView(
            onMealSelected: (meal) => Navigator.of(searchContext).pop(meal),
            onBarcodePressed: () async {
              // Push the scanner in pick-mode — it pops a MealEntity back to
              // us instead of routing into the meal-detail logging flow. We
              // then thread the scanned meal through the same code path the
              // tap-to-pick handler uses, so the quantity dialog runs
              // identically whether the user typed or scanned.
              final scannedMeal = await Navigator.of(searchContext).pushNamed(
                NavigationOptions.scannerRoute,
                arguments: ScannerScreenArguments.pick(),
              );
              if (scannedMeal is MealEntity && searchContext.mounted) {
                Navigator.of(searchContext).pop(scannedMeal);
              }
            },
          ),
        ),
      ),
    );
    if (selectedMeal == null || !context.mounted) return;
    final selection = await showIngredientQuantityDialog(
      context,
      meal: selectedMeal,
      scaleBloc: _smartScaleBloc,
    );
    if (selection == null) return;
    _bloc.add(
      AddIngredientEvent(
        meal: selectedMeal,
        amount: selection.amount,
        unit: selection.unit,
      ),
    );
  }

  Future<void> _onEditIngredient(BuildContext context, int index) async {
    final ingredient = _bloc.state.ingredients[index];
    if (ingredient.isPending) {
      final resolved = await showImportedIngredientReview(
        context,
        line: ImportedIngredientLine.parse(ingredient.pendingImportLine!),
        candidates: ingredient.snapshotMeal.nutriments.energyKcal100 == null
            ? []
            : [ingredient.snapshotMeal],
      );
      if (resolved != null && mounted) {
        _bloc.add(ReplaceIngredientEvent(index, resolved));
      }
      return;
    }
    final selection = await showIngredientQuantityDialog(
      context,
      scaleBloc: _smartScaleBloc,
      meal: ingredient.snapshotMeal,
      initialAmount: ingredient.amount,
      initialUnit: ingredient.unit,
    );
    if (selection == null) return;
    _bloc.add(
      UpdateIngredientEvent(
        index: index,
        amount: selection.amount,
        unit: selection.unit,
      ),
    );
  }

  Future<void> _onPickImage(
    BuildContext context, {
    required ImageSource source,
  }) async {
    final recipeId = _bloc.state.id;
    if (recipeId == null) return;
    try {
      final picker = ImagePicker();
      // Pick at full resolution — `UserImageStorage.importFrom` re-encodes
      // to WebP at quality 80, bounding the shortest edge at 1024px, so we
      // don't need image_picker's own JPEG compression on top. Doing it in one
      // place keeps the on-disk footprint consistent regardless of which
      // source (camera / gallery) the photo came from.
      final picked = await picker.pickImage(source: source);
      if (picked == null) return;
      final relative = await UserImageStorage.importFrom(
        kind: UserImageKind.recipe,
        ownerId: recipeId,
        sourcePath: picked.path,
      );
      // Bust the in-memory Image.file cache so the new picture shows up
      // immediately instead of redrawing the previous bytes for this path.
      FileImage(File(await UserImageStorage.absolutePath(relative))).evict();
      _bloc.add(UpdateImagePathEvent(relative));
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(S.of(context).recipeSaveErrorLabel)),
      );
    }
  }

  Future<void> _onRemoveImage(BuildContext context) async {
    final current = _bloc.state.imagePath;
    if (current == null) return;
    await UserImageStorage.delete(current);
    _bloc.add(const UpdateImagePathEvent(null));
  }

  void _showSaveError(BuildContext context, SaveError error) {
    final s = S.of(context);
    final message = switch (error) {
      SaveError.nameRequired => s.recipeNameRequiredLabel,
      SaveError.needsIngredients => s.recipeNeedsIngredientsLabel,
      SaveError.invalidTotalWeight => s.recipeInvalidTotalWeightLabel,
      SaveError.unknown => s.recipeSaveErrorLabel,
    };
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }
}
