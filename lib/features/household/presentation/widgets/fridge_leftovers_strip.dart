import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/app_card.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/id_generator.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/meal_type_suggester.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/household/data/fridge_batch_store.dart';
import 'package:opennutritracker/features/household/domain/entity/fridge_batch_entity.dart';
import 'package:opennutritracker/features/household/domain/household_nutrition.dart';
import 'package:opennutritracker/features/household/presentation/household_serving_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

class FridgeLeftoversStrip extends StatelessWidget {
  final DateTime? day;
  const FridgeLeftoversStrip({super.key, this.day});

  @override
  Widget build(BuildContext context) {
    if (!locator.isRegistered<FridgeBatchStore>()) {
      return const SizedBox.shrink();
    }
    final store = locator<FridgeBatchStore>();
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final items = store.batches;
        if (items.isEmpty) return const SizedBox.shrink();
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final palette = isDark ? AppPalette.dark : AppPalette.light;
        return Padding(
          padding: const EdgeInsets.fromLTRB(
            Dimens.spacing16,
            Dimens.spacing8,
            Dimens.spacing16,
            Dimens.spacing8,
          ),
          child: Semantics(
            identifier: 'fridge-leftovers-strip',
            child: AppCard(
              padding: const EdgeInsets.all(Dimens.spacing12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.kitchen_rounded,
                        size: 18,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      const SizedBox(width: Dimens.spacing8),
                      Expanded(
                        child: Text(
                          'In the Fridge (${items.length})',
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: Dimens.spacing8),
                  for (final batch in items.take(3))
                    Padding(
                      padding: const EdgeInsets.only(bottom: Dimens.spacing4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  batch.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.bodyMedium
                                      ?.copyWith(fontWeight: FontWeight.w600),
                                ),
                                Text(
                                  '${batch.remainingGrams.toStringAsFixed(0)} g left · ${_ageLabel(batch.savedAt)}',
                                  style: Theme.of(context).textTheme.bodySmall
                                      ?.copyWith(color: palette.textMuted),
                                ),
                              ],
                            ),
                          ),
                          Semantics(
                            identifier: 'fridge-log-${batch.id}',
                            child: TextButton(
                              onPressed: () =>
                                  _showQuickLogDialog(context, store, batch),
                              child: const Text('Log'),
                            ),
                          ),
                          Semantics(
                            identifier: 'fridge-serve-${batch.id}',
                            child: TextButton(
                              onPressed: () {
                                Navigator.of(context).pushNamed(
                                  NavigationOptions.householdServingRoute,
                                  arguments: HouseholdServingArguments(
                                    meal: batch.meal,
                                    mealType: MealTypeSuggester.suggestFromTime(
                                      DateTime.now(),
                                    ),
                                    dateTime: day ?? DateTime.now(),
                                    batchWeightGrams: batch.remainingGrams,
                                    fridgeBatchId: batch.id,
                                  ),
                                );
                              },
                              child: const Text('Serve'),
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            icon: Icon(
                              Icons.close_rounded,
                              size: 18,
                              color: palette.textMuted,
                            ),
                            tooltip: 'Finish batch',
                            onPressed: () => store.removeBatch(batch.id),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  static String _ageLabel(DateTime savedAt) {
    final days = DateTime.now().difference(savedAt).inDays;
    if (days <= 0) return 'Cooked today';
    if (days == 1) return '1 day ago';
    return '$days days ago';
  }

  Future<void> _showQuickLogDialog(
    BuildContext context,
    FridgeBatchStore store,
    FridgeBatchEntity batch,
  ) async {
    final gramsCtrl = TextEditingController(
      text: batch.remainingGrams <= 350
          ? batch.remainingGrams.toStringAsFixed(0)
          : '250',
    );
    var mealType = MealTypeSuggester.suggestFromTime(DateTime.now());
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          final grams =
              double.tryParse(gramsCtrl.text.replaceAll(',', '.')) ?? 0;
          final proj = HouseholdNutrition.forGrams(
            batch.meal.nutriments,
            grams > 0 ? grams : 0,
          );
          return AlertDialog(
            title: Text(
              batch.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${batch.remainingGrams.toStringAsFixed(0)} g available in fridge',
                ),
                const SizedBox(height: Dimens.spacing12),
                TextField(
                  controller: gramsCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(
                      RegExp(r'^\d+([.,]\d{0,1})?$'),
                    ),
                  ],
                  decoration: InputDecoration(
                    labelText: S.of(dialogContext).quantityLabel,
                    suffixText: 'g',
                    border: const OutlineInputBorder(),
                  ),
                  onChanged: (_) => setDialogState(() {}),
                ),
                const SizedBox(height: Dimens.spacing8),
                Wrap(
                  spacing: Dimens.spacing8,
                  children: [
                    ActionChip(
                      label: const Text('Half'),
                      onPressed: () {
                        gramsCtrl.text = (batch.remainingGrams / 2)
                            .toStringAsFixed(0);
                        setDialogState(() {});
                      },
                    ),
                    ActionChip(
                      label: const Text('Finish all'),
                      onPressed: () {
                        gramsCtrl.text = batch.remainingGrams.toStringAsFixed(
                          1,
                        );
                        setDialogState(() {});
                      },
                    ),
                  ],
                ),
                const SizedBox(height: Dimens.spacing12),
                DropdownButtonFormField<IntakeTypeEntity>(
                  initialValue: mealType,
                  items: [
                    DropdownMenuItem(
                      value: IntakeTypeEntity.breakfast,
                      child: Text(S.of(dialogContext).breakfastLabel),
                    ),
                    DropdownMenuItem(
                      value: IntakeTypeEntity.lunch,
                      child: Text(S.of(dialogContext).lunchLabel),
                    ),
                    DropdownMenuItem(
                      value: IntakeTypeEntity.dinner,
                      child: Text(S.of(dialogContext).dinnerLabel),
                    ),
                    DropdownMenuItem(
                      value: IntakeTypeEntity.snack,
                      child: Text(S.of(dialogContext).snackLabel),
                    ),
                  ],
                  onChanged: (v) {
                    if (v != null) setDialogState(() => mealType = v);
                  },
                ),
                const SizedBox(height: Dimens.spacing12),
                Text(
                  '${proj.energyKcal?.round() ?? 0} kcal · '
                  '${S.of(dialogContext).mealProteinLabel}: '
                  '${proj.proteins?.toStringAsFixed(1) ?? '0'} g',
                  style: Theme.of(
                    dialogContext,
                  ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: Text(S.of(dialogContext).dialogCancelLabel),
              ),
              FilledButton(
                onPressed: grams <= 0
                    ? null
                    : () async {
                        await _logFromFridge(
                          batch: batch,
                          grams: grams,
                          mealType: mealType,
                          targetDay: day ?? DateTime.now(),
                        );
                        await store.consumeGrams(batch.id, grams);
                        if (dialogContext.mounted) {
                          Navigator.of(dialogContext).pop();
                        }
                      },
                child: Text(S.of(dialogContext).addLabel),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _logFromFridge({
    required FridgeBatchEntity batch,
    required double grams,
    required IntakeTypeEntity mealType,
    required DateTime targetDay,
  }) async {
    if (!locator.isRegistered<AddIntakeUsecase>()) return;
    final intake = IntakeEntity(
      id: IdGenerator.getUniqueID(),
      unit: 'UnitDropdownItem.g',
      amount: grams,
      type: mealType,
      meal: batch.meal,
      dateTime: targetDay,
    );
    await locator<AddIntakeUsecase>().addIntake(intake);
    final addTrackedDay = locator<AddTrackedDayUsecase>();
    if (!await addTrackedDay.hasTrackedDay(targetDay)) {
      final kcalGoal = await locator<GetKcalGoalUsecase>().getKcalGoal();
      final macroGoal = locator<GetMacroGoalUsecase>();
      await addTrackedDay.addNewTrackedDay(
        targetDay,
        kcalGoal,
        await macroGoal.getCarbsGoal(kcalGoal),
        await macroGoal.getFatsGoal(kcalGoal),
        await macroGoal.getProteinsGoal(kcalGoal),
      );
    }
    await addTrackedDay.addDayCaloriesTracked(targetDay, intake.totalKcal);
    await addTrackedDay.addDayMacrosTracked(
      targetDay,
      carbsTracked: intake.totalCarbsGram,
      fatTracked: intake.totalFatsGram,
      proteinTracked: intake.totalProteinsGram,
    );
    if (locator.isRegistered<HomeBloc>()) {
      locator<HomeBloc>().add(const LoadItemsEvent());
    }
    if (locator.isRegistered<DiaryBloc>()) {
      locator<DiaryBloc>().add(const LoadDiaryYearEvent());
    }
    if (locator.isRegistered<CalendarDayBloc>()) {
      locator<CalendarDayBloc>().add(const RefreshCalendarDayEvent());
    }
  }
}
