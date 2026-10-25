import 'dart:convert';
import 'package:collection/collection.dart';

import 'package:hive_ce/hive.dart';
import 'package:synchronized/synchronized.dart';
import 'package:uuid/uuid.dart';
import '../domain/household_draft.dart';
import '../domain/household_template.dart';

/// Separate encrypted global box. No access to profile or health repositories.
/// Creating/updating a draft is local only; it cannot enable CloudKit.
class HouseholdDraftStore {
  final Box<String> _box;
  final _lock = Lock();
  HouseholdDraftStore(this._box);

  HouseholdDraft? read() {
    final raw = _box.get('draft');
    return raw == null
        ? null
        : HouseholdDraft.fromLocalJson(
            Map<String, dynamic>.from(jsonDecode(raw) as Map),
          );
  }

  Future<HouseholdDraft> create() => _lock.synchronized(() async {
    final existing = read();
    if (existing != null) return existing;
    final draft = HouseholdDraft(
      id: const Uuid().v4(),
      localOwnerId: const Uuid().v4(),
    );
    await _box.put('draft', jsonEncode(draft.toLocalJson()));
    return draft;
  });

  Future<HouseholdDraft> setEquipment({
    required String localOwnerId,
    required Set<HouseholdEquipment> equipment,
  }) => _lock.synchronized(() async {
    final draft = read();
    if (draft == null || draft.localOwnerId != localOwnerId) {
      throw StateError('Only the local draft owner can edit this draft');
    }
    final updated = draft.withEquipment(equipment);
    await _box.put('draft', jsonEncode(updated.toLocalJson()));
    return updated;
  });

  Future<HouseholdDraft> addTemplate({
    required String localOwnerId,
    required HouseholdTemplate template,
  }) => _lock.synchronized(() async {
    final draft = _owned(localOwnerId);
    final sameId = draft.templates
        .where((e) => e.id == template.id)
        .firstOrNull;
    if (sameId != null) {
      if (!const DeepCollectionEquality().equals(
        sameId.toJson(),
        template.toJson(),
      )) {
        throw const FormatException(
          'Conflicting template; keep both as new copies',
        );
      }
      return draft;
    }
    final updated = draft.withTemplates([...draft.templates, template]);
    await _box.put('draft', jsonEncode(updated.toLocalJson()));
    return updated;
  });

  Future<HouseholdDraft> removeTemplate({
    required String localOwnerId,
    required String id,
  }) => _lock.synchronized(() async {
    final draft = _owned(localOwnerId);
    final updated = draft.withTemplates(
      draft.templates.where((e) => e.id != id).toList(),
    );
    await _box.put('draft', jsonEncode(updated.toLocalJson()));
    return updated;
  });

  HouseholdDraft _owned(String owner) {
    final draft = read();
    if (draft == null || draft.localOwnerId != owner) {
      throw StateError('Only the local draft owner can edit this draft');
    }
    return draft;
  }

  Future<void> delete({required String localOwnerId}) =>
      _lock.synchronized(() async {
        final draft = read();
        if (draft == null) return;
        if (draft.localOwnerId != localOwnerId) {
          throw StateError('Only the local draft owner can delete this draft');
        }
        await _box.delete('draft');
      });
}
