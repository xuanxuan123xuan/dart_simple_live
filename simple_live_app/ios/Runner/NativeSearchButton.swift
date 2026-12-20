import Flutter
import UIKit

@available(iOS 26.0, *)
final class NativeSearchButtonFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger

  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
    super.init()
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }

  func create(withFrame frame: CGRect, viewIdentifier viewId: Int64,
              arguments args: Any?) -> FlutterPlatformView {
    let channel = FlutterMethodChannel(
      name: "simple_live/ios_search_button/\(viewId)", binaryMessenger: messenger
    )
    let params = args as? [String: Any]
    return NativeSearchButton(channel: channel, dark: params?["dark"] as? Bool == true)
  }
}

@available(iOS 26.0, *)
private final class NativeSearchButton: NSObject, FlutterPlatformView {
  private let button: UIButton

  init(channel: FlutterMethodChannel, dark: Bool) {
    var style = UIButton.Configuration.glass()
    style.cornerStyle = .capsule
    style.baseForegroundColor = .label
    style.image = UIImage(systemName: "magnifyingglass")
    style.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(
      pointSize: 19, weight: .medium
    )
    button = UIButton(configuration: style, primaryAction: nil)
    super.init()
    button.overrideUserInterfaceStyle = dark ? .dark : .light
    button.accessibilityLabel = "搜索"
    button.addAction(UIAction { _ in
      channel.invokeMethod("search", arguments: nil)
    }, for: .primaryActionTriggered)
  }

  func view() -> UIView { button }
}
