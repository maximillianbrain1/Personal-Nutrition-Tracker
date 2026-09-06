import 'dart:math' as math;

import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/food_suggestion_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';

String mealHistoryKey(MealEntity meal) {
  String normalize(String? value) =>
      (value ?? '').trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  final code = normalize(meal.code);
  if (code.isNotEmpty) return '${meal.source.name}:$code';
  return '${meal.source.name}:${normalize(meal.name)}|${normalize(meal.brands)}';
}

/// Pure, deterministic ranking over a bounded, newest-first history window.
class FoodHistoryRecommender {
  static const maxSuggested = 6;
  static const maxRecent = 8;
  static const maxFavorites = 8;

  const FoodHistoryRecommender();

  FoodSuggestionSections build({
    required List<IntakeEntity> history,
    required IntakeTypeEntity targetType,
    required Set<String> favoriteKeys,
    required DateTime now,
  }) {
    final grouped = <String, List<IntakeEntity>>{};
    for (final intake in history) {
      grouped.putIfAbsent(mealHistoryKey(intake.meal), () => []).add(intake);
    }
    if (grouped.isEmpty) {
      return const FoodSuggestionSections(
        suggested: [],
        recent: [],
        favorites: [],
      );
    }

    final maxCount = grouped.values
        .map((items) => items.length)
        .reduce(math.max);
    final all = grouped.entries.map((entry) {
      final items = entry.value
        ..sort((a, b) => b.dateTime.compareTo(a.dateTime));
      final contextual = items
          .where((item) => item.type == targetType)
          .toList();
      final quantities = (contextual.length >= 2 ? contextual : items)
          .take(9)
          .toList();
      final favorite = favoriteKeys.contains(entry.key);
      return FoodSuggestionEntity(
        key: entry.key,
        meal: items.first.meal,
        score: _score(
          items: items,
          targetType: targetType,
          maxCount: maxCount,
          favorite: favorite,
          now: now,
        ),
        usualBaseAmount: _median(
          quantities.map((item) => item.amount).toList(),
        ),
        usualUnit: _modeUnit(quantities),
        isFavorite: favorite,
      );
    }).toList();

    final favorites = all.where((item) => item.isFavorite).toList()
      ..sort(_scoreOrder);
    final favoriteSet = favorites.map((item) => item.key).toSet();
    final suggested =
        all.where((item) => !favoriteSet.contains(item.key)).toList()
          ..sort(_scoreOrder);
    final chosenSuggested = suggested
        .take(maxSuggested)
        .toList(growable: false);
    final used = {...favoriteSet, ...chosenSuggested.map((item) => item.key)};
    final recent = all.where((item) => !used.contains(item.key)).toList()
      ..sort((a, b) {
        final dateOrder = _mostRecent(
          grouped[b.key]!,
        ).compareTo(_mostRecent(grouped[a.key]!));
        return dateOrder != 0 ? dateOrder : a.key.compareTo(b.key);
      });

    return FoodSuggestionSections(
      suggested: chosenSuggested,
      recent: recent.take(maxRecent).toList(growable: false),
      favorites: favorites.take(maxFavorites).toList(growable: false),
    );
  }

  static int _scoreOrder(FoodSuggestionEntity a, FoodSuggestionEntity b) {
    final scoreOrder = b.score.compareTo(a.score);
    return scoreOrder != 0 ? scoreOrder : a.key.compareTo(b.key);
  }

  static DateTime _mostRecent(List<IntakeEntity> items) =>
      items.map((item) => item.dateTime).reduce((a, b) => a.isAfter(b) ? a : b);

  static double _score({
    required List<IntakeEntity> items,
    required IntakeTypeEntity targetType,
    required int maxCount,
    required bool favorite,
    required DateTime now,
  }) {
    final newest = items.first.dateTime;
    final ageDays = math.max(0, now.difference(newest).inHours / 24);
    final recency = math.exp(-ageDays / 30);
    final frequency = math.log(1 + items.length) / math.log(1 + maxCount);
    final mealContext =
        items.where((item) => item.type == targetType).length / items.length;
    final timeContext =
        items
            .map(
              (item) =>
                  math.exp(-_hourDistance(item.dateTime.hour, now.hour) / 4),
            )
            .reduce((a, b) => a + b) /
        items.length;
    final sameWeekday = items
        .where((item) => item.dateTime.weekday == now.weekday)
        .length;
    final weekday = (sameWeekday + 1) / (items.length + 2);
    final streak = _recentStreak(items, now) / 7;
    return 0.22 * recency +
        0.20 * frequency +
        0.32 * mealContext +
        0.08 * timeContext +
        0.06 * weekday +
        0.05 * streak +
        (favorite ? 0.20 : 0);
  }

  static int _hourDistance(int a, int b) {
    final direct = (a - b).abs();
    return math.min(direct, 24 - direct);
  }

  static int _recentStreak(List<IntakeEntity> items, DateTime now) {
    final days = items
        .map(
          (item) => DateTime(
            item.dateTime.year,
            item.dateTime.month,
            item.dateTime.day,
          ),
        )
        .toSet();
    var cursor = DateTime(now.year, now.month, now.day);
    if (!days.contains(cursor)) {
      cursor = cursor.subtract(const Duration(days: 1));
    }
    var count = 0;
    while (count < 7 && days.contains(cursor)) {
      count++;
      cursor = cursor.subtract(const Duration(days: 1));
    }
    return count;
  }

  static double? _median(List<double> values) {
    if (values.isEmpty) return null;
    values.sort();
    final middle = values.length ~/ 2;
    return values.length.isOdd
        ? values[middle]
        : (values[middle - 1] + values[middle]) / 2;
  }

  static String? _modeUnit(List<IntakeEntity> items) {
    if (items.isEmpty) return null;
    final counts = <String, int>{};
    for (final item in items) {
      counts[item.unit] = (counts[item.unit] ?? 0) + 1;
    }
    return counts.entries.reduce((a, b) {
      if (a.value != b.value) {
        return a.value > b.value ? a : b;
      }
      return a.key.compareTo(b.key) <= 0 ? a : b;
    }).key;
  }
}
