// Run from app root:
// xcrun swiftc ios/Runner/HouseholdCloudKitDraft.swift \
//   tools/tests/household_cloudkit_draft_test.swift -o /tmp/household-draft-test
// /tmp/household-draft-test
import CloudKit
import Foundation

@main struct HouseholdCloudKitDraftTest {
    static func main() throws {
        let payload: [String: Any] = [
            "schemaVersion": 1,
            "householdId": "3f59edaa-1234-4567-89ab-123456789abc",
            "equipment": ["oven", "kitchenScale"]
        ]
        let wirePayload = try JSONSerialization.jsonObject(
            with: JSONSerialization.data(withJSONObject: payload)) as! [String: Any]
        let draft = try HouseholdCloudKitDraft(payload: wirePayload)
        precondition(draft.share.publicPermission == .none)
        precondition(draft.share.recordID.zoneID == draft.zoneID)
        precondition(Set(draft.record.allKeys()) == ["schemaVersion", "equipment"])
        precondition(draft.preview["syncEnabled"] as? Bool == false)
        for field in ["training", "nutrition", "healthLinks", "weight", "localOwnerId"] {
            var invalid = payload
            invalid[field] = "private"
            do {
                _ = try HouseholdCloudKitDraft(payload: invalid)
                preconditionFailure("Unexpected field accepted")
            } catch HouseholdDraftError.invalidPayload {}
        }
        for (key, value) in [
            ("equipment", ["bodyScale"]), ("schemaVersion", 2),
            ("schemaVersion", true),
            ("householdId", "profile:personal"), ("equipment", ["oven", "oven"])
        ] as [(String, Any)] {
            var invalid = payload
            invalid[key] = value
            do {
                _ = try HouseholdCloudKitDraft(payload: invalid)
                preconditionFailure("Invalid value accepted")
            } catch HouseholdDraftError.invalidPayload {}
        }

        let data = try Data(contentsOf: URL(
            fileURLWithPath: "test/fixture/household_templates.json"))
        let library = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        let prepared = try HouseholdCloudKitDraft(payload: library)
        precondition(prepared.templateRecords.count == 2)
        precondition(prepared.preview["recordCount"] as? Int == 3)
        precondition(Set(prepared.templateRecords.map { $0.recordType }) ==
            ["HouseholdRecipeTemplate", "HouseholdRoutineTemplate"])
        for record in prepared.templateRecords {
            precondition(record.recordID.zoneID == prepared.zoneID)
            precondition(Set(record.allKeys()) == ["schemaVersion", "payload"])
            let text = record["payload"] as! String
            precondition(!text.contains("completedAt") && !text.contains("healthLinks"))
        }
        for path in ["root", "content", "exercise", "set", "ingredient", "nutrients"] {
            var invalid = library
            var templates = invalid["templates"] as! [[String: Any]]
            let index = ["exercise", "set"].contains(path) ? 1 : 0
            var item = templates[index]
            var content = item["content"] as! [String: Any]
            if path == "root" {
                item["profileId"] = "private"
            } else if path == "content" {
                content["healthLinks"] = "private"
            } else if ["exercise", "set"].contains(path) {
                var exercises = content["exercises"] as! [[String: Any]]
                if path == "exercise" {
                    exercises[0]["notes"] = "private"
                } else {
                    var sets = exercises[0]["sets"] as! [[String: Any]]
                    sets[0]["loadKg"] = 100
                    exercises[0]["sets"] = sets
                }
                content["exercises"] = exercises
            } else {
                var ingredients = content["ingredients"] as! [[String: Any]]
                if path == "ingredient" {
                    ingredients[0]["imagePath"] = "private"
                } else {
                    var nutrients = ingredients[0]["nutrients"] as! [String: Any]
                    nutrients["bodyWeight"] = 80
                    ingredients[0]["nutrients"] = nutrients
                }
                content["ingredients"] = ingredients
            }
            item["content"] = content
            templates[index] = item
            invalid["templates"] = templates
            do {
                _ = try HouseholdCloudKitDraft(payload: invalid)
                preconditionFailure("Unexpected nested field accepted at \(path)")
            } catch HouseholdDraftError.invalidPayload {}
        }
        print("CloudKit offline draft: all checks passed")
    }
}
