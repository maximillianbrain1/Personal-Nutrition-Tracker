import 'package:collection/collection.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_type_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';

class IntakeDataSource {
  final log = Logger('IntakeDataSource');
  final HiveDBProvider _db;

  IntakeDataSource(this._db);

  Box<IntakeDBO> get _intakeBox => _db.intakeBox;

  Future<void> addIntake(IntakeDBO intakeDBO) async {
    log.fine('Adding new intake item to db');
    await _intakeBox.add(intakeDBO);
  }

  Future<void> addAllIntakes(List<IntakeDBO> intakeDBOList) async {
    log.fine('Adding new intake items to db');
    await _intakeBox.addAll(intakeDBOList);
  }

  Future<void> deleteIntakeFromId(String intakeId) async {
    log.fine('Deleting intake item from db');
    final toDelete =
        _intakeBox.values.where((dbo) => dbo.id == intakeId).toList();
    for (final element in toDelete) {
      await element.delete();
    }
  }

  Future<IntakeDBO?> updateIntake(
    String intakeId,
    Map<String, dynamic> fields,
  ) async {
    log.fine(
      'Updating intake $intakeId with fields ${fields.toString()} in db',
    );
    var intakeObject = _intakeBox.values.indexed
        .where((indexedDbo) => indexedDbo.$2.id == intakeId)
        .firstOrNull;
    if (intakeObject == null) {
      log.fine('Cannot update intake $intakeId as it is non existent');
      return null;
    }
    intakeObject.$2.amount = fields['amount'] ?? intakeObject.$2.amount;
    await _intakeBox.putAt(intakeObject.$1, intakeObject.$2);
    return _intakeBox.getAt(intakeObject.$1);
  }

  Future<IntakeDBO?> getIntakeById(String intakeId) async {
    return _intakeBox.values.firstWhereOrNull(
      (intake) => intake.id == intakeId,
    );
  }

  Future<List<IntakeDBO>> getAllIntakes() async {
    return _intakeBox.values.toList();
  }

  /// Filters while iterating Hive so analytics materializes only the current
  /// and comparison windows, rather than copying years of unrelated diary
  /// records into memory. Hive has no secondary date index.
  Future<List<IntakeDBO>> getIntakesByLogicalDayRange(
    DateTime start,
    DateTime end, {
    required int dayStartOffsetMinutes,
  }) async {
    final startDay = DateTime(start.year, start.month, start.day);
    final endDay = DateTime(end.year, end.month, end.day);
    return _intakeBox.values.where((intake) {
      final timestamp = intake.dateTime;
      final isDayLabel = timestamp.hour == 0 &&
          timestamp.minute == 0 &&
          timestamp.second == 0 &&
          timestamp.millisecond == 0 &&
          timestamp.microsecond == 0;
      final day = isDayLabel
          ? DateTime(timestamp.year, timestamp.month, timestamp.day)
          : DayBoundaryCalc.logicalDayOfMinutes(
              timestamp,
              dayStartOffsetMinutes,
            );
      return !day.isBefore(startDay) && !day.isAfter(endDay);
    }).toList(growable: false);
  }

  /// Intakes of [intakeType] filed under the calendar day [day].
  ///
  /// [day] is a day label — the date the user is looking at — not a
  /// moment in time. #139: when a non-zero day-start offset is
  /// configured, an entry logged before that time rolls into the
  /// previous day; the label itself must stay put (#586). The follow-up
  /// to #139 adds a minutes companion, which composes additively into a
  /// single total-minutes value here. A zero total offset reduces to the
  /// original wall-clock-day behaviour.
  Future<List<IntakeDBO>> getAllIntakesByDate(
    IntakeTypeDBO intakeType,
    DateTime day, {
    int dayStartOffsetHours = 0,
    int dayStartOffsetMinutes = 0,
  }) async {
    final totalMinutes = DayBoundaryCalc.totalMinutesOf(
      dayStartOffsetHours,
      dayStartOffsetMinutes,
    );
    return _intakeBox.values
        .where(
          (intake) =>
              DayBoundaryCalc.isMomentInLogicalDayMinutes(
                day,
                intake.dateTime,
                totalMinutes,
              ) &&
              intake.type == intakeType,
        )
        .toList();
  }

  Future<List<IntakeDBO>> getRecentlyAddedIntake({int number = 100000}) async {
    final intakeList = _intakeBox.values.toList();

    //  sort list by date (newest first) and filter unique intake
    intakeList.sort((a, b) => (-1) * a.dateTime.compareTo(b.dateTime));

    final filterCodes = <String>{};
    final uniqueIntake = intakeList
        .where(
          (intake) =>
              filterCodes.add(intake.meal.code ?? intake.meal.name ?? ""),
        )
        .toList();

    // Surface custom meals before remote-sourced results.
    final custom = uniqueIntake.where((i) => i.meal.source == MealSourceDBO.custom).toList();
    final others = uniqueIntake.where((i) => i.meal.source != MealSourceDBO.custom).toList();
    return [...custom, ...others].take(number).toList();
  }

  /// A bounded newest-first window for local recommendation aggregation.
  ///
  /// Hive does not provide a date index. Reading backwards with `getAt`
  /// avoids materialising the user's entire diary whenever Add Food opens;
  /// copied/imported records are sorted inside the bounded window afterward.
  Future<List<IntakeDBO>> getRecommendationHistory({int number = 750}) async {
    final result = <IntakeDBO>[];
    for (var index = _intakeBox.length - 1;
        index >= 0 && result.length < number;
        index--) {
      final intake = _intakeBox.getAt(index);
      if (intake != null) result.add(intake);
    }
    result.sort((a, b) => b.dateTime.compareTo(a.dateTime));
    return result;
  }

  Future<List<IntakeDBO>> getCustomMealIntakes() async {
    return _intakeBox.values.where((dbo) => dbo.meal.source == MealSourceDBO.custom).toList();
  }

  /// Replace the denormalised [MealDBO] snapshot on every intake whose
  /// `(meal.code ?? meal.name)` matches [fromMealKey] *and* whose meal source
  /// is custom. Used by the custom-meal merge flow: callers compute the
  /// kcal/macro deltas before invoking this and apply them to TrackedDay
  /// totals separately.
  ///
  /// Returns the list of `(oldIntake, newIntake)` pairs that were rewritten,
  /// so the caller can recompute totals from the diff.
  Future<List<(IntakeDBO, IntakeDBO)>> remapCustomMealOnIntakes({
    required String fromMealKey,
    required MealDBO toMeal,
  }) async {
    final rewrites = <(IntakeDBO, IntakeDBO)>[];
    final entries = _intakeBox.toMap().entries.toList();
    for (final entry in entries) {
      final dbo = entry.value;
      if (dbo.meal.source != MealSourceDBO.custom) continue;
      final key = dbo.meal.code ?? dbo.meal.name;
      if (key != fromMealKey) continue;
      final updated = IntakeDBO(
        id: dbo.id,
        unit: dbo.unit,
        amount: dbo.amount,
        type: dbo.type,
        meal: toMeal,
        dateTime: dbo.dateTime,
      );
      await _intakeBox.put(entry.key, updated);
      rewrites.add((dbo, updated));
    }
    return rewrites;
  }
}
