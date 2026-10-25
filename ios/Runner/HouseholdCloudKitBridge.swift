import Flutter
import Foundation

/// No container, entitlements, account access, network calls or invitations.
final class HouseholdCloudKitBridge {
    static func register(with registry: FlutterPluginRegistry) {
        guard let registrar = registry.registrar(
            forPlugin: "HouseholdCloudKitBridge") else { return }
        let channel = FlutterMethodChannel(
            name: "breakscale/household-cloudkit",
            binaryMessenger: registrar.messenger())
        channel.setMethodCallHandler { call, result in
            guard call.method == "previewDraft" else {
                result(FlutterMethodNotImplemented)
                return
            }
            do {
                guard let payload = call.arguments as? [String: Any] else {
                    throw HouseholdDraftError.invalidPayload
                }
                result(try HouseholdCloudKitDraft(payload: payload).preview)
            } catch {
                // Do not expose payloads in logs or error details.
                result(FlutterError(code: "invalidHouseholdDraft",
                                    message: "Unsupported household draft",
                                    details: nil))
            }
        }
    }
}
