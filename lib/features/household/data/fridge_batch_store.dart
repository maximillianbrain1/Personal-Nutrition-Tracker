import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/household/domain/entity/fridge_batch_entity.dart';

/// Shared household inventory of cooked batches / leftovers stored in the
/// encrypted global `HouseholdDraftBox` under `@fridgeBatches`.
class FridgeBatchStore extends ChangeNotifier {
  static const boxKey = '@fridgeBatches';
  final _log = Logger('FridgeBatchStore');
  final HiveDBProvider _db;

  FridgeBatchStore(this._db);

  List<FridgeBatchEntity> get batches {
    try {
      final raw = _db.householdDraftBox.get(boxKey);
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw) as List<dynamic>;
      final items = <FridgeBatchEntity>[];
      for (final entry in decoded) {
        try {
          items.add(
            FridgeBatchEntity.fromJson(Map<String, dynamic>.from(entry as Map)),
          );
        } on Object catch (error, stackTrace) {
          _log.warning('Skipping malformed fridge batch', error, stackTrace);
        }
      }
      items.sort((a, b) => b.savedAt.compareTo(a.savedAt));
      return List.unmodifiable(items);
    } on Object catch (error, stackTrace) {
      _log.warning('Failed to read fridge batches', error, stackTrace);
      return const [];
    }
  }

  Future<FridgeBatchEntity> saveBatch({
    required MealEntity meal,
    required double remainingGrams,
    double? initialGrams,
    String? id,
  }) async {
    if (!remainingGrams.isFinite || remainingGrams <= 0) {
      throw const FormatException('Remaining grams must be positive');
    }
    final current = List<FridgeBatchEntity>.of(batches);
    final roundedRemaining = double.parse(remainingGrams.toStringAsFixed(1));
    final roundedInitial = double.parse(
      (initialGrams ?? remainingGrams).toStringAsFixed(1),
    );
    final batch = FridgeBatchEntity(
      id: id ?? 'fridge-${DateTime.now().microsecondsSinceEpoch}',
      name: (meal.name ?? 'Cooked batch').trim(),
      meal: meal,
      initialGrams: roundedInitial < roundedRemaining
          ? roundedRemaining
          : roundedInitial,
      remainingGrams: roundedRemaining,
      savedAt: DateTime.now(),
    );
    final existingIdx = current.indexWhere((b) => b.id == batch.id);
    if (existingIdx >= 0) {
      current[existingIdx] = batch;
    } else {
      current.insert(0, batch);
    }
    await _write(current);
    return batch;
  }

  Future<void> consumeGrams(String batchId, double consumedGrams) async {
    if (!consumedGrams.isFinite || consumedGrams <= 0) return;
    final current = List<FridgeBatchEntity>.of(batches);
    final idx = current.indexWhere((b) => b.id == batchId);
    if (idx < 0) return;
    final nextRemaining = double.parse(
      (current[idx].remainingGrams - consumedGrams).toStringAsFixed(1),
    );
    if (nextRemaining <= 1.0) {
      current.removeAt(idx);
    } else {
      current[idx] = current[idx].copyWith(remainingGrams: nextRemaining);
    }
    await _write(current);
  }

  Future<void> removeBatch(String batchId) async {
    final next = batches.where((b) => b.id != batchId).toList();
    await _write(next);
  }

  Future<void> _write(List<FridgeBatchEntity> items) async {
    await _db.householdDraftBox.put(
      boxKey,
      jsonEncode(items.map((e) => e.toJson()).toList()),
    );
    notifyListeners();
  }
}
