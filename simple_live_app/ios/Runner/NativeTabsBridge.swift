import Flutter
import UIKit

// Limit the appearance override to UIKit surfaces owned by this session.
// The Flutter host must continue receiving the real system brightness.
@MainActor
final class NativeGlassAppearance {
  static let shared = NativeGlassAppearance()
  private let controllers = NSHashTable<UIViewController>.weakObjects()
  private var style: UIUserInterfaceStyle = .unspecified
  var currentStyle: UIUserInterfaceStyle { style }
  private(set) var highContrast = false
  static let changed = Notification.Name("SimpleLiveGlassAppearanceChanged")

  func track(_ controller: UIViewController) {
    controllers.add(controller)
    controller.overrideUserInterfaceStyle = style
  }

  func update(_ state: [String: Any]) {
    let next: UIUserInterfaceStyle = (state["dark"] as? Bool).map { $0 ? .dark : .light } ?? .unspecified
    let contrast = state["contrast"] as? Bool == true
    guard style != next || highContrast != contrast else { return }
    style = next
    highContrast = contrast
    for controller in controllers.allObjects { controller.overrideUserInterfaceStyle = style }
    NotificationCenter.default.post(name: Self.changed, object: nil)
  }
}

// Keep the storyboard FlutterViewController rooted in its original window.
// Only the transparent tab placeholders participate in UIKit tab transitions.
private final class TabOverlay: UIView {
  weak var tabs: UITabBarController?

  override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
    guard let bar = tabs?.tabBar, !bar.isHidden,
          bar.point(inside: convert(point, to: bar), with: event) else { return nil }
    return super.hitTest(point, with: event)
  }
}

private final class RootTabs: UITabBarController {
  var onLayout: (() -> Void)?

  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    onLayout?()
  }
}

@MainActor
final class NativeTabsBridge: NSObject, UITabBarControllerDelegate {
  // The implicit engine may register plugins before its view is attached.
  private let registrar: FlutterPluginRegistrar
  private var host: FlutterViewController? { registrar.viewController as? FlutterViewController }
  private let channel: FlutterMethodChannel
  private let feedback: FlutterMethodChannel
  private var indicators: [String: (id: Int, view: UIView)] = [:]
  private var overlay: TabOverlay?
  private var tabs: RootTabs?
  private var ids: [String] = []
  private var session: String?
  private var request = 0
  private var version = 0
  private var lastInsets: [Double]?
  private var pendingConfiguration: FlutterResult?

  private static var isSupported: Bool {
    guard #available(iOS 26.0, *) else { return false }
    let idiom = UIDevice.current.userInterfaceIdiom
    return idiom == .phone || idiom == .pad
  }

