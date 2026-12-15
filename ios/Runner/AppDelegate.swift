import Flutter
import UIKit
import ARKit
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
/// - `supportsWholeHouse` -> Bool: true on iOS 17+ (multi-room capture).
/// - `scan` {wholeHouse: Bool} -> Map or nil: presents the capture screen and
///   returns `{"rooms": [...]}`. Each room has walls, openings and objects in
///   metres in one shared top-down x/z plane, plus RoomPlan's section labels.
///   nil if cancelled.
class LidarScannerPlugin: NSObject, FlutterPlugin {
  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "floor_plan/lidar", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(LidarScannerPlugin(), channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "isSupported":
      result(RoomCaptureSession.isSupported)
    case "supportsWholeHouse":
      if #available(iOS 17.0, *) {
        result(RoomCaptureSession.isSupported)
      } else {
        result(false)
      }
    case "scan":
      guard RoomCaptureSession.isSupported else {
        result(FlutterError(code: "unsupported", message: "This device has no LiDAR sensor.", details: nil))
        return
      }
      guard let top = LidarScannerPlugin.topViewController() else {
        result(FlutterError(code: "no_view", message: "No screen to present the scanner on.", details: nil))
        return
      }
      let args = call.arguments as? [String: Any]
      var wholeHouse = (args?["wholeHouse"] as? Bool) ?? false
      if #unavailable(iOS 17.0) { wholeHouse = false }
      let vc = RoomScanViewController(wholeHouse: wholeHouse)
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

/// Full-screen RoomPlan capture. In whole-house mode one AR session keeps
/// running while the person walks room to room, so every room shares the
/// same coordinates; RoomPlan's StructureBuilder then merges them.
class RoomScanViewController: UIViewController, RoomCaptureViewDelegate {
  var completion: ((Any?) -> Void)?
  private let wholeHouse: Bool
  private var captureView: RoomCaptureView!
  private var rooms: [CapturedRoom] = []
  private var finishing = false
  private var cancelled = false
  private var done = false
  private let status = UILabel()
  private var nextButton: UIButton?

  init(wholeHouse: Bool) {
    self.wholeHouse = wholeHouse
    super.init(nibName: nil, bundle: nil)
  }

  required init?(coder: NSCoder) {
    wholeHouse = false
    super.init(coder: coder)
  }

  override func viewDidLoad() {
    super.viewDidLoad()
    if #available(iOS 17.0, *), wholeHouse {
      captureView = RoomCaptureView(frame: view.bounds, arSession: ARSession())
    } else {
      captureView = RoomCaptureView(frame: view.bounds)
    }
    captureView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    captureView.delegate = self
    view.addSubview(captureView)

