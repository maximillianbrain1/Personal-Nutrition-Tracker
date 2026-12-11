import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:opennutritracker/core/presentation/widgets/adaptive_app_scaffold.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/presentation/widgets/meal_value_unit_text.dart';
import 'package:opennutritracker/core/presentation/widgets/image_full_screen.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/utils/energy_display.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/demo/unsplash_attribution.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/edit_meal/presentation/edit_meal_screen.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/daily_kcal_overview.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_detail_bottom_sheet.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_detail_macro_nutrients.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_detail_nutriments_table.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_info_button.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_placeholder.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_title_expanded.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/off_disclaimer.dart';
import 'package:opennutritracker/features/smart_scale/data/scale_container_preset_store.dart';
import 'package:opennutritracker/features/smart_scale/domain/entity/scale_reading.dart';
import 'package:opennutritracker/features/smart_scale/domain/entity/scale_food_profile.dart';
import 'package:opennutritracker/features/smart_scale/domain/repository/scale_repository.dart';
import 'package:opennutritracker/features/smart_scale/domain/scale_quantity_policy.dart';
import 'package:opennutritracker/features/smart_scale/presentation/bloc/smart_scale_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';

class MealDetailScreen extends StatefulWidget {
  const MealDetailScreen({super.key});

  @override
  State<MealDetailScreen> createState() => _MealDetailScreenState();
}

class _MealDetailScreenState extends State<MealDetailScreen> {
  static const _containerSize = 350.0;

  static const String _initialQuantityMetric = '100';
  static const String _initialQuantityImperial = '1';

  final log = Logger('ItemDetailScreen');

  late MealDetailBloc _mealDetailBloc;
  SmartScaleBloc? _smartScaleBloc;
  ScaleRepository? _scaleRepository;
  final _scrollController = ScrollController();

  late MealEntity meal;
  late DateTime _day;
  late IntakeTypeEntity intakeTypeEntity;

  final quantityTextController = TextEditingController();
  late bool _usesImperialUnits;
  bool _showMicronutrients = false;

  String _initialUnit = "";
  String _initialQuantity = "";

  bool _hydrationRequested = false;
  bool _argumentsLoaded = false;
  bool _userChangedSelection = false;
  bool _useScale = false;
  bool _reverseScaleMode = false;

  // Scroll distance from expandedHeight down to the collapsed SliverAppBar
  // (toolbar + bottom bar): 268-124 with the DailyKcalOverview bottom bar,
  // 200-56 without it — always 144 either way, so no need to key it off
  // dayKcalGoal.
  static const double _collapseScrollThreshold = 144.0;
  bool _showAppBarTitle = false;

  @override
  void initState() {
    _mealDetailBloc = locator<MealDetailBloc>();
    if (locator.isRegistered<ScaleRepository>() &&
        locator.isRegistered<SmartScaleBloc>()) {
      _scaleRepository = locator<ScaleRepository>()..acquireSession();
      _smartScaleBloc = locator<SmartScaleBloc>()
        ..add(const InitializeSmartScaleEvent(connect: true));
    }
    _loadMicronutrientSetting();
    _scrollController.addListener(_handleScroll);
    super.initState();
  }

  @override
  void dispose() {
    _scrollController.removeListener(_handleScroll);
    _scrollController.dispose();
    quantityTextController.dispose();
    final scaleRepository = _scaleRepository;
    final smartScaleBloc = _smartScaleBloc;
    if (scaleRepository != null) unawaited(scaleRepository.releaseSession());
    if (smartScaleBloc != null) unawaited(smartScaleBloc.close());
    super.dispose();
  }

  void _handleScroll() {
    final show = _scrollController.offset >= _collapseScrollThreshold - 4;
    if (show != _showAppBarTitle) {
      setState(() => _showAppBarTitle = show);
    }
  }

