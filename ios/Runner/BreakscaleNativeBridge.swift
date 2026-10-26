import Flutter
import WidgetKit
import ActivityKit

final class BreakscaleNativeBridge {
    private var observer: NSObjectProtocol?
    deinit { if let observer = observer { NotificationCenter.default.removeObserver(observer) } }
    static func register(with registry: FlutterPluginRegistry) {
        guard let registrar = registry.registrar(forPlugin: "BreakscaleNativeBridge") else { return }
        let bridge = BreakscaleNativeBridge()
        let channel = FlutterMethodChannel(name: "breakscale/native-surfaces", binaryMessenger: registrar.messenger())
        bridge.observer = NotificationCenter.default.addObserver(forName: Notification.Name("BreakscaleRestCommand"), object: nil, queue: .main) { _ in channel.invokeMethod("changed", arguments: nil) }
        channel.setMethodCallHandler { call, result in bridge.handle(call, result: result) }
    }
    private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "capability":
            var live = false
            var widgets = false
            if #available(iOS 17.0, *) { widgets = true; live = ActivityAuthorizationInfo().areActivitiesEnabled }
            result(["group": BreakscaleSharedStore.container != nil, "live": live, "widgets": widgets])
        case "inspect":
            let snapshot = BreakscaleSharedStore.container.flatMap { try? Data(contentsOf: $0.appendingPathComponent("snapshot.json")) }.flatMap { String(data: $0, encoding: .utf8) }
            var activities: [[String: Any]] = []
            if #available(iOS 16.2, *) {
                activities = Activity<BreakscaleWorkoutAttributes>.activities.map {
                    ["session": $0.attributes.session, "profile": $0.attributes.profile, "exercise": $0.content.state.exercise,
                     "restEnd": ($0.content.state.restEnd.map { $0.timeIntervalSince1970 * 1000 } as Any?) ?? NSNull()]
                }
            }
            result(["snapshot": snapshot as Any? ?? NSNull(), "activities": activities])
        case "restAction":
            guard #available(iOS 17.0, *), let args = call.arguments as? [String: Any], let session = args["session"] as? String else { result(nil); return }
            Task { @MainActor in
                do { _ = try await AdjustRestIntent(session: session, skip: args["skip"] as? Bool ?? false).perform(); result(nil) }
                catch { result(FlutterError(code: "rest-action", message: error.localizedDescription, details: nil)) }
            }
        case "commands":
            result(BreakscaleSharedStore.commands { $0 }.map { command in
                ["id": command.id, "profile": command.profile, "session": command.session,
                 "expected": command.expected.timeIntervalSince1970 * 1000,
                 "replacement": (command.replacement.map { $0.timeIntervalSince1970 * 1000 } as Any?) ?? NSNull()]
            })
        case "ack":
            let ids = Set(call.arguments as? [String] ?? [])
            _ = BreakscaleSharedStore.commands { $0.filter { !ids.contains($0.id) } }
            result(nil)
        case "clear":
            if let url = BreakscaleSharedStore.container?.appendingPathComponent("snapshot.json") { try? FileManager.default.removeItem(at: url) }
            _ = BreakscaleSharedStore.commands { _ in [] }
            WidgetCenter.shared.reloadAllTimelines()
            Task { @MainActor in
                if #available(iOS 16.2, *) { for activity in Activity<BreakscaleWorkoutAttributes>.activities { await activity.end(nil, dismissalPolicy: .immediate) } }
                result(nil)
            }
        case "publish":
            guard let args = call.arguments as? [String: Any],
                  let snapshot = args["snapshot"] as? String,
                  let bytes = snapshot.data(using: .utf8),
                  let url = BreakscaleSharedStore.container?.appendingPathComponent("snapshot.json") else {
                result(FlutterError(code: "app-group-unavailable", message: "App Group is unavailable", details: nil)); return
            }
            do {
                _ = try JSONDecoder().decode(BreakscaleSnapshot.self, from: bytes)
                try bytes.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                WidgetCenter.shared.reloadAllTimelines()
            } catch { result(FlutterError(code: "widget-write", message: error.localizedDescription, details: nil)); return }
            Task { @MainActor in
                if #available(iOS 16.2, *) {
                    let session = args["workout"] as? [String: Any]
                    let profile = args["profile"] as? String ?? ""
                    let id = session?["id"] as? String
                    for activity in Activity<BreakscaleWorkoutAttributes>.activities where activity.attributes.profile != profile || activity.attributes.session != id {
                        await activity.end(nil, dismissalPolicy: .immediate)
                    }
                    if let session = session, let id = id, ActivityAuthorizationInfo().areActivitiesEnabled {
                        let state = BreakscaleWorkoutAttributes.ContentState(
                            exercise: session["exercise"] as? String ?? "", progress: session["progress"] as? String ?? "",
                            restEnd: (session["restEnd"] as? Double).map { Date(timeIntervalSince1970: $0 / 1000) }, updatedAt: Date(),
                            restLabel: session["restLabel"] as? String ?? "", skipLabel: session["skipLabel"] as? String ?? "",
                            refreshLabel: session["refreshLabel"] as? String ?? "")
                        let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(8*3600))
                        if let current = Activity<BreakscaleWorkoutAttributes>.activities.first(where: { $0.attributes.session == id && $0.attributes.profile == profile }) {
                            await current.update(content)
                        } else {
                            do { _ = try Activity.request(attributes: BreakscaleWorkoutAttributes(profile: profile, session: id, title: session["title"] as? String ?? "Breakscale"), content: content, pushType: nil) }
                            catch { result(FlutterError(code: "live-activity", message: error.localizedDescription, details: nil)); return }
                        }
                    }
                }
                result(nil)
            }
        default: result(FlutterMethodNotImplemented)
        }
    }
}
