import Flutter
import UIKit

final class NativeSearchFieldFactory: NSObject, FlutterPlatformViewFactory {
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
      name: "simple_live/ios_search_field/\(viewId)", binaryMessenger: messenger
    )
    return NativeSearchField(channel: channel, params: args as? [String: Any] ?? [:])
  }
}

private final class SearchField: UISearchTextField {
  var autofocus = true

  override func didMoveToWindow() {
    super.didMoveToWindow()
    guard autofocus, window != nil else { return }
    autofocus = false
    becomeFirstResponder()
  }
}

private final class NativeSearchField: NSObject, FlutterPlatformView {
  private let field = SearchField(frame: .zero)
  private let channel: FlutterMethodChannel

  init(channel: FlutterMethodChannel, params: [String: Any]) {
    self.channel = channel
    super.init()
    field.overrideUserInterfaceStyle = params["dark"] as? Bool == true ? .dark : .light
    field.text = params["text"] as? String
    field.placeholder = params["placeholder"] as? String
    field.accessibilityLabel = "搜索"
    field.returnKeyType = .search
    field.autocapitalizationType = .none
    field.autocorrectionType = .no
    field.clearButtonMode = .whileEditing
    // The toolbar already has a magnifying glass that submits the query.
    field.leftViewMode = .never
    field.textAlignment = .center
    field.addTarget(self, action: #selector(changed), for: .editingChanged)
    field.addTarget(self, action: #selector(submit), for: .editingDidEndOnExit)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else { result(false); return }
      switch call.method {
      case "setText":
        if let text = call.arguments as? String, self.field.text != text {
          self.field.text = text
        }
      case "blur":
        self.field.autofocus = false
        self.field.resignFirstResponder()
      default:
        result(FlutterMethodNotImplemented)
        return
      }
      result(true)
    }
  }

  func view() -> UIView { field }

  @objc private func changed() {
    channel.invokeMethod("changed", arguments: field.text ?? "")
  }

  @objc private func submit() {
    guard field.markedTextRange == nil else { return }
    field.resignFirstResponder()
    channel.invokeMethod("submit", arguments: field.text ?? "")
  }

  deinit {
    channel.setMethodCallHandler(nil)
  }
}
