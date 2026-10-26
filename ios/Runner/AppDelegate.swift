import UIKit
import Flutter
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Required by flutter_local_notifications so foreground notifications
    // are displayed instead of being silently dropped (#312).
    // FlutterAppDelegate already conforms to UNUserNotificationCenterDelegate,
    // so the direct assignment type-checks at compile time. The previous
    // shape used `self as? UNUserNotificationCenterDelegate`, which would
    // silently resolve to nil (and drop foreground notifications) if a
    // future Flutter / plugin reorganisation ever lost the conformance.
    // With the unconditional assignment, that scenario surfaces as a
    // compile error instead.
    UNUserNotificationCenter.current().delegate = self
    // Exclude the documents folder from iCloud backup.
    try! setExcludeFromiCloudBackup(isExcluded: true)
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    HouseholdCloudKitBridge.register(with: engineBridge.pluginRegistry)
    AppleIntelligenceBridge.register(with: engineBridge.pluginRegistry)
    WellnessExportBridge.register(with: engineBridge.pluginRegistry)
    BreakscaleNativeBridge.register(with: engineBridge.pluginRegistry)
    DepthCaptureBridge.register(with: engineBridge.pluginRegistry)
  }
}

private func setExcludeFromiCloudBackup(isExcluded: Bool) throws {
    var fileOrDirectoryURL = try! FileManager.default.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    var values = URLResourceValues()
    values.isExcludedFromBackup = isExcluded
    try fileOrDirectoryURL.setResourceValues(values)
}

// Stable per-profile identities make retries safe even if the process exits
// between a HealthKit save and the encrypted local export ledger write.
import HealthKit