  Future<void> _loadMicronutrientSetting() async {
    final config = await locator<GetConfigUsecase>().getConfig();
    if (mounted) {
      setState(() => _showMicronutrients = config.showMicronutrients);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Window metrics, locale, and theme can change while weighing a meal.
    // Do not restore the original search result over the hydrated product or
    // resend its food profile to the scale when that happens.
    if (_argumentsLoaded) return;
    final args =
        ModalRoute.of(context)?.settings.arguments as MealDetailScreenArguments;
    _argumentsLoaded = true;
    meal = args.mealEntity;
    _syncScaleFoodProfile();
    _day = args.day;
    intakeTypeEntity = args.intakeTypeEntity;
    _usesImperialUnits = args.usesImperialUnits;

    if (_initialUnit.isEmpty && args.initialUnit != null) {
      _initialUnit = args.initialUnit!;
    }
    if (_initialQuantity.isEmpty && args.initialQuantity != null) {
      _initialQuantity = args.initialQuantity!.toString();
      quantityTextController.text = _initialQuantity;
      _mealDetailBloc.add(
        UpdateKcalEvent(
          meal: meal,
          totalQuantity: _initialQuantity,
          selectedUnit: _initialUnit,
        ),
      );
    }

    _mealDetailBloc.add(LoadDailyTotalsEvent(_day));

    // Thin OFF search results get hydrated to the full product record (serving
    // fields + micronutrients) once, in the background; the listener in build()
    // swaps the displayed meal in when it arrives.
    if (!_hydrationRequested) {
      _hydrationRequested = true;
      _mealDetailBloc.add(HydrateMealEvent(meal));
    }

    _applyInitialSelection();
  }

  /// Pick the default unit and quantity from the meal's shape. Serving-based
  /// meals default to 1 serving; otherwise to 100 g/ml (or 1 oz/fl oz in
  /// imperial). Guarded so it only runs while the user hasn't chosen yet, and
  /// re-run after hydration reveals serving values.
  void _applyInitialSelection() {
    if (_initialUnit == "") {
      // `scalableServingQuantity`, not `hasServingValues` (#629): the latter
      // is true for a record whose serving is unparseable text, and nothing
      // can scale those — they defaulted to "1 serving" and logged 1 g.
      if (meal.scalableServingQuantity != null) {
        _initialUnit = UnitDropdownItem.serving.toString();
      } else if (meal.isLiquid) {
        _initialUnit = _usesImperialUnits
            ? UnitDropdownItem.flOz.toString()
            : UnitDropdownItem.ml.toString();
      } else if (meal.isSolid) {
        _initialUnit = _usesImperialUnits
            ? UnitDropdownItem.oz.toString()
            : UnitDropdownItem.g.toString();
      } else {
        _initialUnit = UnitDropdownItem.gml.toString();
      }
      _mealDetailBloc.add(
        UpdateKcalEvent(meal: meal, selectedUnit: _initialUnit),
      );
    }

    if (_initialQuantity == "") {
      // Gated the same way as the unit above, so a bare "1" can never end
      // up beside a weight unit.
      if (meal.scalableServingQuantity != null) {
        _initialQuantity = "1";
        quantityTextController.text = "1";
      } else if (_usesImperialUnits) {
        _initialQuantity = _initialQuantityImperial;
        quantityTextController.text = _initialQuantityImperial;
      } else {
        _initialQuantity = _initialQuantityMetric;
        quantityTextController.text = _initialQuantityMetric;
      }
      _mealDetailBloc.add(
        UpdateKcalEvent(meal: meal, totalQuantity: quantityTextController.text),
      );
    }
  }

  /// Apply the hydrated full product to the screen. If the user hasn't touched
  /// the quantity/unit yet, re-pick the defaults (so serving becomes the
  /// default now that serving data exists); otherwise just recompute totals
  /// against the fuller nutriments while keeping the user's selection.
  void _onMealHydrated(MealEntity full) {
    setState(() => meal = full);
    _syncScaleFoodProfile();
    if (_userChangedSelection) {
      var selectedUnit = _mealDetailBloc.state.selectedUnit;
      if (selectedUnit == UnitDropdownItem.serving.toString() &&
          full.scalableServingQuantity == null) {
        selectedUnit = full.isLiquid
            ? UnitDropdownItem.ml.toString()
            : UnitDropdownItem.g.toString();
      }
      _mealDetailBloc.add(
        UpdateKcalEvent(
          meal: meal,
          totalQuantity: quantityTextController.text,
          selectedUnit: selectedUnit,
        ),
      );
    } else {
      _initialUnit = "";
      _initialQuantity = "";
      _applyInitialSelection();
    }
  }

  void _syncScaleFoodProfile() {
    final repository = _scaleRepository;
    if (repository == null) return;
    final nutrients = meal.nutriments;
    unawaited(
      repository.setFoodProfile(
        ScaleFoodProfile(
          name: meal.name ?? 'Food',
          nutrientsPer100g: [
            nutrients.energyKcal100,
            nutrients.proteins100,
            nutrients.fat100,
            nutrients.saturatedFat100,
            nutrients.transFat100,
            nutrients.carbohydrates100,
            nutrients.fiber100,
            nutrients.sugars100,
            nutrients.cholesterol100,
            nutrients.sodium100,
            nutrients.iron100,
          ],
        ),
      ),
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
    return BlocListener<MealDetailBloc, MealDetailState>(
      bloc: _mealDetailBloc,
      listenWhen: (prev, curr) =>
          curr.hydratedMeal != null && curr.hydratedMeal != prev.hydratedMeal,
      listener: (context, state) => _onMealHydrated(state.hydratedMeal!),
      child: SafeArea(
        child: Scaffold(
          backgroundColor:
              (Theme.of(context).brightness == Brightness.dark
                      ? AppPalette.dark
                      : AppPalette.light)
                  .canvas,
          body: ReadableContent(
            child: BlocBuilder<MealDetailBloc, MealDetailState>(
              bloc: _mealDetailBloc,
              builder: (context, state) {
                if (state is MealDetailInitial) {
                  return _getLoadedContent(
                    context,
                    state.totalQuantityConverted,
                    state.totalKcal,
                    state.totalCarbs,
                    state.totalFat,
                    state.totalProtein,
                    state.selectedUnit,
                    state.dayKcalConsumed,
                    state.dayKcalGoal,
                    state.isHydrating,
                  );
                }
                return const Center(child: CircularProgressIndicator());
              },
            ),
          ),
          bottomSheet: BlocSelector<MealDetailBloc, MealDetailState, String>(
            bloc: _mealDetailBloc,
            selector: (state) => state.selectedUnit,
            builder: (context, selectedUnit) {
              return ReadableContent(
                child: MealDetailBottomSheet(
                  product: meal,
                  day: _day,
                  intakeTypeEntity: intakeTypeEntity,
                  selectedUnit: selectedUnit,
                  mealDetailBloc: _mealDetailBloc,
                  quantityTextController: quantityTextController,
                  onQuantityOrUnitChanged: onQuantityOrUnitChanged,
                  useScale: _useScale,
                  showScale: _smartScaleBloc != null,
                  reverseScaleMode: _reverseScaleMode,
                  onReverseScaleModeChanged: (v) =>
                      setState(() => _reverseScaleMode = v),
                  onScaleCaptured: _applyCapturedScaleQuantity,
                  onScaleActiveChanged: (active) {
                    setState(() => _useScale = active);
                    if (active) {
                      _smartScaleBloc?.add(const ConnectSelectedScaleEvent());
                    }
                  },
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  void _applyScaleReading(ScaleReading? reading) {
    if (!_useScale || reading == null) return;
    final tare = locator.isRegistered<ScaleContainerPresetStore>()
        ? locator<ScaleContainerPresetStore>().activeTareGrams
        : 0.0;
    final captured = extractScaleQuantity(
      reading,
      reverseMode: _reverseScaleMode,
      containerTareGrams: tare,
    );
    if (captured == null) return;
    _applyCapturedScaleQuantity(captured);
  }

  void _applyCapturedScaleQuantity(ScaleCapturedQuantity captured) {
    _userChangedSelection = true;
    final text = captured.formattedValue;
    final unit = switch (captured.unit) {
      ScaleUnit.grams => UnitDropdownItem.g.toString(),
      ScaleUnit.millilitres =>
        meal.isLiquid
            ? UnitDropdownItem.ml.toString()
            : UnitDropdownItem.g.toString(),
      ScaleUnit.fluidOunces =>
        meal.isLiquid
            ? UnitDropdownItem.flOz.toString()
            : UnitDropdownItem.oz.toString(),
    };
    quantityTextController.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _mealDetailBloc.add(
      UpdateKcalEvent(
        meal: meal,
        totalQuantity: text,
        selectedUnit: unit,
      ),
    );
  }

  Widget _getLoadedContent(
    BuildContext context,
    String totalQuantity,
    double totalKcal,
    double totalCarbs,
    double totalFat,
    double totalProtein,
    String selectedUnit,
    double dayKcalConsumed,
    double dayKcalGoal,
    bool isHydrating,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    return CustomScrollView(
      controller: _scrollController,
      slivers: [
        SliverAppBar(
          pinned: true,
          backgroundColor: palette.surface,
          surfaceTintColor: Colors.transparent,
          expandedHeight: dayKcalGoal > 0 ? 268 : 200,
          // The real toolbar title slot, not FlexibleSpaceBar.title: that
          // widget bottom-anchors itself within the whole flexible-space
          // stack (which includes the `bottom` bar's height), so with the
          // DailyKcalOverview bottom bar present it renders underneath that
          // bar instead of in the visible toolbar row.
          title: AnimatedOpacity(
            opacity: _showAppBarTitle ? 1.0 : 0.0,
            duration: const Duration(milliseconds: 200),
            child: Text(
              meal.name ?? '',
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          bottom: PreferredSize(
            preferredSize: Size.fromHeight(dayKcalGoal > 0 ? 68 : 0),
            child: DailyKcalOverview(
              dayKcalConsumed: dayKcalConsumed,
              dayKcalGoal: dayKcalGoal,
              currentSelectionKcal: totalKcal,
            ),
          ),
          flexibleSpace: FlexibleSpaceBar(
            background: Padding(
              padding: EdgeInsets.only(bottom: dayKcalGoal > 0 ? 68 : 0),
              child: MealTitleExpanded(
                meal: meal,
                usesImperialUnits: _usesImperialUnits,
              ),
            ),
          ),
          actions: [
            Semantics(
              identifier: 'meal-detail-edit',
              child: IconButton(
                onPressed: () {
                  Navigator.of(context).pushNamed(
                    NavigationOptions.editMealRoute,
                    arguments: EditMealScreenArguments(
                      _day,
                      meal,
                      intakeTypeEntity,
                      _usesImperialUnits,
                    ),
                  );
                },
                icon: const Icon(Icons.edit_rounded),
              ),
            ),
          ],
        ),
        SliverList(
          delegate: SliverChildListDelegate([
            const SizedBox(height: 16),
            Center(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(80),
                child: GestureDetector(
                  child: Hero(
                    tag: ImageFullScreen.fullScreenHeroTag,
                    child: CachedNetworkImage(
                      width: 250,
                      height: 250,
                      cacheManager: locator<CacheManager>(),
                      imageUrl: meal.mainImageUrl ?? "",
                      fit: BoxFit.cover,
                      placeholder: (context, string) => const MealPlaceholder(),
                      errorWidget: (context, url, error) =>
                          const MealPlaceholder(),
                    ),
                  ),
                  onTap: () {
                    Navigator.of(context).pushNamed(
                      NavigationOptions.imageFullScreenRoute,
                      arguments: ImageFullScreenArguments(
                        meal.mainImageUrl ?? "",
                      ),
                    );
                  },
                ),
              ),
            ),
            UnsplashCreditLine(imageUrl: meal.mainImageUrl),
            Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                children: [
                  Row(
                    children: [
                      Text(
                        EnergyDisplay.formatWithUnit(context, totalKcal),
                        style: Theme.of(context).textTheme.headlineSmall
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      MealValueUnitText(
                        value: double.parse(totalQuantity),
                        meal: meal,
                        displayUnit:
                            selectedUnit == UnitDropdownItem.serving.toString()
                            ? meal.servingUnit
                            : selectedUnit,
                        usesImperialUnits: _usesImperialUnits,
                        textStyle: Theme.of(context).textTheme.bodyMedium,
                        prefix: ' / ',
                      ),
                    ],
                  ),
                  const SizedBox(height: Dimens.spacing16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      MealDetailMacroNutrients(
                        typeString: S.of(context).carbsLabel,
                        value: totalCarbs,
                        color: palette.carbs,
                      ),
                      MealDetailMacroNutrients(
                        typeString: S.of(context).fatLabel,
                        value: totalFat,
                        color: palette.fat,
                      ),
                      MealDetailMacroNutrients(
                        typeString: S.of(context).proteinLabel,
                        value: totalProtein,
                        color: palette.protein,
                      ),
                    ],
                  ),
                  const SizedBox(height: Dimens.spacing24),
                  Divider(color: palette.border, height: Dimens.hairline),
                  const SizedBox(height: Dimens.spacing24),
                  if (isHydrating)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 16.0),
                      child: LinearProgressIndicator(minHeight: 2),
                    ),
                  MealDetailNutrimentsTable(
                    product: meal,
                    usesImperialUnits: _usesImperialUnits,
                    servingQuantity: meal.servingQuantity,
                    servingUnit: meal.servingUnit,
                    showMicronutrients: _showMicronutrients,
                  ),
                  const SizedBox(height: 32.0),
                  MealInfoButton(
                    url: meal.url,
                    source: meal.source,
                    backendSource: meal.backendSource,
                  ),
                  meal.source == MealSourceEntity.off
                      ? const Column(
                          children: [SizedBox(height: 32), OffDisclaimer()],
                        )
                      : const SizedBox(),
                  const SizedBox(height: 200.0), // height added to scroll
                ],
              ),
            ),
          ]),
        ),
      ],
    );
  }

  void onQuantityOrUnitChanged(String? quantityString, String? unit) {
    if (quantityString == null || unit == null) {
      return;
    }
    _userChangedSelection = true;
    if (_useScale) setState(() => _useScale = false);
    _mealDetailBloc.add(
      UpdateKcalEvent(
        meal: meal,
        totalQuantity: quantityString,
        selectedUnit: unit,
      ),
    );
    _scrollToCalorieText();
  }

  void _scrollToCalorieText() {
    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        _containerSize - 50,
        duration: const Duration(seconds: 1),
        curve: Curves.easeInOut,
      );
    }
  }
}

class MealDetailScreenArguments {
  final MealEntity mealEntity;
  final IntakeTypeEntity intakeTypeEntity;
  final DateTime day;
  final bool usesImperialUnits;
  final String? initialUnit;
  final double? initialQuantity;

  MealDetailScreenArguments(
    this.mealEntity,
    this.intakeTypeEntity,
    this.day,
    this.usesImperialUnits, {
    this.initialUnit,
    this.initialQuantity,
  });
}
