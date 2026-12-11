import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/send_intake_to_profiles_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/app_card.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/navigation_predicates.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/household/data/fridge_batch_store.dart';
import 'package:opennutritracker/features/household/domain/entity/household_serving_session.dart';
import 'package:opennutritracker/features/household/domain/household_nutrition.dart';
import 'package:opennutritracker/features/smart_scale/data/scale_container_preset_store.dart';
import 'package:opennutritracker/features/smart_scale/domain/entity/scale_food_profile.dart';
import 'package:opennutritracker/features/smart_scale/domain/entity/scale_reading.dart';
import 'package:opennutritracker/features/smart_scale/domain/repository/scale_repository.dart';
import 'package:opennutritracker/features/smart_scale/domain/scale_quantity_policy.dart';
import 'package:opennutritracker/features/smart_scale/presentation/bloc/smart_scale_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';

enum ScoopTargetKind { none, proteinGrams, caloriesKcal }

class HouseholdServingArguments {
  final MealEntity meal;
  final IntakeTypeEntity mealType;
  final DateTime dateTime;
  final double? batchWeightGrams;
  final String? fridgeBatchId;

  const HouseholdServingArguments({
    required this.meal,
    required this.mealType,
    required this.dateTime,
    this.batchWeightGrams,
    this.fridgeBatchId,
  });
}

class HouseholdServingScreen extends StatefulWidget {
  const HouseholdServingScreen({super.key});

  @override
  State<HouseholdServingScreen> createState() => _HouseholdServingScreenState();
}

class _HouseholdServingScreenState extends State<HouseholdServingScreen> {
  final Map<String, TextEditingController> _controllers = {};
  final Map<String, HouseholdQuantitySource> _sources = {};
  final TextEditingController _scoopTargetController = TextEditingController();
  late final List<ProfileEntity> _allProfiles;
  late List<ProfileEntity> _members;
  late HouseholdServingArguments _arguments;
  late final String _sessionId;
  SmartScaleBloc? _scaleBloc;
  ScaleRepository? _scaleRepository;
  int _currentIndex = 0;
  bool _reviewing = false;
  bool _logging = false;
  bool _initialized = false;
  bool _reversePotMode = false;
  bool _saveLeftoversToFridge = true;
  ScoopTargetKind _scoopTargetKind = ScoopTargetKind.none;
  bool _hapticFiredForTarget = false;

