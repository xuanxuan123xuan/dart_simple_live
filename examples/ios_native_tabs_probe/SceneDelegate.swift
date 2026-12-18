import Flutter
import UIKit

private final class Container: UIViewController {
  func mount(_ child: UIViewController) {
    addChild(child)
    child.view.frame = view.bounds
    child.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    view.addSubview(child.view)
    child.didMove(toParent: self)
  }
}

private final class Overlay: UIView {
  weak var tabs: UITabBarController?
  override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
    guard let tabs, !tabs.tabBar.isHidden,
          tabs.tabBar.point(inside: convert(point, to: tabs.tabBar), with: event) else { return nil }
    return super.hitTest(point, with: event)
  }
}

private final class Tabs: UITabBarController {
  var layout: ((CGRect) -> Void)?
  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    if #available(iOS 26.0, *) { layout?(contentLayoutGuide.layoutFrame) }
  }
}

class SceneDelegate: FlutterSceneDelegate, UITabBarControllerDelegate {
  private var channel: FlutterMethodChannel?
  private let tabs = Tabs()
  private var flutter: FlutterViewController?
  private var engine: FlutterEngine?
  private let mode = UserDefaults.standard.string(forKey: "ProbeMode") ?? "C"
  private var previous = CGRect.null
  private var violations = 0
  private let titles = ["Home", "Follow", "Category", "Profile"]

