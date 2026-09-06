import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/utils/id_generator.dart';

class CopyIntakesResult {
  final DateTime destinationDay;
  final List<IntakeEntity> intakes;

  const CopyIntakesResult({
    required this.destinationDay,
    required this.intakes,
  });

  bool get isEmpty => intakes.isEmpty;
}

/// Copies diary entries without ever mutating or reusing their stored ids.
///
/// The use case owns both the intake writes and the denormalized tracked-day
/// update so a caller cannot accidentally produce visible entries with stale
/// totals. Writes are deliberately sequential: Hive's tracked-day operations
/// are read-modify-write and overlapping updates can lose increments.
class CopyIntakesUsecase {
  final IntakeRepository _intakeRepository;
  final TrackedDayRepository _trackedDayRepository;
  final GetKcalGoalUsecase _getKcalGoalUsecase;
  final GetMacroGoalUsecase _getMacroGoalUsecase;
  final GetConfigUsecase _getConfigUsecase;

  CopyIntakesUsecase(
    this._intakeRepository,
    this._trackedDayRepository,
    this._getKcalGoalUsecase,
    this._getMacroGoalUsecase,
    this._getConfigUsecase,
  );

  Future<bool> destinationHasIntakes(
    DateTime destinationDay, {
    Set<IntakeTypeEntity>? types,
  }) async {
    final config = await _getConfigUsecase.getConfig();
    for (final type in types ?? IntakeTypeEntity.values.toSet()) {
      final existing = await _intakeRepository.getIntakeByDateAndType(
        type,
        destinationDay,
        dayStartOffsetHours: config.dayStartOffsetHours,
        dayStartOffsetMinutes: config.dayStartOffsetMinutes,
      );
      if (existing.isNotEmpty) return true;
    }
    return false;
  }

  Future<CopyIntakesResult> copyDay({
    required DateTime sourceDay,
    required DateTime destinationDay,
    Set<IntakeTypeEntity>? types,
  }) async {
    final config = await _getConfigUsecase.getConfig();
    final selectedTypes = types ?? IntakeTypeEntity.values.toSet();
    final source = <IntakeEntity>[];
    for (final type in IntakeTypeEntity.values) {
      if (!selectedTypes.contains(type)) continue;
      source.addAll(
        await _intakeRepository.getIntakeByDateAndType(
          type,
          sourceDay,
          dayStartOffsetHours: config.dayStartOffsetHours,
          dayStartOffsetMinutes: config.dayStartOffsetMinutes,
        ),
      );
    }
    return _copy(
      source: source,
      sourceDay: sourceDay,
      destinationDay: destinationDay,
      dayStartOffsetMinutes: config.dayStartOffsetTotalMinutes,
    );
  }

  Future<CopyIntakesResult> copyMeal({
    required List<IntakeEntity> source,
    required DateTime sourceDay,
    required DateTime destinationDay,
    IntakeTypeEntity? destinationType,
  }) async {
    final config = await _getConfigUsecase.getConfig();
    return _copy(
      source: source,
      sourceDay: sourceDay,
      destinationDay: destinationDay,
      destinationType: destinationType,
      dayStartOffsetMinutes: config.dayStartOffsetTotalMinutes,
    );
  }

  Future<CopyIntakesResult> _copy({
    required List<IntakeEntity> source,
    required DateTime sourceDay,
    required DateTime destinationDay,
    required int dayStartOffsetMinutes,
    IntakeTypeEntity? destinationType,
  }) async {
    if (source.isEmpty) {
      return CopyIntakesResult(
        destinationDay: destinationDay,
        intakes: const [],
      );
    }

    await _ensureTrackedDay(destinationDay);
    final copies = source
        .map(
          (intake) => IntakeEntity(
            id: IdGenerator.getUniqueID(),
            unit: intake.unit,
            amount: intake.amount,
            type: destinationType ?? intake.type,
            meal: intake.meal,
            dateTime: remapTimestamp(
              sourceTimestamp: intake.dateTime,
              sourceDay: sourceDay,
              destinationDay: destinationDay,
              dayStartOffsetMinutes: dayStartOffsetMinutes,
            ),
          ),
        )
        .toList(growable: false);

    final written = <IntakeEntity>[];
    try {
      for (final copy in copies) {
        await _intakeRepository.addIntake(copy);
        written.add(copy);
      }
      await _addTrackedTotals(destinationDay, copies);
    } catch (_) {
      for (final copy in written.reversed) {
        await _intakeRepository.deleteIntake(copy);
      }
      rethrow;
    }
    return CopyIntakesResult(destinationDay: destinationDay, intakes: copies);
  }

