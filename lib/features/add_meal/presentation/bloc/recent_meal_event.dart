part of 'recent_meal_bloc.dart';

abstract class RecentMealEvent extends Equatable {
  const RecentMealEvent();
}

class LoadRecentMealEvent extends RecentMealEvent {
  final String searchString;
  final IntakeTypeEntity targetType;
  final bool forceRefresh;

  const LoadRecentMealEvent({
    required this.searchString,
    this.targetType = IntakeTypeEntity.breakfast,
    this.forceRefresh = false,
  });

  @override
  List<Object?> get props => [searchString, targetType, forceRefresh];
}

class ToggleFavoriteMealEvent extends RecentMealEvent {
  final String key;
  final bool favorite;

  const ToggleFavoriteMealEvent({required this.key, required this.favorite});

  @override
  List<Object?> get props => [key, favorite];
}
