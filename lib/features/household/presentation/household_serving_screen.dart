import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter/services.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/send_intake_to_profiles_usecase.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/navigation_predicates.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/household/domain/entity/household_serving_session.dart';
import 'package:opennutritracker/features/household/domain/household_nutrition.dart';
import 'package:opennutritracker/features/smart_scale/domain/entity/scale_reading.dart';
import 'package:opennutritracker/features/smart_scale/domain/repository/scale_repository.dart';
import 'package:opennutritracker/features/smart_scale/domain/scale_quantity_policy.dart';
import 'package:opennutritracker/features/smart_scale/presentation/bloc/smart_scale_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';

class HouseholdServingArguments {
  final MealEntity meal;
  final IntakeTypeEntity mealType;
  final DateTime dateTime;
  final double? batchWeightGrams;

  const HouseholdServingArguments({
    required this.meal,
    required this.mealType,
    required this.dateTime,
    this.batchWeightGrams,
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

  @override
  void initState() {
    super.initState();
    _allProfiles = locator<GetProfilesUsecase>().getProfiles();
    _members = _allProfiles.where((p) => p.isHouseholdMember).toList();
    _sessionId = DateTime.now().microsecondsSinceEpoch.toString();
    for (final profile in _members) {
      _controllers[profile.id] = TextEditingController();
    }
    if (locator.isRegistered<SmartScaleBloc>()) {
      _scaleRepository = locator<ScaleRepository>();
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
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    final repository = _scaleRepository;
    final bloc = _scaleBloc;
    if (repository != null) unawaited(repository.disconnect());
    if (bloc != null) unawaited(bloc.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bloc = _scaleBloc;
    if (bloc == null) return _buildScaffold(context, null);
    return BlocProvider.value(
      value: bloc,
      child: BlocBuilder<SmartScaleBloc, SmartScaleState>(
        builder: (context, state) => _buildScaffold(context, state),
      ),
    );
  }

  Widget _buildScaffold(BuildContext context, SmartScaleState? scaleState) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          s.householdServingTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: _members.isEmpty
          ? _emptyState(context)
          : _reviewing
          ? _review(context)
          : _weighing(context, scaleState),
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
        ],
      ),
    ),
  );

  Widget _weighing(BuildContext context, SmartScaleState? scaleState) {
    final s = S.of(context);
    final current = _members[_currentIndex.clamp(0, _members.length - 1)];
    final reading = scaleState?.reading;
    final usableScaleValue = reading == null
        ? null
        : mealQuantityFromScale(reading);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          _arguments.meal.name ?? '',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        if (_arguments.batchWeightGrams != null)
          Text(
            s.householdBatchWeight(
              _arguments.batchWeightGrams!.toStringAsFixed(1),
            ),
          ),
        const SizedBox(height: 20),
        Text(
          s.householdServeMember(_displayName(context, current)),
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 12),
        _scaleCard(context, scaleState),
        if (usableScaleValue != null) ...[
          const SizedBox(height: 12),
          Semantics(
            identifier: 'household-use-scale-reading',
            child: FilledButton.icon(
              onPressed: () => _useScaleReading(current, reading!),
              icon: const Icon(Icons.scale_rounded),
              label: Text(s.householdUseWeight(usableScaleValue)),
            ),
          ),
        ],
        const SizedBox(height: 20),
        Text(s.householdManualEntry),
        const SizedBox(height: 8),
        _quantityField(current),
        const SizedBox(height: 24),
        Semantics(
          identifier: 'household-next-member',
          child: FilledButton(
            onPressed: _hasQuantity(current) ? _advance : null,
            child: Text(
              _currentIndex == _members.length - 1
                  ? s.householdReviewAction
                  : s.householdNextMember,
            ),
          ),
        ),
        const SizedBox(height: 24),
        Text(
          s.householdMembersLabel,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        for (var i = 0; i < _members.length; i++)
          ListTile(
            leading: CircleAvatar(child: Text('${i + 1}')),
            title: Text(_displayName(context, _members[i])),
            subtitle: Text(_quantityLabel(context, _members[i])),
            trailing: IconButton(
              tooltip: s.dialogDeleteLabel,
              onPressed: _members.length == 1
                  ? null
                  : () => _removeMember(_members[i]),
              icon: const Icon(Icons.close_rounded),
            ),
            onTap: () => setState(() => _currentIndex = i),
          ),
        if (_allProfiles.any((p) => !_members.contains(p)))
          Semantics(
            identifier: 'household-add-member',
            child: TextButton.icon(
              onPressed: _addMember,
              icon: const Icon(Icons.person_add_alt_1_rounded),
              label: Text(s.householdAddMember),
            ),
          ),
      ],
    );
  }

  Widget _scaleCard(BuildContext context, SmartScaleState? state) {
    final s = S.of(context);
    final connected = state?.status == ScaleConnectionStatus.connected;
    final reading = state?.reading;
    String value = s.smartScaleWaiting;
    if (reading != null) {
      value = reading.unit == ScaleUnit.grams
          ? s.smartScaleReading(reading.value.toStringAsFixed(1))
          : s.smartScaleUseGrams;
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Row(
              children: [
                Icon(
                  Icons.scale_rounded,
                  color: connected
                      ? Theme.of(context).colorScheme.primary
                      : null,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    connected
                        ? s.smartScaleConnected
                        : s.smartScaleDisconnected,
                  ),
                ),
                if (reading?.stable == true)
                  const Icon(Icons.check_circle_rounded, color: Colors.green),
              ],
            ),
            const SizedBox(height: 12),
            Text(value, style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 8),
            Text(s.householdTareHint, textAlign: TextAlign.center),
          ],
        ),
      ),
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

  Widget _review(BuildContext context) {
    final s = S.of(context);
    final session = _session;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          _arguments.meal.name ?? '',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        Text(_mealTypeLabel(context, _arguments.mealType)),
        const SizedBox(height: 20),
        for (var i = 0; i < session.servings.length; i++)
          Card(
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
        const SizedBox(height: 12),
        Text(
          s.householdTotalPortioned(
            session.totalPortionedGrams.toStringAsFixed(1),
          ),
        ),
        if (session.remainingGrams != null)
          Text(
            s.householdRemaining(session.remainingGrams!.toStringAsFixed(1)),
            style: TextStyle(
              color: session.remainingGrams! < 0
                  ? Theme.of(context).colorScheme.error
                  : null,
            ),
          ),
        const SizedBox(height: 24),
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

  void _useScaleReading(ProfileEntity profile, ScaleReading reading) {
    final value = mealQuantityFromScale(reading);
    if (value == null) return;
    setState(() {
      _controllers[profile.id]!.text = value;
      _sources[profile.id] = HouseholdQuantitySource.scale;
    });
  }

  void _advance() => setState(() {
    if (_currentIndex < _members.length - 1) {
      _currentIndex++;
    } else if (_members.every(_hasQuantity)) {
      _reviewing = true;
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
