import Flutter
import UIKit

final class NativeSiteTabsFactory: NSObject, FlutterPlatformViewFactory {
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
    NativeSiteTabs(registrar: registrar, id: viewId, args: args as? [String: Any] ?? [:])
  }
}

// Inline segments keep all six sites accessible without a navigation stack
// or a More tab. Flutter owns the view's position, clipping and lifetime.
private final class NativeSiteTabs: NSObject, FlutterPlatformView {
  private let control = UISegmentedControl()
  private let channel: FlutterMethodChannel
  private var labels: [Int: (normal: UIImage, selected: UIImage)] = [:]
  private var highlightedIndex = UISegmentedControl.noSegment

  init(registrar: FlutterPluginRegistrar, id: Int64, args: [String: Any]) {
    channel = FlutterMethodChannel(
      name: "simple_live/ios_site_tabs/\(id)", binaryMessenger: registrar.messenger()
    )
    super.init()
    control.overrideUserInterfaceStyle = args["dark"] as? Bool == true ? .dark : .light
    let iconOnly = args["iconOnly"] as? Bool == true
    let traits = UITraitCollection(userInterfaceStyle: control.overrideUserInterfaceStyle)
    let textColor = UIColor.label.resolvedColor(with: traits)
    let accent = UIColor.systemBlue.resolvedColor(with: traits)
    let items = args["items"] as? [[String: String]] ?? []
    for (index, item) in items.enumerated() {
      let title = item["title"] ?? ""
      if let asset = item["asset"],
         let logo = UIImage(named: registrar.lookupKey(forAsset: asset)) {
        let normal = Self.segmentImage(logo, title: title, color: iconOnly ? nil : textColor)
        if !iconOnly {
          let selected = Self.segmentImage(logo, title: title, color: accent, selected: true)
          labels[index] = (normal, selected)
        }
        control.insertSegment(with: normal, at: index, animated: false)
      } else {
        control.insertSegment(withTitle: title, at: index, animated: false)
      }
    }
    control.selectedSegmentIndex = args["selected"] as? Int ?? 0
    updateHighlight()
    control.addTarget(self, action: #selector(selected), for: .valueChanged)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self, call.method == "select", let index = call.arguments as? Int,
            (0..<self.control.numberOfSegments).contains(index) else {
        result(false)
        return
      }
      self.control.selectedSegmentIndex = index
      self.updateHighlight()
      result(true)
    }
  }

  func view() -> UIView { control }

  // UIKit accepts either an image or a title per segment. Draw both into
  // one original-color image and keep the site name as its VoiceOver label.
  private static func segmentImage(_ logo: UIImage, title: String, color: UIColor?,
                                   selected: Bool = false) -> UIImage {
    let side: CGFloat = color == nil ? 21 : 18
    let label = color.map {
      NSAttributedString(string: title, attributes: [
        .font: UIFont.systemFont(ofSize: 12, weight: selected ? .semibold : .regular),
        .foregroundColor: $0
      ])
    }
    let textSize = label?.size() ?? .zero
    let textY = side + (label == nil ? 0 : 5)
    let size = CGSize(width: max(side, ceil(textSize.width)), height: textY + ceil(textSize.height))
    let image = UIGraphicsImageRenderer(size: size).image { _ in
      logo.draw(in: CGRect(x: (size.width - side) / 2, y: 0, width: side, height: side))
      label?.draw(at: CGPoint(x: (size.width - textSize.width) / 2, y: textY))
    }.withRenderingMode(.alwaysOriginal)
    image.accessibilityLabel = title
    return image
  }

  private func updateHighlight() {
    let index = control.selectedSegmentIndex
    guard index != highlightedIndex else { return }
    if let previous = labels[highlightedIndex] {
      control.setImage(previous.normal, forSegmentAt: highlightedIndex)
    }
    if let current = labels[index] {
      control.setImage(current.selected, forSegmentAt: index)
    }
    highlightedIndex = index
  }

  @objc private func selected() {
    updateHighlight()
    channel.invokeMethod("selected", arguments: control.selectedSegmentIndex)
  }

  deinit {
    channel.setMethodCallHandler(nil)
  }
}
