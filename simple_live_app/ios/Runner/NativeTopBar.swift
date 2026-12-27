import Flutter
import UIKit

extension UIColor {
  convenience init?(appRGB value: Any?) {
    guard let rgb = (value as? NSNumber)?.uint32Value else { return nil }
    self.init(red: CGFloat((rgb >> 16) & 255) / 255,
              green: CGFloat((rgb >> 8) & 255) / 255,
              blue: CGFloat(rgb & 255) / 255, alpha: 1)
  }
}

@available(iOS 26.0, *)
final class NativeTopBarFactory: NSObject, FlutterPlatformViewFactory {
  private let registrar: FlutterPluginRegistrar

  init(registrar: FlutterPluginRegistrar) {
    self.registrar = registrar
    super.init()
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }

  func create(withFrame frame: CGRect, viewIdentifier viewId: Int64,
              arguments args: Any?) -> FlutterPlatformView {
    NativeTopBar(registrar: registrar, id: viewId, args: args as? [String: Any] ?? [:])
  }
}

private typealias Payload = [String: Any]

private final class BarContainer: UIView {
  var layout: (() -> Void)?

  override func layoutSubviews() {
    super.layoutSubviews()
    layout?()
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    setNeedsLayout()
  }
}

// No UINavigationController: the item describes the current Flutter route.
// Each platform view owns one channel, even for repeated pushes of the same page.
@available(iOS 26.0, *)
private final class NativeTopBar: NSObject, FlutterPlatformView {
  private let registrar: FlutterPluginRegistrar
  private let channel: FlutterMethodChannel
  private let id: Int64
  private let session: String
  private let root = BarContainer()
  private var controls: NativeGlassControls?
  private var list: NativeListView?
  private lazy var bar = UINavigationBar()
  private lazy var item = UINavigationItem()
  private lazy var tabs = NativeSiteTabs(items: [])
  private var siteGlass: UIVisualEffectView?
  private lazy var field = NativeSearchField(frame: .zero)
  private var backButton: UIButton?
  private var modeButton: UIButton?
  private var inlineButton: UIButton?
  private var searchButton: UIButton?
  private var siteIcon: UIImageView?
  private var version = 0
  private var event = 0
  private var previous: Payload = [:]
  private var actionGeneration = 0
  private var height: CGFloat = 44

