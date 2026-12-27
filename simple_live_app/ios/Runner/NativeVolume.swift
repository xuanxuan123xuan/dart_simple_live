import Flutter
import UIKit

/// A short-lived, anchored player-volume control. Values are player volume,
/// not the device's system volume.
@available(iOS 26.0, *)
@MainActor
final class NativeVolumeBridge: NSObject, UIPopoverPresentationControllerDelegate {
  private let registrar: FlutterPluginRegistrar
  private let channel: FlutterMethodChannel
  private weak var panel: UIViewController?
  private var session = ""
  private var timer: Timer?
  private var keepAlive = false

  init(registrar: FlutterPluginRegistrar) {
    self.registrar = registrar
    channel = FlutterMethodChannel(name: "simple_live/native_volume", binaryMessenger: registrar.messenger())
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else { result(false); return }
      switch call.method {
      case "show": self.show(call.arguments as? [String: Any] ?? [:], result: result)
      case "dismiss":
        if let data = call.arguments as? [String: Any], data["session"] as? String == self.session {
          self.close(notify: true)
        }
        result(nil)
      default: result(FlutterMethodNotImplemented)
      }
    }
  }

  private func show(_ args: [String: Any], result: @escaping FlutterResult) {
    guard let host = registrar.viewController, let source = host.viewIfLoaded,
          source.window != nil, host.presentedViewController == nil, !host.isBeingDismissed,
          let rect = args["anchor"] as? [String: NSNumber],
          let x = rect["x"], let y = rect["y"], let width = rect["width"], let height = rect["height"] else { result(false); return }
    session = args["session"] as? String ?? ""
    keepAlive = args["keepAlive"] as? Bool ?? false
    let content = UIViewController()
    NativeGlassAppearance.shared.track(content)
    content.preferredContentSize = CGSize(width: 230, height: 66)
    let glass = UIVisualEffectView()
    glass.cornerConfiguration = .capsule()
    if UIAccessibility.isReduceTransparencyEnabled || NativeGlassAppearance.shared.highContrast {
      glass.backgroundColor = .systemBackground
    } else {
      glass.effect = UIGlassEffect(style: .regular)
    }
    content.view = glass
    let mute = UIButton(configuration: .plain())
    mute.tintColor = .label
    mute.frame = CGRect(x: 8, y: 11, width: 44, height: 44)
    mute.setImage(UIImage(systemName: "speaker.slash.fill"), for: .normal)
    mute.accessibilityLabel = "静音"
    mute.addTarget(self, action: #selector(mutePressed), for: .touchUpInside)
    glass.contentView.addSubview(mute)
    let slider = UISlider(frame: CGRect(x: 54, y: 11, width: 158, height: 44))
    slider.tintColor = .label
    slider.minimumValue = 0
    slider.maximumValue = 100
    slider.accessibilityLabel = "播放音量"
    slider.value = (args["value"] as? NSNumber)?.floatValue ?? 100
    slider.addTarget(self, action: #selector(changed(_:)), for: .valueChanged)
    slider.addTarget(self, action: #selector(startDrag), for: .touchDown)
    slider.addTarget(self, action: #selector(endDrag), for: [.touchUpInside, .touchUpOutside, .touchCancel])
    glass.contentView.addSubview(slider)
    content.modalPresentationStyle = .popover
    guard let popover = content.popoverPresentationController else { result(false); return }
    popover.backgroundColor = .clear
    popover.sourceView = source
    popover.sourceRect = CGRect(x: x.doubleValue, y: y.doubleValue, width: width.doubleValue, height: height.doubleValue)
    popover.permittedArrowDirections = [.up, .down]
    popover.delegate = self
    panel = content
    host.present(content, animated: true)
    guard content.presentingViewController != nil else { panel = nil; result(false); return }
    scheduleClose()
    result(true)
  }

  @objc private func changed(_ slider: UISlider) {
    channel.invokeMethod("changed", arguments: ["session": session, "value": Double(slider.value)])
  }

  @objc private func startDrag() { timer?.invalidate(); timer = nil }
  @objc private func endDrag() { scheduleClose() }
  @objc private func mutePressed() {
    channel.invokeMethod("mute", arguments: ["session": session])
    close(notify: true)
  }

  private func scheduleClose() {
    timer?.invalidate()
    guard !keepAlive else { return }
    timer = Timer.scheduledTimer(withTimeInterval: 4, repeats: false) { [weak self] _ in self?.close(notify: true) }
  }

  private func close(notify: Bool) {
    timer?.invalidate(); timer = nil
    guard let old = panel else { return }
    panel = nil
    old.dismiss(animated: false)
    if notify { channel.invokeMethod("dismissed", arguments: ["session": session]) }
  }

  func adaptivePresentationStyle(for controller: UIPresentationController) -> UIModalPresentationStyle { .none }
  func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
    guard presentationController.presentedViewController === panel else { return }
    timer?.invalidate(); timer = nil; panel = nil
    channel.invokeMethod("dismissed", arguments: ["session": session])
  }
}
