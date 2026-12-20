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

  init(registrar: FlutterPluginRegistrar, id: Int64, args: [String: Any]) {
    channel = FlutterMethodChannel(
      name: "simple_live/ios_site_tabs/\(id)", binaryMessenger: registrar.messenger()
    )
    super.init()
    control.overrideUserInterfaceStyle = args["dark"] as? Bool == true ? .dark : .light
    let items = args["items"] as? [[String: String]] ?? []
    for (index, item) in items.enumerated() {
      let title = item["title"] ?? ""
      if args["iconOnly"] as? Bool == true, let asset = item["asset"],
         let logo = UIImage(named: registrar.lookupKey(forAsset: asset)) {
        let size = CGSize(width: 21, height: 21)
        let icon = UIGraphicsImageRenderer(size: size).image { _ in
          logo.draw(in: CGRect(origin: .zero, size: size))
        }.withRenderingMode(.alwaysOriginal)
        icon.accessibilityLabel = title
        control.insertSegment(with: icon, at: index, animated: false)
      } else {
        control.insertSegment(withTitle: title, at: index, animated: false)
      }
    }
    control.selectedSegmentIndex = args["selected"] as? Int ?? 0
    control.addTarget(self, action: #selector(selected), for: .valueChanged)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self, call.method == "select", let index = call.arguments as? Int,
            (0..<self.control.numberOfSegments).contains(index) else {
        result(false)
        return
      }
      self.control.selectedSegmentIndex = index
      result(true)
    }
  }

  func view() -> UIView { control }

  @objc private func selected() {
    channel.invokeMethod("selected", arguments: control.selectedSegmentIndex)
  }

  deinit {
    channel.setMethodCallHandler(nil)
  }
}