  init(registrar: FlutterPluginRegistrar, id: Int64, args: Payload) {
    self.registrar = registrar
    self.id = id
    session = args["session"] as? String ?? ""
    channel = FlutterMethodChannel(name: "simple_live/ios_top_bar/\(id)",
                                   binaryMessenger: registrar.messenger())
    super.init()
    if let text = args["text"] as? String {
      field.text = text
      field.onEdit = { [weak self] in self?.send("edit", ["text": $0]) }
      field.onSubmit = { [weak self] in self?.send("submit", ["text": $0]) }
    }
    root.layout = { [weak self] in self?.layout() }
    // Glass rims and press animations extend beyond the toolbar's hit area.
    // Let UIKit paint them without increasing the height reported to Flutter.
    root.clipsToBounds = false
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self, let state = call.arguments as? Payload,
            state["session"] as? String == self.session,
            (state["page"] as? NSNumber)?.int64Value == self.id else {
        result(false)
        return
      }
      switch call.method {
      case "apply":
        guard let revision = state["version"] as? Int else { result(false); return }
        if revision > self.version {
          self.version = revision
          self.apply(state)
        }
        result(Double(self.height))
      case "setText":
        if let text = state["text"] as? String {
          if self.field.text != text && self.field.markedTextRange == nil { self.field.text = text }
          self.controls?.setSearchText(text)
        }
        result(true)
      case "blur":
        self.field.blur()
        self.controls?.blurSearch()
        self.list?.endEditing(true)
        result(true)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  func view() -> UIView { root }

  deinit { channel.setMethodCallHandler(nil) }

  private func send(_ action: String, _ data: Payload = [:]) {
    guard root.window != nil, root.isUserInteractionEnabled else { return }
    event += 1
    var args = data
    args["session"] = session
    args["page"] = id
    args["version"] = version
    args["event"] = event
    args["action"] = action
    channel.invokeMethod("intent", arguments: args)
  }

  private func image(_ action: Payload) -> UIImage? {
    guard let symbol = action["symbol"] as? String, !symbol.isEmpty else { return nil }
    return UIImage(systemName: symbol)
  }

  private func command(_ action: Payload) -> UIAction {
    let generation = actionGeneration
    return UIAction(title: action["label"] as? String ?? "", image: image(action),
                    attributes: action["enabled"] as? Bool == true ? [] : .disabled,
                    state: action["selected"] as? Bool == true ? .on : .off) { [weak self] _ in
      guard let self, self.actionGeneration == generation,
            let key = action["id"] as? String else { return }
      self.send(key)
    }
  }

  private func menuElement(_ action: Payload) -> UIMenuElement {
    if let children = action["children"] as? [Payload], !children.isEmpty {
      return UIMenu(title: action["label"] as? String ?? "", image: image(action),
                    children: children.map(menuElement))
    }
    return command(action)
  }

  private func button(_ action: Payload, showLabel: Bool = true) -> UIBarButtonItem {
    let menu = menuElement(action) as? UIMenu
    let label = action["label"] as? String ?? ""
    let icon = image(action)
    if action["busy"] as? Bool == true {
      let spinner = UIActivityIndicatorView(style: .medium)
      spinner.startAnimating()
      spinner.accessibilityLabel = label
      return UIBarButtonItem(customView: spinner)
    }
    if showLabel && action["showLabel"] as? Bool == true && icon != nil {
      var config = UIButton.Configuration.plain()
      config.title = label
      config.image = icon
      config.imagePadding = 5
      config.titleLineBreakMode = .byTruncatingTail
      let control = UIButton(configuration: config)
      if let menu {
        control.menu = menu
        control.showsMenuAsPrimaryAction = true
      } else {
        control.addAction(command(action), for: .primaryActionTriggered)
      }
      control.isEnabled = action["enabled"] as? Bool == true
      control.accessibilityLabel = label
      return UIBarButtonItem(customView: control)
    }
    let button = UIBarButtonItem(image: icon, style: .plain, target: nil, action: nil)
    if let menu {
      button.menu = menu
    } else {
      button.primaryAction = command(action)
    }
    button.title = icon == nil || (showLabel && action["showLabel"] as? Bool == true) ? label : nil
    button.accessibilityLabel = label
    button.isEnabled = action["enabled"] as? Bool == true
    button.isSelected = action["selected"] as? Bool == true
    return button
  }

  private func apply(_ state: Payload) {
    let dark = state["dark"] as? Bool == true
    let enabled = state["active"] as? Bool == true
    let width = CGFloat(state["width"] as? Double ?? 0)
    let actions = state["actions"] as? [Payload] ?? []
    root.overrideUserInterfaceStyle = dark ? .dark : .light
    root.isUserInteractionEnabled = enabled
    root.accessibilityElementsHidden = !enabled
    if let data = state["control"] as? Payload {
      if data["kind"] as? String == "list" {
        let view = list ?? NativeListView(registrar: registrar, grouped: data["grouped"] as? Bool ?? true)
        if list == nil {
          list = view
          view.send = { [weak self] action, payload in self?.send(action, payload) }
          root.addSubview(view)
        }
        view.apply(data)
        if !enabled { view.suspend() }
        root.setNeedsLayout()
        return
      }
      let view = controls ?? NativeGlassControls(frame: root.bounds)
      if controls == nil {
        controls = view
        view.send = { [weak self] action, payload in self?.send(action, payload) }
        root.addSubview(view)
      }
      view.apply(data, registrar: registrar)
      if !enabled { view.blurSearch() }
      root.setNeedsLayout()
      return
    }
    if !enabled && field.isFirstResponder { field.blur() }
    field.isEnabled = enabled
    let buttonKeys = ["actions", "mode", "inlineMenu", "width", "back", "backLabel", "scale", "active"]
    let changed = previous.isEmpty || buttonKeys.contains { key in
      guard let old = previous[key] as? NSObject else { return state[key] != nil }
      return !old.isEqual(state[key])
    }
    if changed { actionGeneration += 1 }

    if let menu = state["inlineMenu"] as? Payload {
      if changed {
        let picker = inlineButton ?? UIButton(type: .system)
        if inlineButton == nil {
          root.addSubview(picker)
          inlineButton = picker
        }
        var configuration = UIButton.Configuration.plain()
        configuration.image = image(menu)
        configuration.contentInsets = .zero
        configuration.baseForegroundColor = menu["selected"] as? Bool == true ? .tintColor : .label
        picker.configuration = configuration
        picker.accessibilityLabel = menu["label"] as? String
        picker.menu = menuElement(menu) as? UIMenu
        picker.showsMenuAsPrimaryAction = true
      }
    } else if let sites = state["sites"] as? [[String: String]] {
      let icons = state["iconOnly"] as? Bool == true
      height = icons ? 44 : 48
      if siteGlass == nil {
        // Only the selector samples the feed. Search has its own glass button.
        let glass = UIVisualEffectView()
        glass.cornerConfiguration = .capsule()
        tabs.backgroundColor = .clear
        tabs.selectedSegmentTintColor = .systemFill
        tabs.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        tabs.frame = glass.contentView.bounds
        glass.contentView.addSubview(tabs)
        root.addSubview(glass)
        siteGlass = glass
        NotificationCenter.default.addObserver(self, selector: #selector(updateSiteMaterial),
          name: UIAccessibility.reduceTransparencyStatusDidChangeNotification, object: nil)
        tabs.addAction(UIAction { [weak self] _ in
          guard let self else { return }
          let index = self.tabs.selectedSegmentIndex
          self.tabs.select(self.previous["selected"] as? Int ?? 0)
          self.send("site", ["index": index])
        }, for: .valueChanged)
      }
      let contrast = state["contrast"] as? Bool == true
      let accent = state["siteAccent"] as? NSNumber
      if previous["sites"] as? [[String: String]] != sites ||
          previous["iconOnly"] as? Bool != icons || previous["dark"] as? Bool != dark ||
          previous["contrast"] as? Bool != contrast || previous["siteAccent"] as? NSNumber != accent {
        let color = contrast ? UIColor.label : (UIColor(appRGB: accent) ?? .tintColor)
        tabs.configure(sites, registrar: registrar, iconOnly: icons, dark: dark, accentColor: color)
      }
      tabs.select(state["selected"] as? Int ?? 0)
      if let search = actions.first, changed {
        searchButton?.removeFromSuperview()
        searchButton = glassButton("搜索", symbol: "magnifyingglass", action: command(search))
      }
    } else if let mode = state["mode"] as? Payload {
      height = 48
      if field.superview == nil {
        backButton = glassButton("返回", symbol: "chevron.backward",
                        action: UIAction { [weak self] _ in self?.send("back") })
        root.addSubview(field)
        searchButton = glassButton("搜索", symbol: "magnifyingglass",
                                   action: UIAction { [weak self] _ in self?.field.submit() })
        if let site = state["site"] as? [String: String], let asset = site["asset"] {
          let icon = UIImageView(image: UIImage(named: registrar.lookupKey(forAsset: asset)))
          icon.contentMode = .scaleAspectFit
          icon.isAccessibilityElement = true
          icon.accessibilityLabel = site["title"]
          root.addSubview(icon)
          siteIcon = icon
        }
      }
      if changed {
        modeButton?.removeFromSuperview()
        let picker = glassButton(mode["label"] as? String ?? "", symbol: nil, action: nil)
        picker.menu = menuElement(mode) as? UIMenu
        picker.showsMenuAsPrimaryAction = true
        picker.accessibilityLabel = "搜索类型，" + (mode["label"] as? String ?? "")
        modeButton = picker
      }
    } else {
      let overlay = state["overlay"] as? Bool == true
      let back = state["back"] as? Bool == true
      if bar.superview == nil || previous["overlay"] as? Bool != overlay ||
          previous["back"] as? Bool != back {
        let appearance = UINavigationBarAppearance()
        // Flutter supplies the soft scroll edge on root pages. Over video
        // only the individual UIKit controls should have glass behind them.
        if overlay || !back {
          appearance.configureWithTransparentBackground()
          appearance.shadowColor = .clear
        } else {
          appearance.configureWithDefaultBackground()
        }
        bar.standardAppearance = appearance
        bar.compactAppearance = appearance
        bar.scrollEdgeAppearance = appearance
        bar.compactScrollEdgeAppearance = appearance
      }
      if bar.superview == nil {
        bar.setItems([item], animated: false)
        root.addSubview(bar)
      }
      height = barHeight(width)
      // Reserve title space and keep all overflow actions accessible as a menu.
      let capacity = max(1, Int((width - (back ? 80 : 20) - 112) / 54))
      if changed {
        item.leftBarButtonItem = back ? button([
          "label": state["backLabel"] as? String ?? "返回", "symbol": "chevron.backward",
          "id": "back", "enabled": true
        ]) : nil
        var visible = actions
        if actions.count > capacity {
          visible = Array(actions.prefix(capacity - 1))
          visible.append(["label": "更多", "symbol": "ellipsis", "enabled": true,
                          "children": Array(actions.dropFirst(capacity - 1))])
        }
        // Keep the root title centered even when several actions are visible.
        // Search and filters stay on the right, overflow goes on the left.
        if !back && !overlay {
          let leading = visible.count / 2
          item.leftBarButtonItems = visible.suffix(leading).reversed().map { button($0) }
          visible.removeLast(leading)
        }
        item.rightBarButtonItems = visible.reversed().map { action in
          button(action, showLabel: (width >= 390 && visible.count == 1) ||
            action["showLabel"] as? Bool == true)
        }
      }
      updateTitle(state, width: width)
    }
    previous = state
    if siteGlass != nil { updateSiteMaterial() }
    root.setNeedsLayout()
  }

  @objc private func updateSiteMaterial() {
    guard let glass = siteGlass else { return }
    let opaque = UIAccessibility.isReduceTransparencyEnabled || previous["contrast"] as? Bool == true
    if opaque {
      if glass.effect != nil { glass.effect = nil }
      glass.backgroundColor = .systemBackground
    } else if glass.effect == nil {
      glass.backgroundColor = .clear
      glass.effect = UIGlassEffect(style: .regular)
    }
  }

  private func updateTitle(_ state: Payload, width: CGFloat) {
    let title = state["title"] as? String ?? ""
    let subtitle = state["subtitle"] as? String ?? ""
    let side = CGFloat(state["sideWidth"] as? Double ?? 0)
    let overlay = state["overlay"] as? Bool == true
    if !overlay && subtitle.isEmpty && side == 0 {
      item.titleView = nil
      item.title = title
      return
    }
    let stack = UIStackView()
    stack.axis = .vertical
    stack.alignment = .center
    for (text, style) in [(title, UIFont.TextStyle.headline), (subtitle, .caption1)] where !text.isEmpty {
      let label = UILabel()
      label.text = text
      let base: UIFont = style == .headline ? .systemFont(ofSize: 17, weight: .semibold)
        : .systemFont(ofSize: 12)
      label.font = UIFontMetrics(forTextStyle: style).scaledFont(
        for: base, maximumPointSize: style == .headline ? 20 : 14)
      label.lineBreakMode = .byTruncatingTail
      if overlay {
        label.textColor = .white
        label.layer.shadowColor = UIColor.black.cgColor
        label.layer.shadowOpacity = 0.95
        label.layer.shadowRadius = 2
        label.layer.shadowOffset = CGSize(width: 0, height: 1)
      } else {
        label.textColor = style == .headline ? .label : .secondaryLabel
      }
      stack.addArrangedSubview(label)
    }
    stack.isAccessibilityElement = true
    stack.accessibilityLabel = [title, subtitle].joined(separator: " ")
    stack.accessibilityTraits = .header
    if side > 0 {
      stack.isLayoutMarginsRelativeArrangement = true
      stack.layoutMargins = UIEdgeInsets(top: 0, left: 0, bottom: 0, right: min(side, width / 2))
    }
    stack.sizeToFit()
    item.titleView = stack
  }

  private func glassButton(_ label: String, symbol: String?, action: UIAction?) -> UIButton {
    var style = UIButton.Configuration.glass()
    style.cornerStyle = .capsule
    style.baseForegroundColor = .label
    style.contentInsets = .zero
    if let symbol { style.image = UIImage(systemName: symbol) } else { style.title = label }
    let control = UIButton(configuration: style)
    if let action { control.addAction(action, for: .primaryActionTriggered) }
    control.accessibilityLabel = label
    root.addSubview(control)
    return control
  }

  private func barHeight(_ width: CGFloat) -> CGFloat {
    min(56, max(44, bar.sizeThatFits(CGSize(width: width, height: 56)).height))
  }

  private func layout() {
    let bounds = root.bounds
    if let list {
      list.frame = bounds
      return
    }
    if let controls {
      controls.frame = bounds
      return
    }
    if let inlineButton {
      inlineButton.bounds.size = bounds.size
      inlineButton.center = CGPoint(x: bounds.midX, y: bounds.midY)
      return
    }
    let width = bounds.width
    if bar.superview != nil {
      bar.frame = bounds
      // The attached window can supply a different compact size class.
      guard root.window != nil, width > 0 else { return }
      let measured = barHeight(width)
      if measured != height {
        height = measured
        channel.invokeMethod("layout", arguments: [
          "session": session, "page": id, "version": version, "height": Double(height)
        ])
      }
      return
    }
    // A glass button can be transformed during a press. Setting its frame
    // then can leave it enlarged after the animation finishes.
    let side: CGFloat = 44
    func place(_ button: UIButton?, x: CGFloat, width: CGFloat = 44) {
      button?.bounds.size = CGSize(width: width, height: side)
      button?.center = CGPoint(x: x + width / 2, y: bounds.midY)
    }
    let margin: CGFloat = width < 360 ? 4 : 10
    if let siteGlass {
      let searchX = width - 10 - side
      let rightLimit = searchButton == nil ? width - margin : searchX - 8
      let w = min(560, max(0, rightLimit - margin))
      // Center in the full toolbar until the selector reaches the search button's gap.
      let x = max(margin, min((width - w) / 2, rightLimit - w))
      siteGlass.frame = CGRect(x: x, y: 0, width: w, height: bounds.height)
      place(searchButton, x: searchX)
    } else if let picker = modeButton {
      let logo: CGFloat = siteIcon == nil ? 0 : 28
      let modeWidth: CGFloat = width < 360 ? 48 : 60
      let modeX = margin + side + 2
      let fieldX = modeX + modeWidth + 4
      let right = width - margin - logo - side
      place(backButton, x: margin)
      place(picker, x: modeX, width: modeWidth)
      field.frame = CGRect(x: fieldX, y: bounds.midY - 20,
                           width: max(0, right - fieldX - 4), height: 40)
      place(searchButton, x: right)
      siteIcon?.frame = CGRect(x: right + side + 4, y: bounds.midY - 12,
                               width: max(0, logo - 4), height: 24)
      root.accessibilityElements = [backButton, picker, field, searchButton, siteIcon]
        .compactMap { $0 }
    }
  }
}
