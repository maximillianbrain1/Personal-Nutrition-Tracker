import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/health_sync/wellness_repository.dart';
import 'package:opennutritracker/features/health_sync/wellness_screen.dart';
import 'package:opennutritracker/features/health_sync/wellness_service.dart';
import 'package:opennutritracker/generated/l10n.dart';

class _DB extends Fake implements HiveDBProvider {
  @override
  String get activeProfileId => 'a';
  @override
  void addListener(VoidCallback listener) {}
  @override
  void removeListener(VoidCallback listener) {}
}

class _Service extends Fake implements WellnessService {
  int requests = 0;
  bool granted = true;
  @override
  Future<bool> requestAccess() async {
    requests++;
    return granted;
  }
}

class _Repository extends Fake implements WellnessRepository {
  final _DB database = _DB();
  final _Service platform = _Service();
  bool active = false;
  int syncs = 0;
  @override
  HiveDBProvider get db => database;
  @override
  WellnessService get service => platform;
  @override
  bool get enabled => active;
  @override
  Map<String, dynamic> get state => {};
  @override
  List<Map<String, dynamic>> get days => [];
  @override
  Future<void> setEnabled(bool value) async {
    active = value;
  }

  @override
  Future<void> sync({bool force = false}) async {
    syncs++;
  }
}

void main() {
  late _Repository repository;
  setUp(() {
    repository = _Repository();
    locator.registerSingleton<WellnessRepository>(repository);
  });
  tearDown(() async => locator.reset());
  Future<void> open(WidgetTester tester, {double scale = 1}) =>
      tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: const WellnessScreen(),
        ),
      );
  testWidgets('cancel asks for no permissions; accepting enables and syncs', (
    tester,
  ) async {
    await open(tester);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.bySemanticsIdentifier('wellness-enable'),
        matching: find.byType(SwitchListTile),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.tap(find.text(lookupS(const Locale('en')).dialogCancelLabel));
    await tester.pumpAndSettle();
    expect(repository.platform.requests, 0);
    expect(repository.active, isFalse);
    await tester.tap(
      find.descendant(
        of: find.bySemanticsIdentifier('wellness-enable'),
        matching: find.byType(SwitchListTile),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(
      find.text(lookupS(const Locale('en')).healthSyncDisclosureContinueAction),
    );
    await tester.pumpAndSettle();
    expect(repository.platform.requests, 1);
    expect(repository.active, isTrue);
    expect(repository.syncs, 1);
  });
  testWidgets('screen tolerates narrow layout and large text', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await open(tester, scale: 2);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.descendant(
        of: find.bySemanticsIdentifier('wellness-enable'),
        matching: find.byType(SwitchListTile),
      ),
      100,
    );
    expect(tester.takeException(), isNull);
    expect(find.bySemanticsIdentifier('wellness-enable'), findsOneWidget);
  });
  testWidgets('denied authorization leaves profile consent off', (
    tester,
  ) async {
    repository.platform.granted = false;
    await open(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsIdentifier('wellness-enable'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(
      find.text(lookupS(const Locale('en')).healthSyncDisclosureContinueAction),
    );
    await tester.pumpAndSettle();
    expect(repository.active, isFalse);
    expect(repository.syncs, 0);
    expect(repository.platform.requests, 1);
    expect(find.byType(SnackBar), findsOneWidget);
  });
}