  init(registrar: FlutterPluginRegistrar) {
    self.registrar = registrar
    feedback = FlutterMethodChannel(name: "simple_live/ios_feedback", binaryMessenger: registrar.messenger())
    channel = FlutterMethodChannel(
      name: "simple_live/ios_tabs", binaryMessenger: registrar.messenger()
    )
    super.init()
    feedback.setMethodCallHandler { [weak self] call, result in
      guard #available(iOS 26.0, *), let self, let data = call.arguments as? [String: Any],
            let token = data["session"] as? String, self.session == token,
            let id = data["id"] as? Int, let kind = data["kind"] as? String else {
        result(false)
        return
      }
      let existing = self.indicators[kind]
      if call.method == "hide" {
        if existing?.id == id {
          self.indicators.removeValue(forKey: kind)?.view.removeFromSuperview()
        }
        result(true)
        return
      }
      guard call.method == "show", let window = self.host?.viewIfLoaded?.window,
            let text = data["message"] as? String else { result(false); return }
      if let existing, existing.id > id { result(true); return }
      let bubble: NativeFeedback
      if existing?.id == id, let view = existing?.view as? NativeFeedback {
        bubble = view
      } else {
        existing?.view.removeFromSuperview()
        bubble = NativeFeedback(loading: kind == "loading")
        self.indicators[kind] = (id, bubble)
      }
      bubble.show(in: window, message: text, bottom: (data["bottom"] as? NSNumber)?.doubleValue ?? 50)
      result(true)
    }
    NotificationCenter.default.addObserver(
      self, selector: #selector(accessibilityChanged),
      name: UIAccessibility.reduceTransparencyStatusDidChangeNotification, object: nil
    )
    if #available(iOS 26.0, *) {
      registrar.register(NativeTopBarFactory(registrar: registrar),
                         withId: "simple_live/ios_top_bar")
    }
    channel.setMethodCallHandler { [weak self] call, result in
      // The settings switch must be discoverable before a session exists.
      if call.method == "isSupported" {
        result(NativeTabsBridge.isSupported)
        return
      }
      guard let self, let args = call.arguments as? [String: Any],
            let token = args["session"] as? String else { result(false); return }
      switch call.method {
      case "configure":
        self.remove()
        NativeGlassAppearance.shared.update(args)
        guard #available(iOS 26.0, *),
              NativeTabsBridge.isSupported,
              let items = args["items"] as? [[String: String]],
              let selected = args["selected"] as? String,
              self.install(token, items, selected, result) else {
          self.remove()
          result(false)
          return
        }
      case "applyState":
        result(self.session == token && self.apply(args))
      case "dispose":
        if self.session == token { self.remove() }
        result(true)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  @objc private func accessibilityChanged() {
    guard let session else { return }
    channel.invokeMethod("accessibilityChanged", arguments: [
      "session": session, "reduceTransparency": UIAccessibility.isReduceTransparencyEnabled
    ])
  }

  @available(iOS 26.0, *)
  private func install(_ token: String, _ items: [[String: String]], _ selected: String,
                       _ result: @escaping FlutterResult) -> Bool {
    let symbols = ["recommend": "house", "follow": "heart",
                   "category": "square.grid.2x2", "user": "person"]
    ids = items.compactMap { $0["id"] }
    guard items.count == symbols.count, Set(ids) == Set(symbols.keys),
          let index = ids.firstIndex(of: selected),
          let host, let view = host.viewIfLoaded, view.window != nil else { return false }

    let tabs = RootTabs()
    NativeGlassAppearance.shared.track(tabs)
    if UIDevice.current.userInterfaceIdiom == .pad {
      // Keep the system bar at the bottom, clear of Flutter's platform picker.
      // Only the transparent tab controller should inherit compact width.
      tabs.traitOverrides.horizontalSizeClass = .compact
    }
    tabs.viewControllers = items.enumerated().map { i, item in
      let page = UIViewController()
      let symbol = symbols[ids[i]]!
      page.tabBarItem = UITabBarItem(title: item["title"], image: UIImage(systemName: symbol),
                                    selectedImage: UIImage(systemName: symbol + ".fill"))
      page.view.backgroundColor = .clear
      page.view.accessibilityElementsHidden = true
      return page
    }
    tabs.selectedIndex = index
    tabs.delegate = self
    let overlay = TabOverlay(frame: foldAwareOverlayFrame(in: view))
    overlay.tabs = tabs
    overlay.isHidden = true
    overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    session = token
    self.tabs = tabs
    self.overlay = overlay
    host.addChild(tabs)
    view.addSubview(overlay)
    tabs.view.backgroundColor = .clear
    tabs.view.frame = overlay.bounds
    tabs.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    overlay.addSubview(tabs.view)
    tabs.didMove(toParent: host)
    // UIKit can attach the bar on a later layout pass. Keep Flutter's bar
    // until the first usable layout. Dart disposes the session on timeout.
    pendingConfiguration = result
    tabs.onLayout = { [weak self] in
      guard let self, self.session == token, let bar = self.tabs?.tabBar,
            bar.window != nil, !bar.isHidden, !bar.bounds.isEmpty,
            let insets = self.layoutInsets(), insets != self.lastInsets else { return }
      self.lastInsets = insets
      if let reply = self.pendingConfiguration {
        self.pendingConfiguration = nil
        self.accessibilityChanged()
        reply(insets)
        return
      }
      self.channel.invokeMethod("layoutChanged", arguments: ["session": token, "insets": insets])
    }
    tabs.view.setNeedsLayout()
    tabs.view.layoutIfNeeded()
    return true
  }

  @available(iOS 26.0, *)
  private func layoutInsets() -> [Double]? {
    guard let tabs, let overlay, let view = host?.viewIfLoaded else { return nil }
    let frame = foldAwareOverlayFrame(in: view)
    if overlay.frame != frame {
      overlay.frame = frame
      tabs.view.frame = overlay.bounds
    }
    let content = tabs.view.convert(tabs.contentLayoutGuide.layoutFrame, to: view)
    let bounds = view.bounds
    guard !content.intersection(bounds).isEmpty else { return nil }
    return [Double(max(0, content.minX - bounds.minX)),
            Double(max(0, bounds.maxX - content.maxX)),
            Double(max(0, bounds.maxY - content.maxY))]
  }

  @available(iOS 26.0, *)
  private func foldAwareOverlayFrame(in view: UIView) -> CGRect {
    let bounds = view.bounds
    guard #available(iOS 27.1, *) else { return bounds }
    guard let division = view.reservedRegions(kind: .division)
      .max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height })
      else { return bounds }
    let frame = division.frame.standardized.intersection(bounds)
    guard !frame.isNull, !frame.isEmpty else {
      return bounds
    }
    if frame.width >= frame.height {
      let bottom = CGRect(
        x: bounds.minX,
        y: frame.maxY,
        width: bounds.width,
        height: max(0, bounds.maxY - frame.maxY)
      )
      return bottom.isEmpty ? bounds : bottom
    }

    let right = CGRect(
      x: frame.maxX,
      y: bounds.minY,
      width: max(0, bounds.maxX - frame.maxX),
      height: bounds.height
    )
    return right.isEmpty ? bounds : right
  }

