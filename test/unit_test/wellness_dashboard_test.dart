import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/health_sync/wellness_repository.dart';
import 'package:opennutritracker/features/health_sync/wellness_dashboard.dart';
import 'package:opennutritracker/generated/l10n.dart';
import '../helpers/wellness_fixture.dart';

class _MemoryBox extends Fake implements Box<String> {
  final _storage = <dynamic, String>{};
  @override
  bool get isOpen => true;
  @override
  String? get(dynamic key, {String? defaultValue}) =>
      _storage[key] ?? defaultValue;
  @override
  Future<void> put(dynamic key, String value) async {
    _storage[key] = value;
  }
}

void main() {
  late WellnessTestDB db;
  late WellnessFixtureService service;
  late WellnessRepository repository;
  final day = DateTime(2026, 10, 25);
  setUp(() async {
    db = WellnessTestDB()..box = _MemoryBox();
    service = WellnessFixtureService();
    repository = WellnessRepository(db, service);
    locator.registerSingleton<WellnessRepository>(repository);
    WellnessRepository.clock = () => day.add(const Duration(hours: 22));
    await repository.setEnabled(true);
    await repository.sync(force: true);
  });
  tearDown(() async {
    await locator.reset();
    WellnessRepository.clock = DateTime.now;
  });
  Future<void> open(
    WidgetTester tester, {
    WellnessMetric? metric,
    double scale = 1,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: WellnessDashboardScreen(initialDay: day, initialMetric: metric),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('dashboard cards navigate to real steps and sleep analysis', (
    tester,
  ) async {
    await open(tester);
    expect(find.bySemanticsIdentifier('wellness-open-steps'), findsOneWidget);
    await tester.tap(find.bySemanticsIdentifier('wellness-open-steps'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.bySemanticsIdentifier('wellness-step-goal'),
      200,
    );
    expect(find.text('Daily step goal'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.bySemanticsIdentifier('wellness-open-sleep'),
      150,
    );
    await tester.ensureVisible(
      find.bySemanticsIdentifier('wellness-open-sleep'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsIdentifier('wellness-open-sleep'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Sleep quality estimate').first,
      200,
    );
    expect(find.text('Sleep quality estimate'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'loading, failure retention, empty refresh, source and day controls',
    (tester) async {
      await open(tester, metric: WellnessMetric.steps);
      service.barrier = Completer<void>();
      await tester.tap(find.bySemanticsIdentifier('wellness-refresh'));
      await tester.pump();
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      service.fail = true;
      service.barrier!.complete();
      service.barrier = null;
      await tester.pumpAndSettle();
      expect(find.textContaining('could not be refreshed'), findsOneWidget);
      expect(repository.days.first['steps'], 5600);
      service.fail = false;
      service.empty = true;
      await tester.tap(find.bySemanticsIdentifier('wellness-refresh'));
      await tester.pumpAndSettle();
      expect(find.textContaining('could not be refreshed'), findsNothing);
      expect(find.textContaining('Some categories'), findsOneWidget);
      expect(repository.days.first['steps'], isNull);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'source filtering, range and step target persist through navigation',
    (tester) async {
      await open(tester, metric: WellnessMetric.steps);
      await tester.tap(find.bySemanticsIdentifier('wellness-source'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Synthetic Phone').last);
      await tester.pumpAndSettle();
      expect(repository.state['source'], 'phone');
      expect(find.text('2,800'), findsOneWidget);
      await tester.tap(find.text('1 day'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('5,000'), 180);
      await tester.ensureVisible(find.text('5,000'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('5,000'));
      await tester.pumpAndSettle();
      expect(repository.state['stepGoal'], 5000);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('profile switch immediately removes previous profile cards', (
    tester,
  ) async {
    await open(tester);
    db.profile = 'b';
    db.box = _MemoryBox();
    db.changed();
    await tester.pumpAndSettle();
    expect(find.bySemanticsIdentifier('wellness-open-steps'), findsNothing);
    expect(find.text('Sync health metrics'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  for (final metric in WellnessMetric.values) {
    testWidgets('${metric.name}: 320px and 200% text has no overflow', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await open(tester, metric: metric, scale: 2);
      for (var i = 0; i < 12; i++) {
        await tester.drag(find.byType(ListView).first, const Offset(0, -280));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    });
  }
}
