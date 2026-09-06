import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/food_suggestion_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/smart_food_suggestions_usecase.dart';

part 'recent_meal_event.dart';

part 'recent_meal_state.dart';

class RecentMealBloc extends Bloc<RecentMealEvent, RecentMealState> {
  final log = Logger('RecentMealBloc');

  final SmartFoodSuggestionsUsecase _suggestionsUsecase;
  final GetConfigUsecase _getConfigUsecase;
  String _searchString = '';
  IntakeTypeEntity _targetType = IntakeTypeEntity.breakfast;

  RecentMealBloc(this._suggestionsUsecase, this._getConfigUsecase)
    : super(RecentMealInitial()) {
    on<LoadRecentMealEvent>((event, emit) async {
      emit(RecentMealLoadingState());
      try {
        _searchString = event.searchString;
        _targetType = event.targetType;
        final config = await _getConfigUsecase.getConfig();
        final sections = await _suggestionsUsecase.getSuggestions(
          targetType: event.targetType,
          forceRefresh: event.forceRefresh,
        );
        emit(
          RecentMealLoadedState(
            sections: _filter(sections, event.searchString),
            usesImperialUnits: config.usesImperialFoodUnits,
          ),
        );
      } catch (error) {
        log.severe(error);
        emit(RecentMealFailedState());
      }
    });
    on<ToggleFavoriteMealEvent>((event, emit) async {
      await _suggestionsUsecase.setFavorite(event.key, event.favorite);
      add(
        LoadRecentMealEvent(
          searchString: _searchString,
          targetType: _targetType,
        ),
      );
    });
  }

  FoodSuggestionSections _filter(
    FoodSuggestionSections sections,
    String rawQuery,
  ) {
    final query = rawQuery.trim().toLowerCase();
    if (query.isEmpty) return sections;
    List<FoodSuggestionEntity> matching(List<FoodSuggestionEntity> items) =>
        items
            .where((item) {
              return (item.meal.name?.toLowerCase().contains(query) ?? false) ||
                  (item.meal.brands?.toLowerCase().contains(query) ?? false);
            })
            .toList(growable: false);
    return FoodSuggestionSections(
      suggested: matching(sections.suggested),
      recent: matching(sections.recent),
      favorites: matching(sections.favorites),
    );
  }
}