  private func apply(_ state: [String: Any]) -> Bool {
    guard let tabs, let overlay, let host, let view = host.viewIfLoaded,
          view.window != nil, let revision = state["version"] as? Int,
          let acknowledged = state["request"] as? Int,
          let id = state["selected"] as? String, let index = ids.firstIndex(of: id),
          let visible = state["visible"] as? Bool else { return false }
    guard revision > version else { return true }
    if overlay.superview !== view {
      guard #available(iOS 26.0, *) else { return false }
      tabs.willMove(toParent: nil)
      tabs.removeFromParent()
      host.addChild(tabs)
      overlay.frame = foldAwareOverlayFrame(in: view)
      view.addSubview(overlay)
      tabs.didMove(toParent: host)
      tabs.view.setNeedsLayout()
    }
    guard overlay.window != nil, tabs.tabBar.window != nil else { return false }
    version = revision
    NativeGlassAppearance.shared.update(state)
    if acknowledged >= request && tabs.selectedIndex != index {
      tabs.selectedIndex = index
    }
    if let user = ids.firstIndex(of: "user") {
      tabs.viewControllers?[user].tabBarItem.badgeValue = state["badge"] as? Bool == true ? "" : nil
    }
    overlay.isHidden = !visible
    return true
  }

  func tabBarController(_ tabBarController: UITabBarController, didSelect viewController: UIViewController) {
    guard let session, tabBarController === tabs, overlay?.isHidden == false,
          let index = tabBarController.viewControllers?.firstIndex(of: viewController) else { return }
    request += 1
    channel.invokeMethod("selectIntent", arguments: [
      "session": session, "request": request, "id": ids[index]
    ])
  }

  private func remove() {
    for entry in indicators.values { entry.view.removeFromSuperview() }
    indicators.removeAll()
    NativeGlassAppearance.shared.update([:])
    let pending = pendingConfiguration
    pendingConfiguration = nil
    tabs?.onLayout = nil
    tabs?.delegate = nil
    tabs?.willMove(toParent: nil)
    tabs?.view.removeFromSuperview()
    tabs?.removeFromParent()
    overlay?.removeFromSuperview()
    tabs = nil
    overlay = nil
    session = nil
    lastInsets = nil
    request = 0
    version = 0
    pending?(false)
  }
}

/// SmartDialog owns queueing and dismissal. Draw above presented controllers
/// in the host scene without creating a key window or moving keyboard focus.
@available(iOS 26.0, *)
private final class NativeFeedback: UIView {
  private let bubble = UIVisualEffectView()
  private let label = UILabel()
  private var bottomConstraint: NSLayoutConstraint?

  init(loading: Bool) {
    super.init(frame: .zero)
    isUserInteractionEnabled = loading
    accessibilityViewIsModal = loading
    bubble.layer.cornerRadius = 24
    bubble.clipsToBounds = true
    bubble.translatesAutoresizingMaskIntoConstraints = false
    addSubview(bubble)
    let stack = UIStackView()
    stack.alignment = .center
    stack.spacing = 10
    if loading {
      let spinner = UIActivityIndicatorView(style: .medium)
      spinner.startAnimating()
      stack.addArrangedSubview(spinner)
    }
    label.font = .preferredFont(forTextStyle: .body)
    label.adjustsFontForContentSizeCategory = true
    label.numberOfLines = 5
    label.textAlignment = .center
    stack.addArrangedSubview(label)
    stack.translatesAutoresizingMaskIntoConstraints = false
    bubble.contentView.addSubview(stack)
    let content = bubble.contentView
    let position = loading ? bubble.centerYAnchor.constraint(equalTo: centerYAnchor)
      : bubble.bottomAnchor.constraint(equalTo: bottomAnchor)
    position.priority = .defaultHigh
    if !loading { bottomConstraint = position }
    NSLayoutConstraint.activate([
      position,
      bubble.centerXAnchor.constraint(equalTo: safeAreaLayoutGuide.centerXAnchor),
      bubble.widthAnchor.constraint(lessThanOrEqualTo: safeAreaLayoutGuide.widthAnchor, constant: -36),
      bubble.topAnchor.constraint(greaterThanOrEqualTo: safeAreaLayoutGuide.topAnchor),
      bubble.bottomAnchor.constraint(lessThanOrEqualTo: keyboardLayoutGuide.topAnchor, constant: -6),
      stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
      stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
      stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 14),
      stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -14)
    ])
    for name in [NativeGlassAppearance.changed, UIAccessibility.reduceTransparencyStatusDidChangeNotification] {
      NotificationCenter.default.addObserver(self, selector: #selector(updateMaterial), name: name, object: nil)
    }
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  @objc private func updateMaterial() {
    overrideUserInterfaceStyle = NativeGlassAppearance.shared.currentStyle
    let opaque = UIAccessibility.isReduceTransparencyEnabled || NativeGlassAppearance.shared.highContrast
    bubble.effect = opaque ? nil : UIGlassEffect(style: .regular)
    bubble.backgroundColor = opaque ? .systemBackground : .clear
  }

  func show(in window: UIWindow, message: String, bottom: Double) {
    if superview !== window {
      frame = window.bounds
      autoresizingMask = [.flexibleWidth, .flexibleHeight]
      window.addSubview(self)
      updateMaterial()
    }
    bottomConstraint?.constant = -CGFloat(bottom)
    if label.text != message {
      label.text = message
      UIAccessibility.post(notification: .announcement, argument: message)
    }
  }
}
