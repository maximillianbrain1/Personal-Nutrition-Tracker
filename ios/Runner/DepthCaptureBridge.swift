// Depth-assisted size reference, implemented 2026-10-25 for Breakscale.
// Train Libre DepthScaleCalculator informed the intrinsics/range checks;
// this ARKit capture and user-reviewed portion workflow are app-specific.
import Flutter
import ARKit
import AVFoundation
import UIKit
import CoreImage

final class DepthCaptureBridge {
    static func register(with registry: FlutterPluginRegistry) {
        guard let registrar = registry.registrar(forPlugin: "DepthCaptureBridge") else { return }
        let channel = FlutterMethodChannel(name: "breakscale/depth-capture", binaryMessenger: registrar.messenger())
        channel.setMethodCallHandler { call, result in
            let supported = ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth)
            switch call.method {
            case "capability": result(supported)
            case "capture":
                guard supported else { result(nil); return }
                let labels = call.arguments as? [String: String] ?? [:]
                DispatchQueue.main.async {
                    let root = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.filter { $0.activationState == .foregroundActive }.flatMap { $0.windows }.first { $0.isKeyWindow }?.rootViewController
                    guard var presenter = root else { result(nil); return }
                    while let next = presenter.presentedViewController { presenter = next }
                    let controller = DepthCaptureController(labels: labels, completion: result)
                    let navigation = UINavigationController(rootViewController: controller)
                    navigation.modalPresentationStyle = .fullScreen
                    presenter.present(navigation, animated: true)
                }
            default: result(FlutterMethodNotImplemented)
            }
        }
    }
}
final class DepthCaptureController: UIViewController, ARSessionDelegate {
    let labels: [String: String]
    var completion: FlutterResult?
    let scene = ARSCNView()
    let help = UILabel()
    let capture = UIButton(type: .system)
    init(labels: [String: String], completion: @escaping FlutterResult) { self.labels = labels; self.completion = completion; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .portrait }
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        title = labels["title"]
        navigationItem.leftBarButtonItem = UIBarButtonItem(title: labels["cancel"], style: .plain, target: self, action: #selector(cancel))
        navigationItem.leftBarButtonItem?.accessibilityIdentifier = "depth-native-cancel"
        scene.translatesAutoresizingMaskIntoConstraints = false
        scene.session.delegate = self
        view.addSubview(scene)
        help.text = labels["help"]
        help.textColor = .white
        help.backgroundColor = UIColor.black.withAlphaComponent(0.75)
        help.font = .preferredFont(forTextStyle: .body)
        help.adjustsFontForContentSizeCategory = true
        help.numberOfLines = 0
        help.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(help)
        capture.configuration = .filled()
        capture.setTitle(labels["capture"], for: .normal)
        capture.accessibilityIdentifier = "depth-native-capture"
        capture.addTarget(self, action: #selector(takePhoto), for: .touchUpInside)
        capture.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(capture)
        NSLayoutConstraint.activate([
            scene.topAnchor.constraint(equalTo: view.topAnchor), scene.bottomAnchor.constraint(equalTo: view.bottomAnchor), scene.leadingAnchor.constraint(equalTo: view.leadingAnchor), scene.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            capture.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -20), capture.centerXAnchor.constraint(equalTo: view.centerXAnchor), capture.heightAnchor.constraint(greaterThanOrEqualToConstant: 48),
            help.bottomAnchor.constraint(equalTo: capture.topAnchor, constant: -16), help.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20), help.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
        ])
        NotificationCenter.default.addObserver(self, selector: #selector(cancel), name: UIApplication.didEnterBackgroundNotification, object: nil)
        AVCaptureDevice.requestAccess(for: .video) { granted in
            DispatchQueue.main.async {
                guard self.completion != nil else { return }
                guard granted else { self.finish(nil); return }
                let configuration = ARWorldTrackingConfiguration()
                configuration.frameSemantics = .sceneDepth
                self.scene.session.run(configuration)
            }
        }
    }
    deinit { NotificationCenter.default.removeObserver(self) }
    override func viewWillDisappear(_ animated: Bool) { super.viewWillDisappear(animated); scene.session.pause() }
    @objc func cancel() { finish(nil) }
    func finish(_ value: Any?) {
        guard let result = completion else { return }
        completion = nil
        scene.session.pause()
        dismiss(animated: true) { result(value) }
    }
    func session(_ session: ARSession, didFailWithError error: Error) { DispatchQueue.main.async { self.finish(nil) } }
    @objc func takePhoto() {
        guard let frame = scene.session.currentFrame, let depth = frame.sceneDepth else { help.text = labels["unavailable"]; return }
        let buffer = depth.depthMap
        let confidence = depth.confidenceMap
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        if let confidence = confidence { CVPixelBufferLockBaseAddress(confidence, .readOnly) }
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly); if let confidence = confidence { CVPixelBufferUnlockBaseAddress(confidence, .readOnly) } }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { help.text = labels["unavailable"]; return }
        let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer), stride = CVPixelBufferGetBytesPerRow(buffer) / MemoryLayout<Float32>.size
        let values = base.assumingMemoryBound(to: Float32.self)
        let confidenceBase = confidence.flatMap { CVPixelBufferGetBaseAddress($0) }?.assumingMemoryBound(to: UInt8.self)
        let confidenceStride = confidence.map { CVPixelBufferGetBytesPerRow($0) } ?? 0
        var centre: [Float32] = [], border: [Float32] = []
        var attempted = 0
        for y in height/5..<height*4/5 {
            for x in width/5..<width*4/5 {
                let central = x >= width*2/5 && x < width*3/5 && y >= height*2/5 && y < height*3/5
                if central { attempted += 1 }
                let value = values[y*stride+x]
                guard value.isFinite, value >= 0.15, value <= 1.2, confidenceBase.map({ $0[y*confidenceStride+x] >= 2 }) ?? true else { continue }
                if central { centre.append(value) }
                else if x < width/4 || x > width*3/4 || y < height/4 || y > height*3/4 { border.append(value) }
            }
        }
        let ratio = Double(centre.count)/Double(max(attempted,1))
        guard ratio >= 0.5, !centre.isEmpty else { help.text = labels["unavailable"]; return }
        centre.sort(); border.sort()
        let distance = Double(centre[centre.count/2])
        let intrinsics = frame.camera.intrinsics
        let image = frame.capturedImage
        let imageWidth = CVPixelBufferGetWidth(image), imageHeight = CVPixelBufferGetHeight(image)
        let frameWidth = distance*100*Double(imageHeight)/Double(intrinsics.columns.1.y)
        let frameHeight = distance*100*Double(imageWidth)/Double(intrinsics.columns.0.x)
        let ciImage = CIImage(cvPixelBuffer: image).oriented(.right)
        let jpeg = CIContext().createCGImage(ciImage, from: ciImage.extent).flatMap { UIImage(cgImage: $0).jpegData(compressionQuality: 0.82) }
        guard let jpeg = jpeg, frameWidth.isFinite, frameHeight.isFinite else { help.text = labels["unavailable"]; return }
        var payload: [String: Any] = ["bytes": FlutterStandardTypedData(bytes: jpeg), "widthCm": frameWidth, "heightCm": frameHeight, "distanceCm": distance*100, "validFraction": ratio]
        // A suggested height is offered only near a top-down view and remains
        // explicitly editable: the surrounding samples may belong to a bowl.
        if abs(frame.camera.transform.columns.2.y) > 0.96, border.count > 20 {
            let suggested = (Double(border[border.count/2])-distance)*100
            if suggested >= 0.1 && suggested <= 20 { payload["suggestedHeightCm"] = suggested }
        }
        finish(payload)
    }
}
