import Flutter
import UIKit

@MainActor
final class IphoneDuoPostureBridge: NSObject, FlutterStreamHandler {
  private let registrar: FlutterPluginRegistrar
  private let channel: FlutterMethodChannel
  private let eventChannel: FlutterEventChannel
  private var eventSink: FlutterEventSink?
  private var hingeInteraction: AnyObject?
  private var notificationTokens: [NSObjectProtocol] = []
  private var hingeStatus = "unknown"
  private var hingeAngle: Double?
  private var largestPanelShortSide: CGFloat = 0

  init(registrar: FlutterPluginRegistrar) {
    self.registrar = registrar
    channel = FlutterMethodChannel(
      name: "simple_live/iphone_duo_posture",
      binaryMessenger: registrar.messenger()
    )
    eventChannel = FlutterEventChannel(
      name: "simple_live/iphone_duo_posture_events",
      binaryMessenger: registrar.messenger()
    )
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(FlutterError(
          code: "IPHONE_DUO_POSTURE_UNAVAILABLE",
          message: nil,
          details: nil
        ))
        return
      }
      guard call.method == "getState" else {
        result(FlutterMethodNotImplemented)
        return
      }
      result(self.currentState())
    }
    eventChannel.setStreamHandler(self)
    installNotifications()
  }

  deinit {
    let center = NotificationCenter.default
    notificationTokens.forEach(center.removeObserver)
  }

  func onListen(
    withArguments arguments: Any?,
    eventSink events: @escaping FlutterEventSink
  ) -> FlutterError? {
    eventSink = events
    emitCurrentState()
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    eventSink = nil
    return nil
  }

  private var host: FlutterViewController? {
    registrar.viewController as? FlutterViewController
  }

  private func installNotifications() {
    let center = NotificationCenter.default
    let names: [Notification.Name] = [
      UIApplication.didBecomeActiveNotification,
      UIDevice.orientationDidChangeNotification,
      UIWindow.didBecomeKeyNotification,
      UIWindow.didBecomeVisibleNotification,
    ]
    for name in names {
      let token = center.addObserver(
        forName: name,
        object: nil,
        queue: .main
      ) { [weak self] _ in
        self?.emitCurrentState()
      }
      notificationTokens.append(token)
    }
  }

  private func emitCurrentState() {
    guard eventSink != nil else { return }
    eventSink?(currentState())
  }

  private func currentState() -> [String: Any] {
    var state = layoutState()
    // Split View changes the window bounds, not the size of the inner display.
    // Retain its measurement when the scene moves back to the cover display.
    let split = state["divisionFrame"] != nil
    if (hingeStatus == "fullyOpen" || split),
       let bounds = host?.viewIfLoaded?.window?.windowScene?.screen.bounds {
      largestPanelShortSide = max(largestPanelShortSide, min(bounds.width, bounds.height))
    }
    if largestPanelShortSide > 0 {
      state["largestPanelShortSide"] = Double(largestPanelShortSide)
    }
    return state
  }

  private func layoutState() -> [String: Any] {
    guard #available(iOS 27.1, *),
          let view = host?.viewIfLoaded,
          view.window != nil else {
      return unknownState()
    }

    installHingeInteraction(on: view)

    let regions = view.reservedRegions(kind: .division)
    guard let division = regions.max(by: {
      $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height
    }) else {
      return [
        "supported": true,
        "layoutKind": "singlePane",
        "posture": "flat",
        "divisionAxis": "none",
        "hingeStatus": hingeStatus,
        "hingeAngle": hingeAngle ?? NSNull(),
      ]
    }

    // A closed or fully open hinge has one usable continuous surface. Keep
    // both states on the normal single-pane path even if UIKit still exposes
    // a stale division during the transition animation.
    if hingeStatus == "closed" || hingeStatus == "fullyOpen" {
      return [
        "supported": true,
        "layoutKind": "singlePane",
        "posture": hingeStatus,
        "divisionAxis": "none",
        "hingeStatus": hingeStatus,
        "hingeAngle": hingeAngle ?? NSNull(),
      ]
    }

    let bounds = view.bounds.standardized
    let frame = division.frame.standardized.intersection(bounds)
    guard !frame.isNull, !frame.isEmpty else {
      return unknownState()
    }

    let rects = paneRects(bounds: bounds, division: frame)
    guard let primary = rects.primary, let secondary = rects.secondary else {
      return unknownState()
    }

    // A valid split must leave useful space on both sides. This also keeps
    // transient or unsupported tent-like geometry on the normal single-pane
    // path instead of opening a nearly unusable second pane.
    let minimumPaneDimension: CGFloat = 160
    guard primary.width >= minimumPaneDimension,
          primary.height >= minimumPaneDimension,
          secondary.width >= minimumPaneDimension,
          secondary.height >= minimumPaneDimension else {
      return [
        "supported": true,
        "layoutKind": "singlePane",
        "posture": hingeStatus,
        "divisionAxis": "none",
        "hingeStatus": hingeStatus,
        "hingeAngle": hingeAngle ?? NSNull(),
      ]
    }

    let isHorizontalDivision = frame.width >= frame.height
    return [
      "supported": true,
      // A horizontal hinge creates top and bottom panes. This is the
      // video-first book layout used by the Flutter page.
      "layoutKind": isHorizontalDivision ? "verticalBook" : "horizontalSplit",
      "posture": hingeStatus == "unknown" ? "partiallyOpen" : hingeStatus,
      "divisionAxis": isHorizontalDivision ? "horizontal" : "vertical",
      "divisionFrame": rectToList(frame),
      "primaryPane": rectToList(primary),
      "secondaryPane": rectToList(secondary),
      "hingeStatus": hingeStatus,
      "hingeAngle": hingeAngle ?? NSNull(),
    ]
  }

  private func unknownState() -> [String: Any] {
    [
      "supported": false,
      "layoutKind": "unknown",
      "posture": "unknown",
      "divisionAxis": "none",
      "hingeStatus": hingeStatus,
      "hingeAngle": hingeAngle ?? NSNull(),
    ]
  }

  @available(iOS 27.1, *)
  private func installHingeInteraction(on view: UIView) {
    if hingeInteraction != nil {
      return
    }
    let interaction = UIHingeInteraction { [weak self] _, update in
      guard let self else { return }
      guard let hinge = update.hinge else {
        self.hingeStatus = "unknown"
        self.hingeAngle = nil
        self.emitCurrentState()
        return
      }
      self.hingeStatus = Self.hingeStatusText(hinge.status)
      self.hingeAngle = Double(hinge.angle)
      self.emitCurrentState()
    }
    hingeInteraction = interaction
    view.addInteraction(interaction)
  }

  @available(iOS 27.1, *)
  private static func hingeStatusText(_ status: UIHinge.Status) -> String {
    switch status {
    case .closed:
      return "closed"
    case .fullyOpen:
      return "fullyOpen"
    case .partiallyOpen:
      return "partiallyOpen"
    case .unknown:
      return "unknown"
    @unknown default:
      return "unknown"
    }
  }

  private func paneRects(
    bounds: CGRect,
    division: CGRect
  ) -> (primary: CGRect?, secondary: CGRect?) {
    if division.width >= division.height {
      let top = CGRect(
        x: bounds.minX,
        y: bounds.minY,
        width: bounds.width,
        height: max(0, division.minY - bounds.minY)
      )
      let bottom = CGRect(
        x: bounds.minX,
        y: division.maxY,
        width: bounds.width,
        height: max(0, bounds.maxY - division.maxY)
      )
      return (top.isEmpty ? nil : top, bottom.isEmpty ? nil : bottom)
    }

    let left = CGRect(
      x: bounds.minX,
      y: bounds.minY,
      width: max(0, division.minX - bounds.minX),
      height: bounds.height
    )
    let right = CGRect(
      x: division.maxX,
      y: bounds.minY,
      width: max(0, bounds.maxX - division.maxX),
      height: bounds.height
    )
    return (left.isEmpty ? nil : left, right.isEmpty ? nil : right)
  }

  private func rectToList(_ rect: CGRect) -> [Double] {
    [Double(rect.minX), Double(rect.minY), Double(rect.width), Double(rect.height)]
  }
}