  override func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
                      options connectionOptions: UIScene.ConnectionOptions) {
    super.scene(scene, willConnectTo: session, options: connectionOptions)
    guard let scene = scene as? UIWindowScene else { return }
    let host = UIWindow(windowScene: scene)
    window = host
    if mode != "B" {
      tabs.delegate = self
      tabs.viewControllers = titles.enumerated().map { i, title in
        let vc = UIViewController()
        let symbol = ["house", "heart", "square.grid.2x2", "person"][i]
        vc.tabBarItem = UITabBarItem(title: title, image: UIImage(systemName: symbol), tag: i)
        vc.view.backgroundColor = .clear
        if mode == "A" {
          vc.view.backgroundColor = [UIColor.systemTeal, .systemIndigo, .systemOrange, .systemBlue][i]
          let label = UILabel()
          label.text = "A  /  " + title
          label.textAlignment = .center
          label.font = .boldSystemFont(ofSize: 28)
          label.frame = vc.view.bounds
          label.autoresizingMask = [.flexibleWidth, .flexibleHeight]
          vc.view.addSubview(label)
        }
        return vc
      }
      tabs.layout = { [weak self] rect in self?.sync(rect) }
    }
    if mode == "A" {
      host.rootViewController = tabs
    } else {
      let runtime = FlutterEngine(name: "probe")
      engine = runtime
      runtime.run()
      let vc = FlutterViewController(engine: runtime, nibName: nil, bundle: nil)
      GeneratedPluginRegistrant.register(with: runtime)
      flutter = vc
      let bridge = FlutterMethodChannel(name: "probe/tabs", binaryMessenger: runtime.binaryMessenger)
      channel = bridge
      bridge.setMethodCallHandler { [weak self] call, reply in
        guard let self else { reply(FlutterMethodNotImplemented); return }
        switch call.method {
        case "video": reply(UserDefaults.standard.bool(forKey: "ProbeVideo"))
        case "fixed": reply(UserDefaults.standard.bool(forKey: "ProbeFixedVideo"))
        case "source":
          let kind = UserDefaults.standard.string(forKey: "ProbeSource") ?? "stable-http"
          if kind == "file" {
            guard let url = Bundle.main.url(forResource: "stream", withExtension: "ts") else {
              reply(FlutterError(code: "source", message: "stream.ts missing from app bundle", details: nil))
              return
            }
            reply(url.absoluteString)
          } else {
            reply("http://127.0.0.1:18674/live.ts")
          }
        case "sample":
          var row = call.arguments as? [String: Any] ?? [:]
          row["pid"] = ProcessInfo.processInfo.processIdentifier
          row["attached"] = self.flutter?.view.window === self.window &&
            self.engine?.viewController === self.flutter
          let bounds = self.window?.bounds ?? .zero
          row["w"] = bounds.width
          row["h"] = bounds.height
          let path = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("playback.jsonl")
          do {
            var line = try JSONSerialization.data(withJSONObject: row)
            line.append(10)
            if !FileManager.default.fileExists(atPath: path.path) {
              try line.write(to: path)
            } else {
              let f = try FileHandle(forWritingTo: path)
              defer { try? f.close() }
              try f.seekToEnd()
              try f.write(contentsOf: line)
            }
            reply(nil)
          } catch { reply(FlutterError(code: "log", message: error.localizedDescription, details:nil)) }
        case "mode": reply(self.mode)
        case "ready":
          reply(nil)
          self.start()
        case "hidden":
          if #available(iOS 18.0, *) {
            self.tabs.setTabBarHidden(call.arguments as? Bool ?? false, animated: false)
          }
          reply(nil)
        default: reply(FlutterMethodNotImplemented)
        }
      }
      if mode == "B" {
        host.rootViewController = vc
      } else {
        let root = Container()
        host.rootViewController = root
        root.mount(vc)
        let overlay = Overlay(frame: root.view.bounds)
        overlay.tabs = tabs
        overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        root.view.addSubview(overlay)
        root.addChild(tabs)
        tabs.view.backgroundColor = .clear
        tabs.view.frame = overlay.bounds
        tabs.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        overlay.addSubview(tabs.view)
        tabs.didMove(toParent: root)
      }
    }
    host.makeKeyAndVisible()
    if mode == "A" { start() }
  }

  private func sync(_ frame: CGRect) {
    guard frame != previous, !frame.isEmpty else { return }
    previous = frame
    let b = tabs.view.bounds
    print("TAB_LAYOUT mode=\(mode) bounds=\(b) content=\(frame) bar=\(tabs.tabBar.frame)")
    channel?.invokeMethod("insets", arguments: [frame.minX, frame.minY,
                                                b.maxX-frame.maxX, b.maxY-frame.maxY])
  }

  func tabBarController(_ tabBarController: UITabBarController, didSelect viewController: UIViewController) {
    channel?.invokeMethod("select", arguments: tabBarController.selectedIndex)
  }

  private func start() {
    DispatchQueue.main.asyncAfter(deadline: .now()+1) {
      if self.mode != "B", #available(iOS 26.0, *) {
        self.previous = .null
        self.sync(self.tabs.contentLayoutGuide.layoutFrame)
      }
      guard UserDefaults.standard.bool(forKey: "ProbeAuto") else { return }
      if self.mode == "A" { self.advance(1) }
      else { self.channel?.invokeMethod("begin", arguments: nil) { _ in self.advance(1) } }
    }
  }

  private func advance(_ n: Int) {
    let target = n % 4
    if mode != "B" { tabs.selectedIndex = target }
    if mode == "A" { finishStep(n, state: [:]); return }
    channel?.invokeMethod("select", arguments: target) { result in
      self.finishStep(n, state: result as? [String: Any] ?? [:])
    }
  }

  private func finishStep(_ n: Int, state: [String: Any]) {
    if mode != "B" && tabs.selectedIndex != n % 4 { violations += 1 }
    if mode != "A" {
      if flutter?.view.window !== window || engine?.viewController !== flutter ||
        state["index"] as? Int != n % 4 || state["changes"] as? Int != n ||
        (state["events"] as? [String])?.isEmpty != true { violations += 1 }
    }
    if n == 100 {
      let frame = mode == "B" ? CGRect.zero : tabs.tabBar.frame
      let data: [String:Any] = ["mode":mode, "count":n, "violations":violations,
        "state":state, "bar":[frame.minX,frame.minY,frame.width,frame.height],
        "bounds":NSCoder.string(for: window?.bounds ?? .zero)]
      let path = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
      do { try JSONSerialization.data(withJSONObject: data).write(to: path.appendingPathComponent(mode+".json"), options: .atomic) }
      catch { print(error) }
    } else {
      DispatchQueue.main.asyncAfter(deadline: .now() + (n < 5 ? 0.55 : 0.10)) { self.advance(n+1) }
    }
  }
}