    let cancel = makeButton("Cancel") { [weak self] in self?.cancelTapped() }
    let finish = makeButton("Done") { [weak self] in self?.finishTapped() }
    var constraints = [
      cancel.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 16),
      cancel.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 16),
      finish.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16),
      finish.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 16),
    ]
    if wholeHouse {
      let next = makeButton("Next room") { [weak self] in self?.nextRoomTapped() }
      nextButton = next
      constraints += [
        next.centerXAnchor.constraint(equalTo: view.centerXAnchor),
        next.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -24),
      ]
      status.translatesAutoresizingMaskIntoConstraints = false
      status.font = .boldSystemFont(ofSize: 16)
      status.textAlignment = .center
      status.backgroundColor = UIColor.systemBackground.withAlphaComponent(0.8)
      status.layer.cornerRadius = 8
      status.clipsToBounds = true
      view.addSubview(status)
      constraints += [
        status.centerXAnchor.constraint(equalTo: view.centerXAnchor),
        status.centerYAnchor.constraint(equalTo: cancel.centerYAnchor),
      ]
      updateStatus()
    }
    NSLayoutConstraint.activate(constraints)
  }

  private func makeButton(_ title: String, _ action: @escaping () -> Void) -> UIButton {
    var config = UIButton.Configuration.filled()
    config.title = title
    config.cornerStyle = .large
    let b = UIButton(configuration: config, primaryAction: UIAction { _ in action() })
    b.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(b)
    return b
  }

  private func updateStatus() {
    status.text = "  Room \(rooms.count + 1)  ·  \(rooms.count) scanned  "
  }

  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    captureView.captureSession.run(configuration: RoomCaptureSession.Configuration())
  }

  private func stopKeepingAR() {
    if #available(iOS 17.0, *), wholeHouse {
      captureView.captureSession.stop(pauseARSession: false)
    } else {
      captureView.captureSession.stop()
    }
  }

  private func cancelTapped() {
    cancelled = true
    captureView.captureSession.stop()
    finish(nil)
  }

  private func nextRoomTapped() {
    nextButton?.isEnabled = false
    status.text = "  Saving room \(rooms.count + 1)…  "
    stopKeepingAR()
  }

  private func finishTapped() {
    finishing = true
    nextButton?.isEnabled = false
    status.text = "  Building plan…  "
    captureView.captureSession.stop()
  }

  private func finish(_ data: Any?) {
    guard !done else { return }
    done = true
    dismiss(animated: true) { self.completion?(data) }
  }

  // Let RoomPlan process each raw scan into a CapturedRoom.
  func captureView(shouldPresent roomDataForProcessing: CapturedRoomData, error: Error?) -> Bool {
    return !cancelled
  }

  func captureView(didPresent processedResult: CapturedRoom, error: Error?) {
    if cancelled { return }
    if error == nil { rooms.append(processedResult) }
    if !finishing && wholeHouse {
      // Straight on to the next room, in the same AR session.
      updateStatus()
      nextButton?.isEnabled = true
      captureView.captureSession.run(configuration: RoomCaptureSession.Configuration())
      return
    }
    guard !rooms.isEmpty else {
      let message = error?.localizedDescription ?? "Nothing was captured."
      done = true
      dismiss(animated: true) {
        self.completion?(FlutterError(code: "scan_failed", message: message, details: nil))
      }
      return
    }
    if #available(iOS 17.0, *), wholeHouse, rooms.count > 1 {
      let captured = rooms
      Task { @MainActor in
        // Merge the rooms so shared walls line up; fall back to the raw
        // rooms (already in one coordinate space) if merging fails.
        var merged = captured
        if let structure = try? await StructureBuilder(options: [.beautifyObjects])
          .capturedStructure(from: captured) {
          merged = structure.rooms
        }
        self.finish(["rooms": merged.map { Self.export($0) }])
      }
    } else {
      finish(["rooms": rooms.map { Self.export($0) }])
    }
  }

  /// Flattens one room into top-down walls, openings and objects.
  static func export(_ room: CapturedRoom) -> [String: Any] {
    func position(_ t: simd_float4x4) -> simd_float3 {
      simd_float3(t.columns.3.x, t.columns.3.y, t.columns.3.z)
    }
    func xAxis(_ t: simd_float4x4) -> simd_float3 {
      simd_normalize(simd_float3(t.columns.0.x, t.columns.0.y, t.columns.0.z))
    }
    /// Heading of the object's x axis on the plan, in degrees.
    func yaw(_ t: simd_float4x4) -> Double {
      let a = xAxis(t)
      return Double(atan2(a.z, a.x)) * 180 / .pi
    }

    let floorY = room.walls.map { position($0.transform).y - $0.dimensions.y / 2 }.min() ?? 0
    let ceiling = room.walls.map { $0.dimensions.y }.max() ?? 0

    let walls: [[String: Double]] = room.walls.map { w in
      let p = position(w.transform), a = xAxis(w.transform), half = w.dimensions.x / 2
      let s = p - a * half, e = p + a * half
      return ["x1": Double(s.x), "z1": Double(s.z), "x2": Double(e.x), "z2": Double(e.z),
              "height": Double(w.dimensions.y)]
    }

    func openings(_ list: [CapturedRoom.Surface], _ type: String) -> [[String: Any]] {
      list.map { o in
        let p = position(o.transform)
        return ["type": type, "x": Double(p.x), "z": Double(p.z),
                "width": Double(o.dimensions.x), "height": Double(o.dimensions.y),
                "sill": Double(max(0, p.y - o.dimensions.y / 2 - floorY))]
      }
    }

    let objects: [[String: Any]] = room.objects.map { o in
      let p = position(o.transform)
      return ["category": String(describing: o.category), "x": Double(p.x), "z": Double(p.z),
              "width": Double(o.dimensions.x), "depth": Double(o.dimensions.z),
              "yaw": yaw(o.transform)]
    }

    var labels: [String] = []
    if #available(iOS 17.0, *) {
      labels = room.sections.map { String(describing: $0.label) }
    }

    return [
      "ceiling": Double(ceiling),
      "labels": labels,
      "walls": walls,
      "openings": openings(room.doors, "door") + openings(room.windows, "window")
        + openings(room.openings, "opening"),
      "objects": objects,
    ]
  }
}
