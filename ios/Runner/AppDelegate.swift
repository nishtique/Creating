import Flutter
import UIKit
import RoomPlan
import simd

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "LidarScannerPlugin") {
      LidarScannerPlugin.register(with: registrar)
    }
  }
}

/// Bridges Apple RoomPlan (LiDAR room capture) to Flutter.
///
/// Channel `floor_plan/lidar`:
/// - `isSupported` -> Bool: true on devices with a LiDAR sensor.
/// - `scan` -> Map or nil: presents the capture screen and returns walls and
///   openings in metres, in a top-down x/z plane. nil if cancelled.
class LidarScannerPlugin: NSObject, FlutterPlugin {
  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "floor_plan/lidar", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(LidarScannerPlugin(), channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "isSupported":
      result(RoomCaptureSession.isSupported)
    case "scan":
      guard RoomCaptureSession.isSupported else {
        result(FlutterError(code: "unsupported", message: "This device has no LiDAR sensor.", details: nil))
        return
      }
      guard let top = LidarScannerPlugin.topViewController() else {
        result(FlutterError(code: "no_view", message: "No screen to present the scanner on.", details: nil))
        return
      }
      let vc = RoomScanViewController()
      vc.completion = { data in result(data) }
      vc.modalPresentationStyle = .fullScreen
      top.present(vc, animated: true)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  static func topViewController() -> UIViewController? {
    let window = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap { $0.windows }
      .first { $0.isKeyWindow }
    var top = window?.rootViewController
    while let presented = top?.presentedViewController { top = presented }
    return top
  }
}

/// Full-screen RoomPlan capture with Cancel / Done buttons.
class RoomScanViewController: UIViewController, RoomCaptureViewDelegate, RoomCaptureSessionDelegate {
  var completion: ((Any?) -> Void)?
  private var captureView: RoomCaptureView!
  private var finished = false

  override func viewDidLoad() {
    super.viewDidLoad()
    captureView = RoomCaptureView(frame: view.bounds)
    captureView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    captureView.delegate = self
    view.addSubview(captureView)

    let cancel = UIButton(type: .system, primaryAction: UIAction(title: "Cancel") { [weak self] _ in
      self?.cancelTapped()
    })
    let done = UIButton(type: .system, primaryAction: UIAction(title: "Done") { [weak self] _ in
      self?.captureView.captureSession.stop()
    })
    for b in [cancel, done] {
      b.translatesAutoresizingMaskIntoConstraints = false
      b.titleLabel?.font = .boldSystemFont(ofSize: 18)
      b.backgroundColor = UIColor.systemBackground.withAlphaComponent(0.8)
      b.layer.cornerRadius = 10
      b.contentEdgeInsets = UIEdgeInsets(top: 8, left: 16, bottom: 8, right: 16)
      view.addSubview(b)
    }
    NSLayoutConstraint.activate([
      cancel.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 16),
      cancel.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 16),
      done.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16),
      done.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 16),
    ])
  }

  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    captureView.captureSession.run(configuration: RoomCaptureSession.Configuration())
  }

  private func cancelTapped() {
    captureView.captureSession.stop()
    finish(nil)
  }

  private func finish(_ data: Any?) {
    guard !finished else { return }
    finished = true
    dismiss(animated: true) { self.completion?(data) }
  }

  // Let RoomPlan process the raw scan into a CapturedRoom.
  func captureView(shouldPresent roomDataForProcessing: CapturedRoomData, error: Error?) -> Bool {
    return !finished
  }

  func captureView(didPresent processedResult: CapturedRoom, error: Error?) {
    if let error = error {
      dismiss(animated: true) {
        self.completion?(FlutterError(code: "scan_failed", message: error.localizedDescription, details: nil))
      }
      finished = true
      return
    }
    finish(Self.export(processedResult))
  }

  /// Flattens the 3D room into top-down wall segments and openings.
  static func export(_ room: CapturedRoom) -> [String: Any] {
    func position(_ s: CapturedRoom.Surface) -> simd_float3 {
      let c = s.transform.columns.3
      return simd_float3(c.x, c.y, c.z)
    }
    func xAxis(_ s: CapturedRoom.Surface) -> simd_float3 {
      let c = s.transform.columns.0
      return simd_normalize(simd_float3(c.x, c.y, c.z))
    }

    let floorY = room.walls.map { position($0).y - $0.dimensions.y / 2 }.min() ?? 0
    let ceiling = room.walls.map { $0.dimensions.y }.max() ?? 0

    let walls: [[String: Double]] = room.walls.map { w in
      let p = position(w), a = xAxis(w), half = w.dimensions.x / 2
      let s = p - a * half, e = p + a * half
      return ["x1": Double(s.x), "z1": Double(s.z), "x2": Double(e.x), "z2": Double(e.z),
              "height": Double(w.dimensions.y)]
    }

    func openings(_ list: [CapturedRoom.Surface], _ type: String) -> [[String: Any]] {
      list.map { o in
        let p = position(o)
        return ["type": type, "x": Double(p.x), "z": Double(p.z),
                "width": Double(o.dimensions.x), "height": Double(o.dimensions.y),
                "sill": Double(max(0, p.y - o.dimensions.y / 2 - floorY))]
      }
    }

    return [
      "ceiling": Double(ceiling),
      "walls": walls,
      "openings": openings(room.doors, "door") + openings(room.windows, "window")
        + openings(room.openings, "opening"),
    ]
  }
}
