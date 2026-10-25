import 'package:opennutritracker/core/data/dbo/weight_log_dbo.dart';
import 'package:opennutritracker/core/data/data_source/weight_log_data_source.dart';
import 'package:opennutritracker/core/data/repository/weight_log_repository.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_weight_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_weight_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_weight_log_usecase.dart';
import '../test/helpers/hive_test_setup.dart';
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:integration_test/integration_test.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/styles/app_theme.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/features/health_sync/wellness_repository.dart';
import 'package:opennutritracker/features/health_sync/wellness_dashboard.dart';
import 'package:opennutritracker/generated/l10n.dart';
import '../test/helpers/wellness_fixture.dart';

class _QADB extends WellnessTestDB {
  late Box<WeightLogDBO> weights;
  @override
  Box<WeightLogDBO> get weightLogBox => weights;
}

class _QAConfig extends Fake implements ConfigRepository {
  @override
  Future<ConfigEntity> getConfig() async =>
      const ConfigEntity(false, false, false, AppThemeEntity.system);
}

class _QAAddWeight extends Fake implements AddWeightLogUsecase {}

/// Simulator-only synthetic records in an isolated encrypted temporary box.
/// No consent settings or platform health data are touched by this harness.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'wearable dashboard production UI with synthetic health records',
    (tester) async {
      // Refuse physical iOS devices: the test must never replace a user's app.
      // The runner also selects the simulator UDID explicitly.
      const simulator = bool.fromEnvironment('WELLNESS_SIMULATOR_QA');
      expect(
        simulator,
        isTrue,
        reason: 'Set WELLNESS_SIMULATOR_QA for the simulator QA target',
      );
      final directory = await Directory.systemTemp.createTemp(
        'wellness-simulator',
      );
      Hive.init(directory.path);
      registerHiveAdaptersOnce();
      final db = _QADB()
        ..box = await Hive.openBox<String>(
          'qa',
          encryptionCipher: HiveAesCipher(List.generate(32, (i) => i + 1)),
        );
      db.weights = await Hive.openBox<WeightLogDBO>(
        'qa-weights',
        encryptionCipher: HiveAesCipher(List.generate(32, (i) => i + 1)),
      );
      await db.weights.put(
        'manual',
        WeightLogDBO(
          date: DateTime(2026, 10, 25),
          weightKg: 90,
          note: 'Synthetic manual entry',
        ),
      );
      final weightRepository = WeightLogRepository(WeightLogDataSource(db));
      locator.registerSingleton<ConfigRepository>(_QAConfig());
      locator.registerSingleton<GetWeightLogUsecase>(
        GetWeightLogUsecase(weightRepository),
      );
      locator.registerSingleton<AddWeightLogUsecase>(_QAAddWeight());
      locator.registerSingleton<DeleteWeightLogUsecase>(
        DeleteWeightLogUsecase(weightRepository),
      );
      final service = WellnessFixtureService();
      final repo = WellnessRepository(db, service);
      locator.registerSingleton<WellnessRepository>(repo);
      final day = DateTime(2026, 10, 25);
      WellnessRepository.clock = () => day.add(const Duration(hours: 22));
      await repo.setEnabled(true);
      await repo.sync(force: true);
      Future<void> screenshot(String name) async {
        await tester.pump(const Duration(milliseconds: 500));
        await Future<void>.delayed(const Duration(milliseconds: 400));
        await tester.pump();
        debugPrint('Health QA screenshot: $name');
        await binding.takeScreenshot(name);
      }

      Future<void> open({
        WellnessMetric? metric,
        double scale = 1,
        bool entry = false,
      }) async {
        await tester.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            debugShowCheckedModeBanner: false,
            locale: const Locale('en'),
            theme: buildAppTheme(AppPalette.light),
            localizationsDelegates: S.localizationsDelegates,
            supportedLocales: S.supportedLocales,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: entry
                ? Scaffold(
                    appBar: AppBar(title: const Text('Health QA')),
                    body: WellnessDashboardCard(day: day),
                  )
                : WellnessDashboardScreen(
                    initialDay: day,
                    initialMetric: metric,
                  ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await open(entry: true);
      await tester.tap(find.bySemanticsIdentifier('wellness-dashboard-open'));
      await tester.pumpAndSettle();
      expect(find.bySemanticsIdentifier('wellness-open-steps'), findsOneWidget);
      await screenshot('wellness-dashboard');
      await tester.tap(find.bySemanticsIdentifier('wellness-open-steps'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('1 day'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Hourly steps'), 220);
      await screenshot('wellness-steps-hourly');
      await open(metric: WellnessMetric.sleep);
      await tester.scrollUntilVisible(
        find.text('Sleep quality estimate').first,
        220,
      );
      await screenshot('wellness-sleep-score');
      expect(tester.takeException(), isNull);
      await open(metric: WellnessMetric.pulse);
      await tester.scrollUntilVisible(
        find.textContaining('Observed coverage:'),
        220,
      );
      await screenshot('wellness-pulse');
      await open(metric: WellnessMetric.weight);
      expect(
        find.bySemanticsIdentifier('wellness-open-weight'),
        findsOneWidget,
      );
      await screenshot('wellness-weight');
      await tester.scrollUntilVisible(
        find.bySemanticsIdentifier('wellness-weight-history'),
        180,
      );
      await tester.ensureVisible(
        find.bySemanticsIdentifier('wellness-weight-history'),
      );
      await tester.tap(find.bySemanticsIdentifier('wellness-weight-history'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Synthetic manual entry'), findsOneWidget);
      final healthTile = find.ancestor(
        of: find.textContaining('Wearable health').first,
        matching: find.byType(ListTile),
      );
      await tester.ensureVisible(healthTile);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: healthTile,
          matching: find.byIcon(Icons.delete_outline),
        ),
      );
      await tester.pumpAndSettle();
      expect(repo.state['hiddenWeights'], isNotEmpty);
      await repo.sync(force: true);
      await tester.pumpAndSettle();
      expect(db.weights.get('manual')!.weightKg, 90);
      expect(db.weights.get('manual')!.note, 'Synthetic manual entry');
      expect(db.weights.length, 1);
      await screenshot('wellness-weight-history');

      await open(metric: WellnessMetric.steps);
      service.barrier = Completer<void>();
      await tester.tap(find.bySemanticsIdentifier('wellness-refresh'));
      await tester.pump();
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      await screenshot('wellness-loading');
      service.fail = true;
      service.barrier!.complete();
      service.barrier = null;
      await tester.pumpAndSettle();
      expect(find.textContaining('could not be refreshed'), findsOneWidget);
      await screenshot('wellness-error');
      service.fail = false;
      service.empty = true;
      await tester.tap(find.bySemanticsIdentifier('wellness-refresh'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Some categories'), findsOneWidget);
      await screenshot('wellness-empty');
      service.empty = false;
      await repo.sync(force: true);
      for (final metric in WellnessMetric.values) {
        await open(metric: metric, scale: 2);
        for (var i = 0; i < 6; i++) {
          await tester.drag(find.byType(ListView).first, const Offset(0, -280));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
        await screenshot('wellness-large-text-${metric.name}');
      }
      db.profile = 'b';
      db.box = await Hive.openBox<String>('qa-b');
      db.changed();
      await tester.pumpAndSettle();
      expect(find.bySemanticsIdentifier('wellness-open-weight'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await locator.reset();
      await Hive.close();
      await directory.delete(recursive: true);
      WellnessRepository.clock = DateTime.now;
    },
  );
}
