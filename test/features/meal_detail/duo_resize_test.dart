import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/adaptive_app_scaffold.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/meal_detail/meal_detail_screen.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_detail_bottom_sheet.dart';
import 'package:opennutritracker/generated/l10n.dart';

class _Cache extends Fake implements CacheManager {
  @override
  Stream<FileResponse> getFileStream(
    String url, {
    String? key,
    Map<String, String>? headers,
    bool withProgress = false,
  }) => Stream.error(StateError('No image in test'));
}

class _Config extends Fake implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async =>
      const ConfigEntity(true, true, false, AppThemeEntity.system);
}

class _MealBloc extends Fake implements MealDetailBloc {
  final events = <MealDetailEvent>[];
  final controller = StreamController<MealDetailState>.broadcast();
  @override
  MealDetailState state = MealDetailInitial(
    totalQuantityConverted: '100',
    selectedUnit: UnitDropdownItem.g.toString(),
  );
  @override
  Stream<MealDetailState> get stream => controller.stream;
  @override
  void add(MealDetailEvent event) => events.add(event);
  void hydrate(MealEntity meal) {
    state = state.copyWith(hydratedMeal: meal);
    controller.add(state);
  }
}

MealEntity _meal(String name) => MealEntity(
  code: 'test',
  name: name,
  url: null,
  mealQuantity: '100',
  mealUnit: 'g',
  servingQuantity: null,
  servingUnit: null,
  servingSize: null,
  nutriments: const MealNutrimentsEntity(
    energyKcal100: 100,
    carbohydrates100: 10,
    fat100: 5,
    proteins100: 5,
    sugars100: 2,
    saturatedFat100: 1,
    fiber100: 1,
  ),
  source: MealSourceEntity.off,
);

void main() {
  testWidgets(
    'meal hydration and entered quantity survive resize and theme changes',
    (tester) async {
      await locator.reset();
      final bloc = _MealBloc();
      locator.registerSingleton<CacheManager>(_Cache());
      locator.registerSingleton<MealDetailBloc>(bloc);
      locator.registerSingleton<GetConfigUsecase>(_Config());
      addTearDown(() async {
        await bloc.controller.close();
        await locator.reset();
      });
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 800);
      addTearDown(tester.view.reset);
      final dark = ValueNotifier(false);
      addTearDown(dark.dispose);
      await tester.pumpWidget(
        ValueListenableBuilder<bool>(
          valueListenable: dark,
          builder: (_, isDark, child) => MaterialApp(
            theme: ThemeData(
              brightness: isDark ? Brightness.dark : Brightness.light,
            ),
            localizationsDelegates: const [S.delegate],
            supportedLocales: S.supportedLocales,
            builder: (_, child) => AppWindowInsets(
              child: ChangeNotifierProvider(
                create: (_) => EnergyUnitProvider(),
                child: child!,
              ),
            ),
            onGenerateRoute: (_) => MaterialPageRoute<void>(
              settings: RouteSettings(
                arguments: MealDetailScreenArguments(
                  _meal('Search result'),
                  IntakeTypeEntity.lunch,
                  DateTime(2026, 10, 24),
                  false,
                ),
              ),
              builder: (_) => const MealDetailScreen(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), '125');
      FocusManager.instance.primaryFocus?.unfocus();
      bloc.hydrate(_meal('Hydrated product'));
      await tester.pumpAndSettle();
      final controller = tester
          .widget<TextFormField>(find.byType(TextFormField))
          .controller;
      for (final size in const [
        Size(850, 740),
        Size(740, 380),
        Size(390, 800),
      ]) {
        tester.view.physicalSize = size;
        dark.value = !dark.value;
        await tester.pumpAndSettle();
        expect(
          tester.widget<TextFormField>(find.byType(TextFormField)).controller,
          same(controller),
        );
        expect(controller!.text, '125');
        expect(
          tester
              .widget<MealDetailBottomSheet>(find.byType(MealDetailBottomSheet))
              .product
              .name,
          'Hydrated product',
        );
        expect(bloc.events.whereType<HydrateMealEvent>().length, 1);
        expect(bloc.events.whereType<LoadDailyTotalsEvent>().length, 1);
        expect(tester.takeException(), isNull);
      }
      tester.view.physicalSize = const Size(740, 380);
      tester.view.viewInsets = const FakeViewPadding(bottom: 180);
      await tester.pumpAndSettle();
      final sheetScroll = find.descendant(
        of: find.byType(MealDetailBottomSheet),
        matching: find.byType(SingleChildScrollView),
      );
      await tester.drag(sheetScroll, const Offset(0, -500));
      await tester.pumpAndSettle();
      expect(
        find
            .widgetWithText(FilledButton, lookupS(const Locale('en')).addLabel)
            .hitTestable(),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
