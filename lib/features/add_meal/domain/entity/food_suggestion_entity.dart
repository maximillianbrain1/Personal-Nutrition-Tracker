import 'package:equatable/equatable.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';

class FoodSuggestionEntity extends Equatable {
  final String key;
  final MealEntity meal;
  final double score;
  final double? usualBaseAmount;
  final String? usualUnit;
  final bool isFavorite;

  const FoodSuggestionEntity({
    required this.key,
    required this.meal,
    required this.score,
    required this.usualBaseAmount,
    required this.usualUnit,
    required this.isFavorite,
  });

  @override
  List<Object?> get props => [
    key,
    meal,
    score,
    usualBaseAmount,
    usualUnit,
    isFavorite,
  ];
}

class FoodSuggestionSections extends Equatable {
  final List<FoodSuggestionEntity> suggested;
  final List<FoodSuggestionEntity> recent;
  final List<FoodSuggestionEntity> favorites;

  const FoodSuggestionSections({
    required this.suggested,
    required this.recent,
    required this.favorites,
  });

  @override
  List<Object?> get props => [suggested, recent, favorites];
}
