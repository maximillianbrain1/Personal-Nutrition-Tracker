import 'package:opennutritracker/core/ai/amount_change.dart';
import 'package:opennutritracker/features/nutrition_label/domain/parser/nutrition_label_parser.dart';
import 'package:opennutritracker/features/nutrition_label/domain/entity/nutrition_label_candidate.dart';
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/ai/apple_intelligence_service.dart';
import 'package:opennutritracker/core/utils/ai_credential_storage.dart';
import 'package:opennutritracker/features/add_meal/data/apple_meal_items_api.dart';
import 'package:opennutritracker/features/add_meal/domain/meal_items_api.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/read_meal_text_usecase.dart';
import 'package:opennutritracker/features/nutrition_label/data/apple_label_interpreter.dart';
import 'package:opennutritracker/features/recipes/data/apple_recipe_interpreter.dart';
import 'package:opennutritracker/features/training/domain/workout_text_draft.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late AppleIntelligenceService service;
  final calls = <MethodCall>[];
  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    FlutterSecureStorage.setMockInitialValues({
      'AppleIntelligenceEnabled': 'true',
    });
    service = AppleIntelligenceService();
    calls.clear();
    messenger.setMockMethodCallHandler(AppleIntelligenceService.channel, (
      call,
    ) async {
      calls.add(call);
      if (call.method == 'availability') return 'available';
      if (call.method == 'generate') {
        return {
          'items': [
            {
              'query': 'eggs',
              'quantity': 2,
              'portion': 'piece',
              'calories': 999,
            },
          ],
        };
      }
      return null;
    });
  });
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(AppleIntelligenceService.channel, null);
  });

  test('unsupported platforms do not invoke the bridge', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(
      await service.availability(),
      AppleIntelligenceAvailability.unsupported,
    );
    expect(await service.isEnabled(), isFalse);
    expect(calls, isEmpty);
  });
  test(
    'meal interpretation uses existing validation and cannot carry nutrition',
    () async {
      final result = await AppleMealItemsApi(
        service,
      ).requestItems(content: const MealTextContent('two eggs'), system: '');
      expect(result.items.single.query, 'eggs');
      expect(result.items.single.quantity, 2);
      expect(result.items.single.portion, 'piece');
    },
  );
  test(
    'local failure falls back without building any external interpreter',
    () async {
      messenger.setMockMethodCallHandler(
        AppleIntelligenceService.channel,
        (call) async => 'modelNotReady',
      );
      var cloudCalls = 0;
      final reader = ReadMealTextUseCase(AiCredentialStorage(), (_) {
        cloudCalls++;
        throw StateError('External requests forbidden');
      }, appleIntelligence: service);
      final result = await reader.read('100g rice');
      expect(result.usedModel, isFalse);
      expect(result.result.items.single.quantity, 100);
      expect(cloudCalls, 0);
    },
  );
  test('cancelled request rejects a late reply', () async {
    final reply = Completer<Object?>();
    final started = Completer<void>();
    messenger.setMockMethodCallHandler(AppleIntelligenceService.channel, (
      call,
    ) async {
      if (call.method == 'availability') return 'available';
      if (call.method == 'generate') {
        started.complete();
        return reply.future;
      }
      return null;
    });
    final request = service.request('meal', 'eggs');
    final assertion = expectLater(
      request.result,
      throwsA(isA<AppleIntelligenceException>()),
    );
    await started.future;
    await request.cancel();
    reply.complete({'items': []});
    await assertion;
  });
  test('disabled assistance never generates', () async {
    await service.setEnabled(false);
    await expectLater(
      service.request('meal', 'eggs').result,
      throwsA(isA<AppleIntelligenceException>()),
    );
    expect(calls.where((c) => c.method == 'generate'), isEmpty);
  });

  Map<String, dynamic> recipe(List<String> lines) => {
    'name': 'Soup',
    'ingredients': lines,
    'instructions': 'Cook',
    'servings': 2,
  };
  test('import rejects invented ingredient weights', () {
    expect(
      () => AppleRecipeInterpreter.decode(
        recipe(['200 g onion']),
        sourceText: 'Soup\n1 onion',
      ),
      throwsFormatException,
    );
  });
  test('import preserves ingredients omitted by the model', () {
    final draft = AppleRecipeInterpreter.decode(
      recipe(['100 g onion']),
      sourceText: 'Soup\nIngredients\n100 g onion\n200 g beans',
    );
    expect(draft.ingredients, containsAll(['100 g onion', '200 g beans']));
    expect(draft.originalText, contains('200 g beans'));
  });
  test('recipe generation explicitly permits suggested amounts', () {
    final draft = AppleRecipeInterpreter.decode(
      recipe(['200 g onion']),
      sourceText: 'Make soup',
      generated: true,
    );
    expect(draft.generated, isTrue);
    expect(draft.ingredients.single, '200 g onion');
  });
  test('label assistance cannot invent or change a printed number', () {
    expect(
      () => AppleLabelInterpreter.validatedText({
        'lines': ['Protein 30g'],
      }, 'Protein 3g'),
      throwsFormatException,
    );
  });
  test('workout refuses ambiguous weight units', () {
    expect(
      () => WorkoutTextItem.decode({
        'exercises': [
          {'exercise': 'Bench press', 'sets': 3, 'reps': 8, 'weight': 135},
        ],
      }),
      throwsFormatException,
    );
  });
  test(
    'workout converts explicit pounds and preserves per-dumbbell convention',
    () {
      final item = WorkoutTextItem.decode({
        'exercises': [
          {
            'exercise': 'Dumbbell press',
            'sets': 3,
            'reps': 10,
            'weight': 40,
            'unit': 'lb',
            'loadConvention': 'perDumbbell',
          },
        ],
      }).single;
      expect(item.loadKg, closeTo(18.1437, .001));
      expect(item.convention?.name, 'perDumbbell');
    },
  );
  test('relative amount edits use deterministic arithmetic', () {
    final change = AmountChange.decode({'factor': 0.5});
    expect(change.apply(150), 75);
    expect(
      () => AmountChange.decode({'factor': 2, 'quantity': 100}),
      throwsFormatException,
    );
    expect(
      () => AmountChange.decode({'quantity': double.nan}),
      throwsFormatException,
    );
    expect(
      () => AmountChange.decode({'factor': 1000}).apply(100),
      throwsFormatException,
    );
  });
  test('per 100g and per serving columns keep their own bases', () {
    final result = const NutritionLabelParser().parse(
      'Serving size 1 slice (25 g)\nPer 100 g Per serving\nCalories 400 100\nProtein 20 g 5 g',
    );
    expect(result.requiresColumnSelection, isTrue);
    expect(result.candidates[0].servingGrams, 100);
    expect(result.candidates[1].servingGrams, 25);
    expect(
      result.candidates[0].valuePer100(NutritionLabelNutrient.protein),
      20,
    );
    expect(
      result.candidates[1].valuePer100(NutritionLabelNutrient.protein),
      20,
    );
  });
  test(
    'amount replacement normalizes explicit mass units in application code',
    () {
      final change = AmountChange.decode({'quantity': 1.5, 'unit': 'kg'});
      expect(change.unit, 'g');
      expect(change.apply(100), 1500);
    },
  );
  test('recipe extraction preserves repeated source ingredients', () {
    final source = 'Soup\nIngredients\n100 g onion\n100 g onion';
    final draft = AppleRecipeInterpreter.decode(
      recipe(['100 g onion']),
      sourceText: source,
    );
    expect(
      draft.ingredients.where((line) => line == '100 g onion'),
      hasLength(2),
    );
    expect(
      () => AppleRecipeInterpreter.decode(
        recipe(['100 g onion', '100 g onion']),
        sourceText: 'Soup\n100 g onion',
      ),
      throwsFormatException,
    );
  });
}
