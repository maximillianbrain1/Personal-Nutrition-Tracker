part of 'recent_meal_bloc.dart';

abstract class RecentMealState extends Equatable {
  const RecentMealState();
}

class RecentMealInitial extends RecentMealState {
  @override
  List<Object> get props => [];
}

class RecentMealLoadingState extends RecentMealState {
  @override
  List<Object?> get props => [];
}

class RecentMealLoadedState extends RecentMealState {
  final FoodSuggestionSections sections;
  final bool usesImperialUnits;

  const RecentMealLoadedState({
    required this.sections,
    this.usesImperialUnits = false,
  });

  /// Flat compatibility view for recipe ingredient search.
  List<MealEntity> get recentMeals => [
    ...sections.suggested.map((item) => item.meal),
    ...sections.recent.map((item) => item.meal),
    ...sections.favorites.map((item) => item.meal),
  ];

  @override
  List<Object?> get props => [sections, usesImperialUnits];
}

class RecentMealFailedState extends RecentMealState {
  @override
  List<Object?> get props => [];
}
