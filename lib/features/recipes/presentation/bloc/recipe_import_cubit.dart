import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/resolve_parsed_meals_usecase.dart';
import 'package:opennutritracker/features/add_meal/util/meal_text_parser.dart';
import 'package:opennutritracker/features/recipes/domain/recipe_import_draft.dart';

class RecipeImportState {
  final bool loading;
  final List<ResolvedMealItem> items;
  final bool failed;
  const RecipeImportState({
    this.loading = false,
    this.items = const [],
    this.failed = false,
  });
}

class RecipeImportCubit extends Cubit<RecipeImportState> {
  final ResolveParsedMealsUseCase resolver;
  RecipeImportCubit(this.resolver) : super(const RecipeImportState());

  Future<void> resolve(RecipeImportDraft draft) async {
    emit(const RecipeImportState(loading: true));
    try {
      final items = <ResolvedMealItem>[];
      // Bound concurrent searches to avoid flooding food services on long recipes.
      for (var i = 0; i < draft.ingredients.length; i += 4) {
        final batch = draft.ingredients.skip(i).take(4).map((raw) {
          final line = ImportedIngredientLine.parse(raw);
          return ParsedMealItem(query: line.query);
        }).toList();
        items.addAll(await resolver.resolve(batch));
        if (isClosed) return;
      }
      emit(RecipeImportState(items: items));
    } catch (_) {
      if (!isClosed) emit(const RecipeImportState(failed: true));
    }
  }
}
