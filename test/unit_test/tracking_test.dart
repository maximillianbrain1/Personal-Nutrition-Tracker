import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/features/body_tracking/tracking_repository.dart';
import 'package:opennutritracker/features/body_tracking/tracking_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';
import '../helpers/tracking_fixture.dart';

class MemoryTrackingRepository extends TrackingRepository {
  MemoryTrackingRepository() : super(TrackingTestDB());
  final items = <TrackingRecord>[];
  @override
  List<TrackingRecord> get records => items.toList();
  @override
  Future<void> save(TrackingRecord record) async {
    record.validate();
    items.removeWhere((r) => r.id == record.id);
    items.add(record);
    notifyListeners();
  }

  @override
  Future<void> delete(String id) async {
    items.removeWhere((r) => r.id == id);
    notifyListeners();
  }
}

void main() {
  late Directory dir;
  late TrackingTestDB db;
  late TrackingRepository repo;
  TrackingRecord record({
    String id = 'one',
    String kind = 'measurement',
    String name = 'waist',
    String unit = 'cm',
    double value = 80,
  }) => TrackingRecord(
    id: id,
    kind: kind,
    name: name,
    unit: unit,
    value: value,
    date: DateTime(2026, 10, 20),
  );
  group('encrypted storage', () {
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('tracking-test');
      Hive.init(dir.path);
      db = TrackingTestDB()
        ..box = await Hive.openBox<String>(
          'a',
          encryptionCipher: HiveAesCipher(List.generate(32, (i) => i)),
        );
      repo = TrackingRepository(db);
    });
    tearDown(() async {
      repo.dispose();
      await Hive.close();
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    test('measurement conversion, quantity and unit validation', () {
      expect(record(unit: 'in', value: 10).canonicalValue, 25.4);
      for (final r in [
        record(value: double.nan),
        record(value: -1),
        record(unit: 'mg'),
        record(name: 'bodyFat', unit: '%', value: 101),
        record(kind: 'supplement', unit: 'cm'),
        record(kind: 'supplement', value: double.infinity),
      ]) {
        expect(r.validate, throwsFormatException);
      }
      record(name: 'bodyFat', unit: '%', value: 20).validate();
      record(
        kind: 'supplement',
        name: 'caffeine',
        unit: 'mg',
        value: 80,
      ).validate();
    });
    test(
      'edit, delete, backup roundtrip, duplicate protection and profile isolation',
      () async {
        await repo.save(record());
        await repo.save(record(value: 81));
        expect(repo.records.single.value, 81);
        final backup = repo.exportJson();
        expect(await repo.importJson(backup), 0);
        final next = await Hive.openBox<String>(
          'b',
          encryptionCipher: HiveAesCipher(List.generate(32, (i) => i)),
        );
        db.switched(next);
        expect(repo.records, isEmpty);
        expect(await repo.importJson(backup), 1);
        expect(await repo.importJson(backup), 0);
        await repo.save(record(value: 82));
        await repo.importJson(backup);
        expect(repo.records.single.value, 82);
        await repo.delete('one');
        expect(repo.records, isEmpty);
        expect(Hive.box<String>('a').length, 1);
      },
    );
    test('malformed imports validate before writing', () async {
      final good = record().toJson();
      final bad = {...good, 'id': 'bad', 'value': -1};
      for (final payload in [
        '{}',
        '[]',
        jsonEncode({'version': 2, 'records': []}),
        jsonEncode({
          'version': 1,
          'records': [good, bad],
        }),
        jsonEncode({
          'version': 1,
          'records': [good, good],
        }),
      ]) {
        await expectLater(repo.importJson(payload), throwsA(isA<Exception>()));
        expect(repo.records, isEmpty);
      }
    });
  });
  testWidgets(
    'empty, entry validation, populated/edit/delete; narrow large text',
    (tester) async {
      final repo = MemoryTrackingRepository();
      addTearDown(repo.dispose);
      tester.view.physicalSize = const Size(640, 1400);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          builder: (c, w) => MediaQuery(
            data: MediaQuery.of(
              c,
            ).copyWith(textScaler: const TextScaler.linear(2)),
            child: w!,
          ),
          home: TrackingScreen(repository: repo, measurements: true),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('No entries yet. Add your first entry.'),
        findsOneWidget,
      );
      await tester.tap(find.bySemanticsIdentifier('tracking-add'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.bySemanticsIdentifier('tracking-save'));
      await tester.tap(find.bySemanticsIdentifier('tracking-save'));
      await tester.pumpAndSettle();
      expect(
        find.text('Enter a valid name, quantity and unit.'),
        findsOneWidget,
      );
      await tester.enterText(find.byType(TextField).first, '80');
      await tester.ensureVisible(find.bySemanticsIdentifier('tracking-save'));
      await tester.tap(find.bySemanticsIdentifier('tracking-save'));
      await tester.pumpAndSettle();
      await tester.runAsync(
        () async => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();
      expect(repo.records.single.value, 80);
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(
        find.byType(ListTile),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byType(ListTile).last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '82');
      await tester.ensureVisible(find.bySemanticsIdentifier('tracking-save'));
      await tester.tap(find.bySemanticsIdentifier('tracking-save'));
      await tester.pumpAndSettle();
      await tester.runAsync(
        () async => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();
      expect(repo.records.single.value, 82);
      await tester.tap(find.bySemanticsIdentifier('tracking-delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Delete'));
      await tester.pumpAndSettle();
      await tester.runAsync(
        () async => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();
      expect(repo.records, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
