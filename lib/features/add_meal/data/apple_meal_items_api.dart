import 'package:opennutritracker/core/ai/apple_intelligence_service.dart';
import 'package:opennutritracker/features/add_meal/domain/meal_items_api.dart';
import 'package:opennutritracker/features/add_meal/util/meal_text_parser.dart';

class AppleMealItemsApi implements MealItemsApi {
  final AppleIntelligenceService service;
  AppleMealItemsApi(this.service);

  @override
  Future<MealTextParseResult> requestItems({
    required MealContent content,
    required String system,
  }) async {
    if (content is! MealTextContent) {
      throw const MealInterpreterException(
        'On-device image input is not supported',
        failure: MealInterpreterFailure.unsupported,
      );
    }
    try {
      final result = await service.request('meal', content.text).result;
      final items = mealItemsFromJson(result['items']);
      if (items.length > 80) {
        throw const MealInterpreterException('Too many meal items');
      }
      return validateParsedMealItems(items);
    } on AppleIntelligenceException {
      throw const MealInterpreterException('On-device model unavailable');
    }
  }
}
