import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/food_suggestion_entity.dart';
import 'package:opennutritracker/features/add_meal/util/food_history_recommender.dart';

class SmartFoodSuggestionsUsecase {
  static const _cacheLifetime = Duration(seconds: 30);
  static const _historyLimit = 750;

  final IntakeRepository _intakeRepository;
  final ConfigRepository _configRepository;
  final FoodHistoryRecommender _recommender;

  List<IntakeEntity>? _cachedHistory;
  DateTime? _cachedAt;

  SmartFoodSuggestionsUsecase(
    this._intakeRepository,
    this._configRepository, {
    FoodHistoryRecommender recommender = const FoodHistoryRecommender(),
  }) : _recommender = recommender;

  Future<FoodSuggestionSections> getSuggestions({
    required IntakeTypeEntity targetType,
    DateTime? now,
    bool forceRefresh = false,
  }) async {
    final clock = now ?? DateTime.now();
    final expired =
        _cachedAt == null ||
        clock.difference(_cachedAt!).abs() > _cacheLifetime;
    if (forceRefresh || _cachedHistory == null || expired) {
      _cachedHistory = await _intakeRepository.getRecommendationHistory(
        number: _historyLimit,
      );
      _cachedAt = clock;
    }
    final config = await _configRepository.getConfig();
    return _recommender.build(
      history: _cachedHistory!,
      targetType: targetType,
      favoriteKeys: config.favoriteMealKeys,
      now: clock,
    );
  }

  Future<void> setFavorite(String key, bool favorite) async {
    final config = await _configRepository.getConfig();
    final keys = Set<String>.from(config.favoriteMealKeys);
    favorite ? keys.add(key) : keys.remove(key);
    await _configRepository.setFavoriteMealKeys(keys);
  }

  void invalidate() {
    _cachedHistory = null;
    _cachedAt = null;
  }
}