final class WellnessExportBridge {
  private let store = HKHealthStore()
  static func register(with registry: FlutterPluginRegistry) {
    guard let registrar = registry.registrar(forPlugin: "WellnessExportBridge") else { return }
    let bridge = WellnessExportBridge()
    let channel = FlutterMethodChannel(name: "com.opennutritracker/health_export", binaryMessenger: registrar.messenger())
    channel.setMethodCallHandler { call, result in bridge.handle(call, result) }
  }
  private func types(_ domain: String) -> [HKSampleType] {
    switch domain {
    case "weight": return [HKObjectType.quantityType(forIdentifier: .bodyMass)!]
    case "water": return [HKObjectType.quantityType(forIdentifier: .dietaryWater)!]
    case "nutrition": return [HKQuantityTypeIdentifier.dietaryEnergyConsumed,
      .dietaryProtein, .dietaryCarbohydrates, .dietaryFatTotal, .dietaryFiber, .dietarySugar, .dietarySodium].map { HKObjectType.quantityType(forIdentifier: $0)! }
    case "workout": return [HKObjectType.workoutType()]
    default: return []
    }
  }
  private func finish(_ result: @escaping FlutterResult, _ error: Error?) {
    DispatchQueue.main.async {
      if let error = error { result(FlutterError(code: "health-export", message: error.localizedDescription, details: nil)) }
      else { result(nil) }
    }
  }
  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    guard HKHealthStore.isHealthDataAvailable(), let args = call.arguments as? [String: Any] else {
      result(FlutterError(code: "unavailable", message: "Health export is unavailable", details: nil)); return
    }
    if call.method == "authorize" {
      let domains = args["domains"] as? [String] ?? []
      store.requestAuthorization(toShare: Set(domains.flatMap(types)), read: []) { granted, error in
        DispatchQueue.main.async {
          if let error = error { result(FlutterError(code: "health-export", message: error.localizedDescription, details: nil)) }
          else { result(granted) }
        }
      }
      return
    }
    guard let domain = args["domain"] as? String, let id = args["id"] as? String,
          id.hasPrefix("breakscale:"), !types(domain).isEmpty else {
      result(FlutterError(code: "invalid", message: "Invalid export record", details: nil)); return
    }
    if call.method == "delete" {
      let sampleTypes = types(domain)
      let group = DispatchGroup()
      let lock = NSLock()
      var failure: Error?
      for (index, type) in sampleTypes.enumerated() {
        group.enter()
        let syncID = domain == "nutrition" ? "\(id):\(index)" : id
        let predicate = HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeySyncIdentifier, allowedValues: [syncID])
        // HealthKit restricts deletion to objects owned by this app.
        store.deleteObjects(of: type, predicate: predicate) { _, _, error in
          lock.lock(); if let error = error { failure = error }; lock.unlock()
          group.leave()
        }
      }
      group.notify(queue: .main) { self.finish(result, failure) }
      return
    }
    guard call.method == "upsert", let startMs = args["start"] as? NSNumber,
          let version = args["revision"] as? NSNumber else { result(FlutterMethodNotImplemented); return }
    let start = Date(timeIntervalSince1970: startMs.doubleValue / 1000)
    var samples: [HKSample] = []
    var missing: [(HKSampleType, String)] = []
    func metadata(_ syncID: String) -> [String: Any] {
      [HKMetadataKeySyncIdentifier: syncID, HKMetadataKeySyncVersion: version, HKMetadataKeyWasUserEntered: true]
    }
    if domain == "workout" {
      let endTime = Date(timeIntervalSince1970: ((args["end"] as? NSNumber)?.doubleValue ?? startMs.doubleValue) / 1000)
      guard endTime > start else { result(FlutterError(code: "invalid", message: "Invalid duration", details: nil)); return }
      let activityType: HKWorkoutActivityType
      switch args["activity"] as? String {
        case "strength": activityType = .traditionalStrengthTraining
        case "bicycling": activityType = .cycling
        case "running": activityType = .running
        case "dancing": activityType = .dance
        default: activityType = .other
      }
      samples.append(HKWorkout(activityType: activityType, start: start, end: endTime,
        duration: endTime.timeIntervalSince(start),
        totalEnergyBurned: HKQuantity(unit: .kilocalorie(), doubleValue: (args["value"] as? NSNumber)?.doubleValue ?? 0),
        totalDistance: nil, metadata: metadata(id)))
    } else {
      let fields = domain == "nutrition" ? ["energy", "protein", "carbs", "fat", "fiber", "sugar", "sodium"] : ["value"]
      for (index, type) in types(domain).enumerated() {
        if domain == "nutrition" && args[fields[index]] == nil {
          let removed = args["removedFields"] as? [String] ?? []
          // New partial nutrient exports need only their granted quantities.
          // Previously exported fields must be removed, or surface an error
          // for retry if their write authorization has since been revoked.
          if removed.contains(fields[index]) || store.authorizationStatus(for: type) == .sharingAuthorized {
            missing.append((type, "\(id):\(index)"))
          }
          continue
        }
        guard let value = args[fields[index]] as? NSNumber, value.doubleValue.isFinite, value.doubleValue >= 0,
              let quantityType = type as? HKQuantityType else {
          result(FlutterError(code: "invalid", message: "Invalid quantity", details: nil)); return
        }
        let unit: HKUnit = domain == "weight" ? .gramUnit(with: .kilo) :
          domain == "water" ? .liter() : index == 0 ? .kilocalorie() : .gram()
        samples.append(HKQuantitySample(type: quantityType, quantity: HKQuantity(unit: unit, doubleValue: value.doubleValue),
          start: start, end: start, metadata: metadata(domain == "nutrition" ? "\(id):\(index)" : id)))
      }
    }
    let pending = DispatchGroup()
    let failureLock = NSLock()
    var deleteFailure: Error?
    for (type, syncID) in missing {
      pending.enter()
      let predicate = HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeySyncIdentifier, allowedValues: [syncID])
      store.deleteObjects(of: type, predicate: predicate) { _, _, error in
        failureLock.lock(); if let error = error { deleteFailure = error }; failureLock.unlock()
        pending.leave()
      }
    }
    pending.notify(queue: .main) {
      if let error = deleteFailure { self.finish(result, error); return }
      self.store.save(samples) { _, error in self.finish(result, error) }
    }
  }
}