  @override
  void initState() {
    super.initState();
    _allProfiles = locator<GetProfilesUsecase>().getProfiles();
    _members = _allProfiles.where((p) => p.isHouseholdMember).toList();
    if (_members.isEmpty && _allProfiles.isNotEmpty) {
      _members = List<ProfileEntity>.of(_allProfiles);
    }
    _sessionId = DateTime.now().microsecondsSinceEpoch.toString();
    for (final profile in _members) {
      _controllers[profile.id] = TextEditingController();
    }
    if (locator.isRegistered<SmartScaleBloc>() &&
        locator.isRegistered<ScaleRepository>()) {
      _scaleRepository = locator<ScaleRepository>()..acquireSession();
      _scaleBloc = locator<SmartScaleBloc>()
        ..add(const InitializeSmartScaleEvent(connect: true));
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    _arguments =
        ModalRoute.of(context)!.settings.arguments as HouseholdServingArguments;
    _syncScaleFoodProfile();
  }

  void _syncScaleFoodProfile() {
    final repo = _scaleRepository;
    if (repo == null) return;
    final nutrients = _arguments.meal.nutriments;
    unawaited(
      repo.setFoodProfile(
        ScaleFoodProfile(
          name: _arguments.meal.name ?? 'Batch',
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
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    _scoopTargetController.dispose();
    final repository = _scaleRepository;
    final bloc = _scaleBloc;
    if (repository != null) unawaited(repository.releaseSession());
    if (bloc != null) unawaited(bloc.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bloc = _scaleBloc;
    if (bloc == null) return _buildScaffold(context, null);
    return BlocProvider.value(
      value: bloc,
      child: BlocConsumer<SmartScaleBloc, SmartScaleState>(
        listenWhen: (prev, curr) => curr.reading != prev.reading,
        listener: (context, state) => _checkScoopTargetHaptic(state.reading),
        builder: (context, state) => _buildScaffold(context, state),
      ),
    );
  }

  void _checkScoopTargetHaptic(ScaleReading? reading) {
    final targetGrams = _computedScoopTargetGrams;
    if (reading == null || targetGrams == null || targetGrams <= 0) return;
    final currentGrams = _effectiveLiveGrams(reading);
    if (currentGrams == null) return;
    final ratio = currentGrams / targetGrams;
    if (ratio >= 0.96 && ratio <= 1.06) {
      if (!_hapticFiredForTarget) {
        _hapticFiredForTarget = true;
        unawaited(HapticFeedback.mediumImpact());
      }
    } else if (ratio < 0.90 || ratio > 1.12) {
      _hapticFiredForTarget = false;
    }
  }

  double? _effectiveLiveGrams(ScaleReading? reading) {
    if (reading == null) return null;
    if (_reversePotMode && reading.value < 0) {
      return reading.value.abs();
    }
    final tare = locator.isRegistered<ScaleContainerPresetStore>()
        ? locator<ScaleContainerPresetStore>().activeTareGrams
        : 0.0;
    final net = reading.value - tare;
    return net > 0 ? net : null;
  }

  double? get _computedScoopTargetGrams {
    final raw = double.tryParse(
      _scoopTargetController.text.replaceAll(',', '.'),
    );
    if (raw == null || raw <= 0) return null;
    return switch (_scoopTargetKind) {
      ScoopTargetKind.none => null,
      ScoopTargetKind.proteinGrams => HouseholdNutrition.gramsForTargetProtein(
        _arguments.meal.nutriments,
        raw,
      ),
      ScoopTargetKind.caloriesKcal => HouseholdNutrition.gramsForTargetKcal(
        _arguments.meal.nutriments,
        raw,
      ),
    };
  }

  Widget _buildScaffold(BuildContext context, SmartScaleState? scaleState) {
    final s = S.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    return Scaffold(
      backgroundColor: palette.canvas,
      appBar: AppBar(
        title: Text(
          s.householdServingTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            tooltip: s.householdSettingsTitle,
            icon: const Icon(Icons.tune_rounded),
            onPressed: () => Navigator.of(
              context,
            ).pushNamed(NavigationOptions.householdSettingsRoute),
          ),
        ],
      ),
      body: _members.isEmpty
          ? _emptyState(context)
          : _reviewing
          ? _review(context, palette)
          : _weighing(context, palette, scaleState),
    );
  }

  Widget _emptyState(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.groups_outlined, size: 52),
          const SizedBox(height: 16),
          Text(
            S.of(context).householdEmptyMessage,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: () => Navigator.of(
              context,
            ).pushNamed(NavigationOptions.householdSettingsRoute),
            icon: const Icon(Icons.person_add_alt_1_rounded),
            label: Text(S.of(context).householdSettingsTitle),
          ),
        ],
      ),
    ),
  );

