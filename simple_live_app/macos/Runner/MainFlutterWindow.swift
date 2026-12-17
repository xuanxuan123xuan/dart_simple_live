import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var menuChannel: FlutterMethodChannel?
  private var shortcutChannel: FlutterMethodChannel?
  private var shortcutCaptureEnabled = false
  private var shortcutMonitor: Any?

  override func awakeFromNib() {
    let project = FlutterDartProject()
    project.dartEntrypointArguments = Array(
      ProcessInfo.processInfo.arguments.dropFirst())
    let flutterViewController = FlutterViewController(project: project)
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    menuChannel = FlutterMethodChannel(
      name: "simple_live/ios_menu",
      binaryMessenger: flutterViewController.engine.binaryMessenger)
    configureDesktopShortcuts(binaryMessenger: flutterViewController.engine.binaryMessenger)

    super.awakeFromNib()
  }

  deinit {
    if let shortcutMonitor = shortcutMonitor {
      NSEvent.removeMonitor(shortcutMonitor)
    }
  }

  @IBAction func openProfileBackup(_ sender: NSMenuItem) {
    menuChannel?.invokeMethod("openProfileBackup", arguments: nil)
  }

  @IBAction func openHome(_ sender: NSMenuItem) {
    menuChannel?.invokeMethod("openHome", arguments: nil)
  }

  @IBAction func openFollow(_ sender: NSMenuItem) {
    menuChannel?.invokeMethod("openFollow", arguments: nil)
  }

  @IBAction func openSearch(_ sender: NSMenuItem) {
    menuChannel?.invokeMethod("openSearch", arguments: nil)
  }

  @IBAction func openHistory(_ sender: NSMenuItem) {
    menuChannel?.invokeMethod("openHistory", arguments: nil)
  }

  @IBAction func openSettings(_ sender: NSMenuItem) {
    menuChannel?.invokeMethod("openSettings", arguments: nil)
  }

  @IBAction func openHelp(_ sender: NSMenuItem) {
    menuChannel?.invokeMethod("openHelp", arguments: nil)
  }

  @IBAction func openAbout(_ sender: NSMenuItem) {
    menuChannel?.invokeMethod("openAbout", arguments: nil)
  }

  @IBAction func openUpdate(_ sender: NSMenuItem) {
    menuChannel?.invokeMethod("openUpdate", arguments: nil)
  }

  private func configureDesktopShortcuts(binaryMessenger: FlutterBinaryMessenger) {
    shortcutChannel = FlutterMethodChannel(
      name: "simple_live/desktop_shortcuts",
      binaryMessenger: binaryMessenger)
    shortcutChannel?.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      if call.method == "setShortcutCaptureEnabled" {
        if let args = call.arguments as? [String: Any],
           let enabled = args["enabled"] as? Bool {
          self.shortcutCaptureEnabled = enabled
        }
        result(nil)
        return
      }
      result(FlutterMethodNotImplemented)
    }

    shortcutMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) {
      [weak self] event in
      guard let self = self else {
        return event
      }
      // Leave Command combinations to the menu, including ⇧⌘F for search.
      guard !event.modifierFlags.contains(.command),
            let key = self.shortcutKey(for: event) else {
        return event
      }
      self.sendShortcutEvent(key)
      return self.shortcutCaptureEnabled ? nil : event
    }

    shortcutChannel?.invokeMethod("shortcutCaptureStateRequested", arguments: nil)
  }

  private func shortcutKey(for event: NSEvent) -> String? {
    switch event.keyCode {
    case 3:
      return "keyF"
    case 2:
      return "keyD"
    case 46:
      return "keyM"
    case 15:
      return "keyR"
    case 8:
      return "keyC"
    case 12:
      return "keyQ"
    case 14:
      return "keyE"
    case 17:
      return "keyT"
    case 5:
      return "keyG"
    case 11:
      return "keyB"
    case 45:
      return "keyN"
    case 126:
      return "arrowUp"
    case 125:
      return "arrowDown"
    default:
      return nil
    }
  }

  private func sendShortcutEvent(_ key: String) {
    shortcutChannel?.invokeMethod("shortcutKeyDown", arguments: ["key": key])
  }
}
