// Adapted conceptually 2026-10-25 from Train Libre widget/live-activity
// snapshot and deadline handling, GPL-3.0; Breakscale persistence and protocol.
import AppIntents
import Foundation
import ActivityKit

let breakscaleAppGroup = "group.com.maximillianbrain.breakscale"

struct WidgetMetric: Codable, Hashable { let label: String; let value: String }
struct BreakscaleSnapshot: Codable {
    var generatedAt: Double
    var expiresAt: Double
    var sections: [String: [WidgetMetric]]
    var refreshLabel: String
    var title: String
}

@available(iOS 16.2, *)
struct BreakscaleWorkoutAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var exercise: String
        var progress: String
        var restEnd: Date?
        var updatedAt: Date
        var restLabel: String
        var skipLabel: String
        var refreshLabel: String
    }
    let profile: String
    let session: String
    let title: String
}

struct RestCommand: Codable {
    let id: String
    let profile: String
    let session: String
    let expected: Date
    let replacement: Date?
}

enum BreakscaleSharedStore {
    static var container: URL? { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: breakscaleAppGroup) }
    static func snapshot() -> BreakscaleSnapshot? {
        guard let url = container?.appendingPathComponent("snapshot.json"), let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(BreakscaleSnapshot.self, from: data)
    }
    static func readCommands() -> [RestCommand] {
        guard let url = container?.appendingPathComponent("commands.json"),
              FileManager.default.fileExists(atPath: url.path) else { return [] }
        var result: [RestCommand] = []
        let coordinator = NSFileCoordinator()
        coordinator.coordinate(readingItemAt: url, options: [], error: nil) { target in
            result = (try? Data(contentsOf: target)).flatMap { try? JSONDecoder().decode([RestCommand].self, from: $0) } ?? []
        }
        return result
    }
    static func commands(_ transform: ([RestCommand]) -> [RestCommand]) -> [RestCommand] {
        guard let url = container?.appendingPathComponent("commands.json") else { return [] }
        var result: [RestCommand] = []
        let coordinator = NSFileCoordinator()
        coordinator.coordinate(writingItemAt: url, options: .forMerging, error: nil) { target in
            let current = (try? Data(contentsOf: target)).flatMap { try? JSONDecoder().decode([RestCommand].self, from: $0) } ?? []
            result = transform(current)
            if let bytes = try? JSONEncoder().encode(result) {
                try? bytes.write(to: target, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            }
        }
        return result
    }
}

@available(iOS 17.0, *)
struct AdjustRestIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Adjust workout rest"
    static var openAppWhenRun: Bool = false
    @Parameter(title: "Session") var session: String
    @Parameter(title: "Skip") var skip: Bool
    init() {}
    init(session: String, skip: Bool) { self.session = session; self.skip = skip }
    func perform() async throws -> some IntentResult {
        for activity in Activity<BreakscaleWorkoutAttributes>.activities where activity.attributes.session == session {
            var state = activity.content.state
            guard let end = state.restEnd, Date().timeIntervalSince(state.updatedAt) < 8*3600 else { continue }
            let replacement: Date? = skip ? nil : min(max(end, Date()).addingTimeInterval(30), Date().addingTimeInterval(1800))
            let command = RestCommand(id: UUID().uuidString, profile: activity.attributes.profile, session: session, expected: end, replacement: replacement)
            var accepted = false
            _ = BreakscaleSharedStore.commands { existing in
                guard existing.count < 100 else { return existing }
                accepted = true
                return existing + [command]
            }
            guard accepted else { continue }
            NotificationCenter.default.post(name: Notification.Name("BreakscaleRestCommand"), object: nil)
            state.restEnd = replacement
            state.updatedAt = .now
            await activity.update(ActivityContent(state: state, staleDate: Date().addingTimeInterval(8*3600)))
        }
        return .result()
    }
}
