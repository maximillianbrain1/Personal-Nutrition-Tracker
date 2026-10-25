import 'dart:convert';
import 'household_template.dart';

/// Explicit non-health scope for the first household sharing slice.
/// No profile IDs, diary records, consumed portions, or personal training data.
enum HouseholdEquipment { kitchenScale, oven, airFryer }

final _uuid = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
);

class HouseholdDraft {
  final String id;
  // Local installation ownership only. CloudKit permissions must eventually
  // come from CKShare.currentUserParticipant, never this token.
  final String localOwnerId;
  final Set<HouseholdEquipment> equipment;
  final List<HouseholdTemplate> templates;

  HouseholdDraft({
    required this.id,
    required this.localOwnerId,
    Set<HouseholdEquipment> equipment = const {},
    List<HouseholdTemplate> templates = const [],
  }) : equipment = Set.unmodifiable(equipment),
       templates = List.unmodifiable(templates) {
    if (!_uuid.hasMatch(id) || !_uuid.hasMatch(localOwnerId)) {
      throw const FormatException('Expected opaque household UUIDs');
    }
    if (templates.length > 100 ||
        templates.map((e) => e.id).toSet().length != templates.length ||
        utf8.encode(jsonEncode(toCloudKitDraft())).length > 512 * 1024) {
      throw const FormatException('Household library limit or duplicate ID');
    }
  }

  HouseholdDraft withEquipment(Set<HouseholdEquipment> value) => HouseholdDraft(
    id: id,
    localOwnerId: localOwnerId,
    equipment: value,
    templates: templates,
  );
  HouseholdDraft withTemplates(List<HouseholdTemplate> value) => HouseholdDraft(
    id: id,
    localOwnerId: localOwnerId,
    equipment: equipment,
    templates: value,
  );

  /// This is the ONLY allowed CloudKit payload. Never accept arbitrary maps,
  /// export archives, personal training records, or HealthKit objects here.
  Map<String, Object> toCloudKitDraft() => {
    'schemaVersion': 2,
    'householdId': id,
    'equipment': (equipment.map((e) => e.name).toList()..sort()),
    'templates': templates.map((e) => e.toJson()).toList(),
  };

  Map<String, Object> toLocalJson() => {
    ...toCloudKitDraft(),
    'localOwnerId': localOwnerId,
  };

  factory HouseholdDraft.fromLocalJson(Map<String, dynamic> json) {
    final version = json['schemaVersion'];
    final keys = {
      'schemaVersion',
      'householdId',
      'equipment',
      'localOwnerId',
      if (version == 2) 'templates',
    };
    if (json.length != keys.length ||
        !json.keys.every(keys.contains) ||
        (version != 1 && version != 2)) {
      throw const FormatException('Unsupported household draft');
    }
    return HouseholdDraft(
      templates: version == 1
          ? const []
          : (json['templates'] as List)
                .map(
                  (e) => HouseholdTemplate.fromJson(
                    Map<String, dynamic>.from(e as Map),
                  ),
                )
                .toList(),
      id: json['householdId'] as String,
      localOwnerId: json['localOwnerId'] as String,
      equipment: (json['equipment'] as List)
          .map((e) => HouseholdEquipment.values.byName(e as String))
          .toSet(),
    );
  }
}
