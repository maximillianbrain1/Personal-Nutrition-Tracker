import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/features/household_sharing/data/household_cloudkit_bridge.dart';
import 'package:opennutritracker/features/household_sharing/data/household_draft_store.dart';
import 'package:opennutritracker/features/household_sharing/domain/household_draft.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late Box<String> box;
  late HouseholdDraftStore store;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('household-draft-');
    Hive.init(directory.path);
    box = await Hive.openBox<String>(
      'draft',
      encryptionCipher: HiveAesCipher(List.generate(32, (i) => i)),
    );
    store = HouseholdDraftStore(box);
  });
  tearDown(() async {
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(HouseholdCloudKitBridge.channel, null);
    await Hive.close();
    await directory.delete(recursive: true);
  });

  test('creation is idempotent; owner controls edits and deletion', () async {
    final drafts = await Future.wait([store.create(), store.create()]);
    expect(drafts[0].toLocalJson(), drafts[1].toLocalJson());
    final draft = drafts.first;
    await expectLater(
      store.setEquipment(
        localOwnerId: 'wrong',
        equipment: {HouseholdEquipment.oven},
      ),
      throwsStateError,
    );
    final updated = await store.setEquipment(
      localOwnerId: draft.localOwnerId,
      equipment: {HouseholdEquipment.kitchenScale},
    );
    expect(updated.equipment, {HouseholdEquipment.kitchenScale});
    await box.close();
    box = await Hive.openBox<String>(
      'draft',
      encryptionCipher: HiveAesCipher(List.generate(32, (i) => i)),
    );
    store = HouseholdDraftStore(box);
    expect(store.read()!.toLocalJson(), updated.toLocalJson());
    await expectLater(store.delete(localOwnerId: 'wrong'), throwsStateError);
    await store.delete(localOwnerId: draft.localOwnerId);
    expect(store.read(), isNull);
  });

  test(
    'cloud projection omits local owner; rejects unknown local fields',
    () async {
      final draft = await store.create();
      expect(draft.toCloudKitDraft().keys.toSet(), {
        'schemaVersion',
        'householdId',
        'equipment',
        'templates',
      });
      for (final field in [
        'nutrition',
        'training',
        'healthLinks',
        'weight',
        'profileId',
        'notes',
        'intakes',
      ]) {
        expect(
          () => HouseholdDraft.fromLocalJson({
            ...draft.toLocalJson(),
            field: 'private',
          }),
          throwsFormatException,
        );
      }
      expect(
        jsonEncode(draft.toCloudKitDraft()),
        isNot(contains(draft.localOwnerId)),
      );
    },
  );

  test('iOS bridge sends only typed allowlisted projection', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final draft = await store.create();
    MethodCall? received;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(HouseholdCloudKitBridge.channel, (
          call,
        ) async {
          received = call;
          return {'mode': 'localOnly', 'syncEnabled': false};
        });
    final result = await HouseholdCloudKitBridge().preview(draft);
    expect(received!.method, 'previewDraft');
    expect(received!.arguments, draft.toCloudKitDraft());
    expect(result['syncEnabled'], false);
  });

  test('Android has an explicit local-only fallback', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(await HouseholdCloudKitBridge().preview(await store.create()), {
      'mode': 'localOnly',
      'reason': 'unsupportedPlatform',
    });
  });
}
