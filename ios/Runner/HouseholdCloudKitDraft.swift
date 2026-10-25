import CloudKit
import CoreFoundation
import Foundation

/// Offline objects only: no container or network access. Unknown fields are
/// rejected at every nested level before any CKRecord is constructed.
enum HouseholdDraftError: Error { case invalidPayload }

struct HouseholdCloudKitDraft {
    let zoneID: CKRecordZone.ID
    let record: CKRecord
    let templateRecords: [CKRecord]
    let share: CKShare

    init(payload: [String: Any]) throws {
        let version = try Self.integer(payload["schemaVersion"], 1, 2)
        try Self.keys(payload, version == 1
            ? ["schemaVersion", "householdId", "equipment"]
            : ["schemaVersion", "householdId", "equipment", "templates"])
        guard let id = payload["householdId"] as? String, Self.uuid(id),
              let equipment = payload["equipment"] as? [String],
              Set(equipment).count == equipment.count,
              Set(equipment).isSubset(of: ["kitchenScale", "oven", "airFryer"])
        else { throw HouseholdDraftError.invalidPayload }
        let templates = version == 1 ? [] : try Self.list(payload["templates"], 0, 100)
        guard try JSONSerialization.data(withJSONObject: payload).count <= 512 * 1024
        else { throw HouseholdDraftError.invalidPayload }

        var identities = Set<String>()
        // Validate ALL records before constructing even the root.
        for raw in templates {
            let item = try Self.map(raw)
            try Self.validateTemplate(item)
            guard identities.insert(item["id"] as! String).inserted
            else { throw HouseholdDraftError.invalidPayload }
        }
        zoneID = CKRecordZone.ID(
            zoneName: "household-\(id)", ownerName: CKCurrentUserDefaultName)
        record = CKRecord(recordType: "HouseholdEquipment",
                          recordID: CKRecord.ID(recordName: id, zoneID: zoneID))
        record["schemaVersion"] = version as NSNumber
        record["equipment"] = equipment.sorted() as NSArray
        let templateZoneID = zoneID
        templateRecords = try templates.map { raw in
            let item = try Self.map(raw)
            let kind = item["kind"] as! String
            let itemID = item["id"] as! String
            let result = CKRecord(
                recordType: kind == "recipe" ? "HouseholdRecipeTemplate" : "HouseholdRoutineTemplate",
                recordID: CKRecord.ID(recordName: "\(kind)-\(itemID)", zoneID: templateZoneID))
            result["schemaVersion"] = 1 as NSNumber
            result["payload"] = String(
                data: try JSONSerialization.data(withJSONObject: item, options: .sortedKeys),
                encoding: .utf8)! as NSString
            return result
        }
        share = CKShare(recordZoneID: zoneID)
        share.publicPermission = .none
    }

    var preview: [String: Any] {
        [
            "mode": "localOnly", "zoneName": zoneID.zoneName,
            "recordType": record.recordType, "recordCount": 1 + templateRecords.count,
            "publicPermission": "none", "syncEnabled": false
        ]
    }

    private static let nutrients: Set<String> = [
        "energyKcal100", "carbohydrates100", "fat100", "proteins100", "sugars100",
        "saturatedFat100", "fiber100", "monounsaturatedFat100", "polyunsaturatedFat100",
        "transFat100", "cholesterol100", "sodium100", "potassium100", "magnesium100",
        "calcium100", "iron100", "zinc100", "phosphorus100", "vitaminA100",
        "vitaminC100", "vitaminD100", "vitaminB6100", "vitaminB12100", "niacin100"
    ]
    private static let muscles: Set<String> = [
        "chest", "shoulders", "triceps", "biceps", "forearms", "abs", "upperBack",
        "lats", "lowerBack", "glutes", "quadriceps", "hamstrings", "calves", "adductors", "neck"
    ]