  Widget _weighing(
    BuildContext context,
    AppPalette palette,
    SmartScaleState? scaleState,
  ) {
    final s = S.of(context);
    final current = _members[_currentIndex.clamp(0, _members.length - 1)];
    final reading = scaleState?.reading;
    final tare = locator.isRegistered<ScaleContainerPresetStore>()
        ? locator<ScaleContainerPresetStore>().activeTareGrams
        : 0.0;
    final captured = reading == null
        ? null
        : extractScaleQuantity(
            reading,
            reverseMode: _reversePotMode,
            containerTareGrams: tare,
          );
    final usableScaleValue = captured?.unit == ScaleUnit.grams
        ? captured?.formattedValue
        : null;
    final previewGrams =
        _grams(current) ?? _effectiveLiveGrams(reading) ?? 0.0;
    final liveProjection = HouseholdNutrition.forGrams(
      _arguments.meal.nutriments,
      previewGrams,
    );
    final targetGrams = _computedScoopTargetGrams;
    final allReady = _members.every(_hasQuantity);

    return ListView(
      padding: const EdgeInsets.all(Dimens.spacing16),
      children: [
        Text(
          _arguments.meal.name ?? '',
          style: Theme.of(
            context,
          ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
        ),
        if (_arguments.batchWeightGrams != null)
          Text(
            s.householdBatchWeight(
              _arguments.batchWeightGrams!.toStringAsFixed(1),
            ),
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: palette.textMuted),
          ),
        const SizedBox(height: Dimens.spacing16),
        Text(
          s.householdServeMember(_displayName(context, current)),
          style: Theme.of(
            context,
          ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: Dimens.spacing12),
        _scaleCard(context, palette, scaleState),
        if (usableScaleValue != null) ...[
          const SizedBox(height: Dimens.spacing12),
          Semantics(
            identifier: 'household-use-scale-reading',
            child: FilledButton.icon(
              onPressed: () => _useScaleValue(current, usableScaleValue),
              icon: const Icon(Icons.scale_rounded),
              label: Text(
                captured?.isReverseDelta == true
                    ? '${s.householdUseWeight(usableScaleValue)} (scooped out)'
                    : s.householdUseWeight(usableScaleValue),
              ),
            ),
          ),
        ],
        const SizedBox(height: Dimens.spacing12),
        _buildScoopToTargetCard(context, palette, previewGrams, targetGrams),
        const SizedBox(height: Dimens.spacing12),
        _buildLiveMacroPreviewCard(
          context,
          palette,
          previewGrams,
          liveProjection,
        ),
        const SizedBox(height: Dimens.spacing16),
        Text(
          s.householdManualEntry,
          style: Theme.of(
            context,
          ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: Dimens.spacing8),
        _quantityField(current),
        const SizedBox(height: Dimens.spacing20),
        Semantics(
          identifier: 'household-next-member',
          child: FilledButton(
            onPressed: _hasQuantity(current) ? _advance : null,
            child: Text(
              allReady && _currentIndex == _members.length - 1
                  ? s.householdReviewAction
                  : _currentIndex == _members.length - 1
                  ? '${s.householdNextMember} (unweighed)'
                  : s.householdNextMember,
            ),
          ),
        ),
        const SizedBox(height: Dimens.spacing24),
        Text(
          s.householdMembersLabel,
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: Dimens.spacing8),
        AppCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (var i = 0; i < _members.length; i++) ...[
                if (i > 0) const Divider(height: 1),
                ListTile(
                  selected: i == _currentIndex,
                  leading: CircleAvatar(child: Text('${i + 1}')),
                  title: Text(_displayName(context, _members[i])),
                  subtitle: Text(_quantityLabel(context, _members[i])),
                  trailing: IconButton(
                    tooltip: 'Skip for this meal',
                    onPressed: _members.length == 1
                        ? null
                        : () => _removeMember(_members[i]),
                    icon: const Icon(Icons.person_remove_outlined),
                  ),
                  onTap: () => setState(() => _currentIndex = i),
                ),
              ],
            ],
          ),
        ),
        if (_allProfiles.any((p) => !_members.contains(p)))
          Padding(
            padding: const EdgeInsets.only(top: Dimens.spacing8),
            child: Semantics(
              identifier: 'household-add-member',
              child: TextButton.icon(
                onPressed: _addMember,
                icon: const Icon(Icons.person_add_alt_1_rounded),
                label: Text(s.householdAddMember),
              ),
            ),
          ),
      ],
    );
  }

  Widget _scaleCard(
    BuildContext context,
    AppPalette palette,
    SmartScaleState? state,
  ) {
    final s = S.of(context);
    final connected = state?.status == ScaleConnectionStatus.connected;
    final reading = state?.reading;
    String value = s.smartScaleWaiting;
    if (reading != null) {
      value = reading.unit == ScaleUnit.grams
          ? s.smartScaleReading(reading.value.toStringAsFixed(1))
          : s.smartScaleUseGrams;
    }
    return AppCard(
      padding: const EdgeInsets.all(Dimens.spacing16),
      child: Column(
        children: [
          Row(
            children: [
              Icon(
                Icons.scale_rounded,
                color: connected
                    ? Theme.of(context).colorScheme.primary
                    : palette.textMuted,
              ),
              const SizedBox(width: Dimens.spacing12),
              Expanded(
                child: Text(
                  connected
                      ? s.smartScaleConnected
                      : s.smartScaleDisconnected,
                ),
              ),
              if (reading?.stable == true)
                Icon(
                  Icons.check_circle_rounded,
                  color: Theme.of(context).colorScheme.primary,
                ),
            ],
          ),
          const SizedBox(height: Dimens.spacing12),
          Text(
            value,
            style: Theme.of(
              context,
            ).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: Dimens.spacing8),
          Text(
            _reversePotMode
                ? 'Place pot on scale, press Tare, then scoop onto plate (−g captures portion).'
                : s.householdTareHint,
            textAlign: TextAlign.center,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: palette.textMuted),
          ),
          const SizedBox(height: Dimens.spacing8),
          Semantics(
            identifier: 'household-reverse-pot-mode',
            child: FilterChip(
              visualDensity: VisualDensity.compact,
              label: const Text('Pot-subtract mode (scoop out)'),
              selected: _reversePotMode,
              onSelected: (v) => setState(() => _reversePotMode = v),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildScoopToTargetCard(
    BuildContext context,
    AppPalette palette,
    double currentGrams,
    double? targetGrams,
  ) {
    final progress = (targetGrams != null && targetGrams > 0)
        ? (currentGrams / targetGrams).clamp(0.0, 1.25)
        : 0.0;
    return AppCard(
      padding: const EdgeInsets.all(Dimens.spacing12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: Dimens.spacing8,
            runSpacing: Dimens.spacing4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Scoop-to-Target:',
                style: Theme.of(
                  context,
                ).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
              ),
              ChoiceChip(
                visualDensity: VisualDensity.compact,
                label: const Text('Off'),
                selected: _scoopTargetKind == ScoopTargetKind.none,
                onSelected: (_) => setState(
                  () => _scoopTargetKind = ScoopTargetKind.none,
                ),
              ),
              Semantics(
                identifier: 'household-target-protein',
                child: ChoiceChip(
                  visualDensity: VisualDensity.compact,
                  label: Text(S.of(context).mealProteinLabel),
                  selected: _scoopTargetKind == ScoopTargetKind.proteinGrams,
                  onSelected: (_) => setState(() {
                    _scoopTargetKind = ScoopTargetKind.proteinGrams;
                    if (_scoopTargetController.text.isEmpty) {
                      _scoopTargetController.text = '40';
                    }
                  }),
                ),
              ),
              Semantics(
                identifier: 'household-target-kcal',
                child: ChoiceChip(
                  visualDensity: VisualDensity.compact,
                  label: const Text('kcal'),
                  selected: _scoopTargetKind == ScoopTargetKind.caloriesKcal,
                  onSelected: (_) => setState(() {
                    _scoopTargetKind = ScoopTargetKind.caloriesKcal;
                    if (_scoopTargetController.text.isEmpty) {
                      _scoopTargetController.text = '550';
                    }
                  }),
                ),
              ),
            ],
          ),
          if (_scoopTargetKind != ScoopTargetKind.none) ...[
            const SizedBox(height: Dimens.spacing8),
            Row(
              children: [
                SizedBox(
                  width: 120,
                  child: Semantics(
                    identifier: 'household-target-input',
                    child: TextField(
                      controller: _scoopTargetController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        isDense: true,
                        suffixText:
                            _scoopTargetKind == ScoopTargetKind.proteinGrams
                            ? 'g'
                            : 'kcal',
                        border: const OutlineInputBorder(),
                      ),
                      onChanged: (_) => setState(() {
                        _hapticFiredForTarget = false;
                      }),
                    ),
                  ),
                ),
                const SizedBox(width: Dimens.spacing12),
                Expanded(
                  child: Text(
                    targetGrams == null
                        ? 'Target unavailable for this item'
                        : 'Pour ${targetGrams.toStringAsFixed(0)} g '
                              '(${(targetGrams - currentGrams) > 0 ? '${(targetGrams - currentGrams).toStringAsFixed(0)} g more' : 'target reached!'})',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                ),
              ],
            ),
            if (targetGrams != null) ...[
              const SizedBox(height: Dimens.spacing8),
              ClipRRect(
                borderRadius: Dimens.borderRadiusS,
                child: LinearProgressIndicator(
                  minHeight: 8,
                  value: progress.clamp(0.0, 1.0),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildLiveMacroPreviewCard(
    BuildContext context,
    AppPalette palette,
    double grams,
    HouseholdNutrition proj,
  ) {
    final s = S.of(context);
    return AppCard(
      padding: const EdgeInsets.symmetric(
        horizontal: Dimens.spacing12,
        vertical: Dimens.spacing12,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          _macroStat(context, 'Portion', '${grams.toStringAsFixed(0)} g'),
          _macroStat(context, 'Energy', '${proj.energyKcal?.round() ?? 0} kcal'),
          _macroStat(
            context,
            s.mealProteinLabel,
            '${proj.proteins?.toStringAsFixed(1) ?? '0'} g',
          ),
          _macroStat(
            context,
            s.mealCarbsLabel,
            '${proj.carbohydrates?.toStringAsFixed(1) ?? '0'} g',
          ),
          _macroStat(
            context,
            s.mealFatLabel,
            '${proj.fat?.toStringAsFixed(1) ?? '0'} g',
          ),
        ],
      ),
    );
  }

  Widget _macroStat(BuildContext context, String label, String value) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: Theme.of(context).textTheme.labelSmall),
        const SizedBox(height: 2),
        Text(
          value,
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
      ],
    );
  }

  Widget _quantityField(ProfileEntity profile) => Semantics(
    identifier: 'household-quantity',
    child: TextField(
      controller: _controllers[profile.id],
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp(r'^\d+([.,]\d{0,1})?$')),
      ],
      decoration: const InputDecoration(
        suffixText: 'g',
        border: OutlineInputBorder(),
      ),
      onChanged: (_) => setState(() {
        _sources[profile.id] = HouseholdQuantitySource.manual;
      }),
    ),
  );

  Widget _review(BuildContext context, AppPalette palette) {
    final s = S.of(context);
    final session = _session;
    final hasPositiveLeftovers =
        _arguments.fridgeBatchId == null &&
        session.remainingGrams != null &&
        session.remainingGrams! > 5;

    return ListView(
      padding: const EdgeInsets.all(Dimens.spacing16),
      children: [
        Text(
          _arguments.meal.name ?? '',
          style: Theme.of(
            context,
          ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
        ),
        Text(
          _mealTypeLabel(context, _arguments.mealType),
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: palette.textMuted),
        ),
        const SizedBox(height: Dimens.spacing16),
        for (var i = 0; i < session.servings.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: Dimens.spacing8),
            child: AppCard(
              padding: EdgeInsets.zero,
              child: ListTile(
                title: Text(_displayName(context, session.servings[i].profile)),
                subtitle: Text(
                  '${session.servings[i].grams.toStringAsFixed(1)} g\n'
                  '${HouseholdNutrition.forGrams(_arguments.meal.nutriments, session.servings[i].grams).energyKcal?.round() ?? 0} kcal · '
                  '${s.mealProteinLabel}: ${HouseholdNutrition.forGrams(_arguments.meal.nutriments, session.servings[i].grams).proteins?.toStringAsFixed(1) ?? '0'} g',
                ),
                isThreeLine: true,
                trailing: IconButton(
                  tooltip: s.editMealLabel,
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => setState(() {
                    _currentIndex = i;
                    _reviewing = false;
                  }),
                ),
              ),
            ),
          ),
        const SizedBox(height: Dimens.spacing12),
        Text(
          s.householdTotalPortioned(
            session.totalPortionedGrams.toStringAsFixed(1),
          ),
          style: Theme.of(
            context,
          ).textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w700),
        ),
        if (session.remainingGrams != null)
          Text(
            s.householdRemaining(session.remainingGrams!.toStringAsFixed(1)),
            style: TextStyle(
              color: session.remainingGrams! < 0
                  ? Theme.of(context).colorScheme.error
                  : palette.textMuted,
            ),
          ),
        if (hasPositiveLeftovers &&
            locator.isRegistered<FridgeBatchStore>()) ...[
          const SizedBox(height: Dimens.spacing12),
          AppCard(
            padding: EdgeInsets.zero,
            child: Semantics(
              identifier: 'household-save-leftovers-fridge',
              child: SwitchListTile(
                secondary: const Icon(Icons.kitchen_rounded),
                title: Text(
                  'Save ${session.remainingGrams!.toStringAsFixed(0)} g leftovers to In the Fridge',
                ),
                subtitle: const Text(
                  'Creates a 1-tap quick-log shortcut on Home for tomorrow',
                ),
                value: _saveLeftoversToFridge,
                onChanged: (v) => setState(() => _saveLeftoversToFridge = v),
              ),
            ),
          ),
        ],
        const SizedBox(height: Dimens.spacing24),
        Semantics(
          identifier: 'household-log',
          child: FilledButton.icon(
            onPressed: _logging ? null : _logHousehold,
            icon: _logging
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.done_all_rounded),
            label: Text(s.householdLogAction),
          ),
        ),
        TextButton(
          onPressed: () => setState(() => _reviewing = false),
          child: Text(s.householdBackToWeighing),
        ),
      ],
    );
  }

  HouseholdServingSession get _session => HouseholdServingSession(
    id: _sessionId,
    meal: _arguments.meal,
    mealType: _arguments.mealType,
    dateTime: _arguments.dateTime,
    batchWeightGrams: _arguments.batchWeightGrams,
    servings: [
      for (final member in _members)
        if (_grams(member) case final grams?)
          HouseholdServing(
            profile: member,
            grams: grams,
            source: _sources[member.id] ?? HouseholdQuantitySource.manual,
          ),
    ],
    status: _members.every(_hasQuantity)
        ? HouseholdServingSessionStatus.ready
        : HouseholdServingSessionStatus.draft,
  );

  void _useScaleValue(ProfileEntity profile, String value) {
    setState(() {
      _controllers[profile.id]!.text = value;
      _sources[profile.id] = HouseholdQuantitySource.scale;
    });
  }

  void _advance() => setState(() {
    if (_members.every(_hasQuantity)) {
      if (_currentIndex < _members.length - 1) {
        _currentIndex++;
      } else {
        _reviewing = true;
      }
      return;
    }
    // Jump to the next unweighed member (wrapping around if the user weighed
    // someone out of order) so the button never dead-ends silently.
    for (var offset = 1; offset <= _members.length; offset++) {
      final candidate = (_currentIndex + offset) % _members.length;
      if (!_hasQuantity(_members[candidate])) {
        _currentIndex = candidate;
        return;
      }
    }
  });

  void _removeMember(ProfileEntity profile) => setState(() {
    final index = _members.indexOf(profile);
    _members.remove(profile);
    _controllers.remove(profile.id)?.dispose();
    _sources.remove(profile.id);
    if (_currentIndex >= _members.length) _currentIndex = _members.length - 1;
    if (index < _currentIndex) _currentIndex--;
  });

  Future<void> _addMember() async {
    final available = _allProfiles.where((p) => !_members.contains(p)).toList();
    final picked = await showModalBottomSheet<ProfileEntity>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final profile in available)
              ListTile(
                title: Text(_displayName(context, profile)),
                onTap: () => Navigator.of(context).pop(profile),
              ),
          ],
        ),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _members.add(picked);
      _controllers[picked.id] = TextEditingController();
      _currentIndex = _members.length - 1;
    });
  }

  Future<void> _logHousehold() async {
    setState(() => _logging = true);
    final session = _session;
    final result = await locator<SendIntakeToProfilesUsecase>()
        .sendIntakesToProfiles([
          for (final serving in session.servings)
            ProfileIntakeTarget(
              profile: serving.profile,
              intake: IntakeEntity(
                id: 'household:${session.id}:${serving.profile.id}',
                unit: 'UnitDropdownItem.g',
                amount: serving.grams,
                type: session.mealType,
                meal: session.meal,
                dateTime: session.dateTime,
              ),
            ),
        ]);
    if (!mounted) return;
    setState(() => _logging = false);
    if (result.allSucceeded) {
      if (locator.isRegistered<FridgeBatchStore>()) {
        final fridgeStore = locator<FridgeBatchStore>();
        if (_arguments.fridgeBatchId != null) {
          await fridgeStore.consumeGrams(
            _arguments.fridgeBatchId!,
            session.totalPortionedGrams,
          );
        } else if (_saveLeftoversToFridge &&
            session.remainingGrams != null &&
            session.remainingGrams! > 5) {
          await fridgeStore.saveBatch(
            meal: session.meal,
            remainingGrams: session.remainingGrams!,
            initialGrams: session.batchWeightGrams,
          );
        }
      }
      if (!mounted) return;
      locator<HomeBloc>().add(const LoadItemsEvent());
      locator<DiaryBloc>().add(const LoadDiaryYearEvent());
      locator<CalendarDayBloc>().add(const RefreshCalendarDayEvent());
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(S.of(context).householdLoggedSuccess)),
      );
      Navigator.of(
        context,
      ).popUntil(namedRouteOrFirst(NavigationOptions.mainRoute));
      return;
    }
    final failedNames = result.failed
        .map((r) => _displayName(context, r.target.profile))
        .join(', ');
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(S.of(context).householdPartialFailure(failedNames)),
        action: SnackBarAction(
          label: S.of(context).retryLabel,
          onPressed: _logHousehold,
        ),
      ),
    );
  }

  double? _grams(ProfileEntity profile) {
    final value = double.tryParse(
      _controllers[profile.id]?.text.replaceAll(',', '.') ?? '',
    );
    return value != null && value > 0 ? value : null;
  }

  bool _hasQuantity(ProfileEntity profile) => _grams(profile) != null;

  String _quantityLabel(BuildContext context, ProfileEntity profile) {
    final grams = _grams(profile);
    return grams == null
        ? S.of(context).householdNotWeighed
        : '${grams.toStringAsFixed(1)} g ✓';
  }

  String _displayName(BuildContext context, ProfileEntity profile) =>
      profile.name.isEmpty ? S.of(context).defaultProfileName : profile.name;

  String _mealTypeLabel(BuildContext context, IntakeTypeEntity type) =>
      switch (type) {
        IntakeTypeEntity.breakfast => S.of(context).breakfastLabel,
        IntakeTypeEntity.lunch => S.of(context).lunchLabel,
        IntakeTypeEntity.dinner => S.of(context).dinnerLabel,
        IntakeTypeEntity.snack => S.of(context).snackLabel,
      };
}