  Future<void> undo(CopyIntakesResult result) async {
    for (final intake in result.intakes.reversed) {
      await _intakeRepository.deleteIntake(intake);
    }
    await _removeTrackedTotals(result.destinationDay, result.intakes);
  }

  Future<void> _ensureTrackedDay(DateTime day) async {
    if (await _trackedDayRepository.hasTrackedDay(day)) return;
    final kcal = await _getKcalGoalUsecase.getKcalGoal();
    await _trackedDayRepository.addNewTrackedDay(
      day,
      kcal,
      await _getMacroGoalUsecase.getCarbsGoal(kcal),
      await _getMacroGoalUsecase.getFatsGoal(kcal),
      await _getMacroGoalUsecase.getProteinsGoal(kcal),
    );
  }

  Future<void> _addTrackedTotals(
    DateTime day,
    List<IntakeEntity> intakes,
  ) async {
    await _trackedDayRepository.addDayTrackedCalories(
      day,
      intakes.fold<double>(0, (sum, intake) => sum + intake.totalKcal),
    );
    await _trackedDayRepository.addDayMacrosTracked(
      day,
      carbsTracked: intakes.fold<double>(
        0,
        (sum, intake) => sum + intake.totalCarbsGram,
      ),
      fatTracked: intakes.fold<double>(
        0,
        (sum, intake) => sum + intake.totalFatsGram,
      ),
      proteinTracked: intakes.fold<double>(
        0,
        (sum, intake) => sum + intake.totalProteinsGram,
      ),
    );
  }

  Future<void> _removeTrackedTotals(
    DateTime day,
    List<IntakeEntity> intakes,
  ) async {
    await _trackedDayRepository.removeDayTrackedCalories(
      day,
      intakes.fold<double>(0, (sum, intake) => sum + intake.totalKcal),
    );
    await _trackedDayRepository.removeDayMacrosTracked(
      day,
      carbsTracked: intakes.fold<double>(
        0,
        (sum, intake) => sum + intake.totalCarbsGram,
      ),
      fatTracked: intakes.fold<double>(
        0,
        (sum, intake) => sum + intake.totalFatsGram,
      ),
      proteinTracked: intakes.fold<double>(
        0,
        (sum, intake) => sum + intake.totalProteinsGram,
      ),
    );
  }

  /// Moves an intake to another logical day while retaining its position
  /// within that day. This preserves breakfast ordering and keeps entries
  /// logged after midnight but before a configured boundary in the intended
  /// diary day. A midnight diary label remains a label on the target day.
  static DateTime remapTimestamp({
    required DateTime sourceTimestamp,
    required DateTime sourceDay,
    required DateTime destinationDay,
    required int dayStartOffsetMinutes,
  }) {
    final targetLabel = DateTime(
      destinationDay.year,
      destinationDay.month,
      destinationDay.day,
    );
    if (sourceTimestamp.hour == 0 &&
        sourceTimestamp.minute == 0 &&
        sourceTimestamp.second == 0 &&
        sourceTimestamp.millisecond == 0 &&
        sourceTimestamp.microsecond == 0) {
      return targetLabel;
    }
    final sourceStart = DateTime(
      sourceDay.year,
      sourceDay.month,
      sourceDay.day,
    ).add(Duration(minutes: dayStartOffsetMinutes));
    final targetStart = targetLabel.add(
      Duration(minutes: dayStartOffsetMinutes),
    );
    return targetStart.add(sourceTimestamp.difference(sourceStart));
  }
}