    private static func validateTemplate(_ item: [String: Any]) throws {
        try keys(item, ["schemaVersion", "id", "title", "kind", "content"])
        let version = try integer(item["schemaVersion"], 1, 2)
        guard let id = item["id"] as? String, uuid(id),
              let kind = item["kind"] as? String, ["recipe", "routine"].contains(kind),
              try JSONSerialization.data(withJSONObject: item).count <= 256 * 1024
        else { throw HouseholdDraftError.invalidPayload }
        try text(item["title"], 200)
        let content = try map(item["content"])
        if kind == "recipe" {
            try keys(content, ["batchWeightG", "servings", "ingredients"])
            try number(content["batchWeightG"], 0.000001, 1000000)
            if !(content["servings"] is NSNull) {
                _ = try integer(content["servings"], 1, 10000)
            }
            for raw in try list(content["ingredients"], 1, 100) {
                let ingredient = try map(raw)
                var required = ingredient
                required.removeValue(forKey: "estimatedWeightBasis")
                required.removeValue(forKey: "sourceQuantityLine")
                try keys(required, ["name", "brands", "amount", "unit", "grams", "nutrients"])
                if let basis = ingredient["estimatedWeightBasis"], !(basis is NSNull) { try text(basis, 1500) }
                if let source = ingredient["sourceQuantityLine"], !(source is NSNull) { try text(source, 1000) }
                try text(ingredient["name"], 200)
                if !(ingredient["brands"] is NSNull) { try text(ingredient["brands"], 200) }
                try text(ingredient["unit"], 30)
                try number(ingredient["amount"], 0.000001, 1000000)
                try number(ingredient["grams"], 0.000001, 1000000)
                let values = try map(ingredient["nutrients"])
                try keys(values, nutrients)
                for value in values.values where !(value is NSNull) {
                    try number(value, 0, 1000000000)
                }
            }
        } else {
            try keys(content, ["exercises"])
            for raw in try list(content["exercises"], 1, 100) {
                let exercise = try map(raw)
                try keys(exercise, Set(["name", "equipment", "measurement", "loadConvention",
                                    "muscles", "group", "sets"] + (version == 2 ? ["attribution"] : [])))
                if version == 2 && !(exercise["attribution"] is NSNull) {
                    let credit = try map(exercise["attribution"])
                    try keys(credit, ["sourceUrl", "license", "author", "translationLicense", "translationAuthor"])
                    guard let source = credit["sourceUrl"] as? String,
                          source.count <= 500, let url = URL(string: source),
                          url.scheme == "https", url.host == "github.com",
                          url.path.hasPrefix("/rfivesix/OpenExerciseDB/"),
                          let license = credit["license"] as? String,
                          let translated = credit["translationLicense"] as? String,
                          ["CC-BY-SA-3.0", "CC-BY-SA-4.0", "CC0-1.0"].contains(license),
                          ["CC-BY-SA-3.0", "CC-BY-SA-4.0", "CC0-1.0"].contains(translated),
                          let author = credit["author"] as? String, author.utf16.count <= 2000,
                          let translator = credit["translationAuthor"] as? String, translator.utf16.count <= 2000
                    else { throw HouseholdDraftError.invalidPayload }
                }
                try text(exercise["name"], 200)
                try text(exercise["equipment"], 100)
                guard let measurement = exercise["measurement"] as? String,
                      ["weightReps", "bodyweightReps", "assistedReps", "duration", "distance",
                       "weightedDuration", "distanceDuration"]
                        .contains(measurement),
                      let convention = exercise["loadConvention"] as? String,
                      ["total", "perDumbbell", "addedBodyweight", "assistance", "none"]
                        .contains(convention)
                else { throw HouseholdDraftError.invalidPayload }
                if !(exercise["group"] is NSNull) { _ = try integer(exercise["group"], 0, 100) }
                let contributions = try map(exercise["muscles"])
                guard Set(contributions.keys).isSubset(of: muscles)
                else { throw HouseholdDraftError.invalidPayload }
                for value in contributions.values { try number(value, 0, 1) }
                for rawSet in try list(exercise["sets"], 1, 100) {
                    let set = try map(rawSet)
                    try keys(set, ["type", "targetRepsMin", "targetRepsMax", "restSeconds"])
                    guard let type = set["type"] as? String,
                          ["warmup", "working", "drop", "failure"].contains(type)
                    else { throw HouseholdDraftError.invalidPayload }
                    let min = set["targetRepsMin"] is NSNull ? nil :
                        try integer(set["targetRepsMin"], 0, 10000)
                    let max = set["targetRepsMax"] is NSNull ? nil :
                        try integer(set["targetRepsMax"], 0, 10000)
                    if let min = min, let max = max, min > max {
                        throw HouseholdDraftError.invalidPayload
                    }
                    try number(set["restSeconds"], 0, 86400)
                }
            }
        }
    }

    private static func uuid(_ value: String) -> Bool {
        value.range(of: "^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$",
                    options: .regularExpression) != nil
    }
    private static func map(_ value: Any?) throws -> [String: Any] {
        guard let result = value as? [String: Any] else { throw HouseholdDraftError.invalidPayload }
        return result
    }
    private static func keys(_ value: [String: Any], _ allowed: Set<String>) throws {
        guard Set(value.keys) == allowed else { throw HouseholdDraftError.invalidPayload }
    }
    private static func list(_ value: Any?, _ min: Int, _ max: Int) throws -> [Any] {
        guard let result = value as? [Any], result.count >= min, result.count <= max
        else { throw HouseholdDraftError.invalidPayload }
        return result
    }
    private static func text(_ value: Any?, _ max: Int) throws {
        guard let value = value as? String, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              value.utf16.count <= max else { throw HouseholdDraftError.invalidPayload }
    }
    private static func number(_ value: Any?, _ min: Double, _ max: Double) throws {
        guard let value = value as? NSNumber, CFGetTypeID(value) != CFBooleanGetTypeID(),
              value.doubleValue.isFinite, value.doubleValue >= min, value.doubleValue <= max
        else { throw HouseholdDraftError.invalidPayload }
    }
    private static func integer(_ value: Any?, _ min: Int, _ max: Int) throws -> Int {
        try number(value, Double(min), Double(max))
        let value = (value as! NSNumber).doubleValue
        guard value.rounded() == value else { throw HouseholdDraftError.invalidPayload }
        return Int(value)
    }
}

/// Provisioning seam only: returns configuration, never a running engine.
/// Owner uses privateCloudDatabase; invited participant uses sharedCloudDatabase.
@available(iOS 17.0, macOS 14.0, *)
enum HouseholdSyncConfiguration {
    static func make(
        database: CKDatabase,
        state: CKSyncEngine.State.Serialization?,
        delegate: any CKSyncEngineDelegate
    ) throws -> CKSyncEngine.Configuration {
        guard database.databaseScope == .private ||
              database.databaseScope == .shared else {
            throw HouseholdDraftError.invalidPayload
        }
        var configuration = CKSyncEngine.Configuration(
            database: database, stateSerialization: state, delegate: delegate)
        configuration.automaticallySync = false
        return configuration
    }
}
