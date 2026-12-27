import Flutter
import UIKit
import CoreImage

private typealias Payload = [String: Any]

/// Requests are identified by both the current Flutter session and a monotonically
/// increasing presentation ID. UIKit owns the views, Dart owns business actions.
@available(iOS 26.0, *)
@MainActor
final class NativePanelBridge: NSObject, UIAdaptivePresentationControllerDelegate {
  private let registrar: FlutterPluginRegistrar
  private let channel: FlutterMethodChannel
  private var current: UIViewController?
  private var identity: Payload = [:]
  private var closing = false

  init(registrar: FlutterPluginRegistrar) {
    self.registrar = registrar
    channel = FlutterMethodChannel(name: "simple_live/ios_panel", binaryMessenger: registrar.messenger())
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self, let data = call.arguments as? Payload,
            let id = data["id"] as? Int, let session = data["session"] as? String else {
        result(false)
        return
      }
      if call.method == "present" {
        self.present(data, identity: ["id": id, "session": session], result: result)
        return
      }
      guard let controller = self.current,
            self.identity["id"] as? Int == id, self.identity["session"] as? String == session else {
        result(false)
        return
      }
      switch call.method {
      case "dismiss":
        self.dismiss(controller, action: nil, values: [:]) { result(true) }
      case "update":
        (controller as? PanelController)?.update(data)
        result(true)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func present(_ data: Payload, identity: Payload, result: @escaping FlutterResult) {
    guard current == nil, let host = registrar.viewController,
          host.viewIfLoaded?.window != nil, host.presentedViewController == nil,
          !host.isBeingDismissed else { result(false); return }
    self.identity = identity
    let controller: UIViewController
    if data["kind"] as? String == "alert" {
      let alert = UIAlertController(title: data["title"] as? String, message: data["message"] as? String,
                                    preferredStyle: .alert)
      if let cancel = data["cancel"] as? String, !cancel.isEmpty {
        alert.addAction(UIAlertAction(title: cancel, style: .cancel) { [weak self, weak alert] _ in
          if let alert { self?.alertClosed(alert, action: nil) }
        })
      }
      for item in data["actions"] as? [Payload] ?? [] {
        guard let key = item["id"] as? String else { continue }
        let style: UIAlertAction.Style = item["destructive"] as? Bool == true ? .destructive : .default
        alert.addAction(UIAlertAction(title: item["label"] as? String, style: style) { [weak self, weak alert] _ in
          if let alert { self?.alertClosed(alert, action: key) }
        })
      }
      guard !alert.actions.isEmpty else { result(false); return }
      controller = alert
    } else {
      let panel = PanelController(data)
      panel.onFinish = { [weak self, weak panel] action, values in
        guard let self, let panel, self.current === panel, !self.closing else { return }
        guard action != nil, data["validate"] as? Bool == true else {
          self.dismiss(panel, action: action, values: values)
          return
        }
        panel.submitting = true
        var request = identity
        request["values"] = values
        request["action"] = action
        self.channel.invokeMethod("validate", arguments: request) { [weak self, weak panel] reply in
          guard let self, let panel, self.current === panel, !self.closing else { return }
          panel.submitting = false
          if reply == nil || reply is NSNull {
            self.dismiss(panel, action: action, values: values)
          } else {
            panel.showError(reply as? String ?? "请检查输入内容")
          }
        }
      }
      panel.onChange = { [weak self, weak panel] key, value in
        guard let self, let panel, self.current === panel, !self.closing else { return }
        var change = identity
        change["action"] = key
        change["value"] = value
        self.channel.invokeMethod("change", arguments: change)
      }
      controller = panel
    }
    NativeGlassAppearance.shared.track(controller)
    current = controller
    host.present(controller, animated: true)
    controller.presentationController?.delegate = self
    if controller.presentingViewController == nil {
      current = nil
      self.identity = [:]
      result(false)
      return
    }
    result(true)
  }

  private func alertClosed(_ alert: UIAlertController, action: String?) {
    // UIAlertController performs its own dismissal. Wait for the transition
    // before allowing a callback to present a second panel.
    guard current === alert, !closing else { return }
    closing = true
    if let transition = alert.transitionCoordinator,
       transition.animate(alongsideTransition: nil, completion: { [weak self] _ in
         self?.finish(alert, action: action, values: [:])
       }) { return }
    DispatchQueue.main.async { [weak self] in self?.finish(alert, action: action, values: [:]) }
  }

  private func dismiss(_ controller: UIViewController, action: String?, values: Payload,
                       completion: (() -> Void)? = nil) {
    guard controller === current, !closing else { completion?(); return }
    closing = true
    let close = { [weak self] in
      controller.dismiss(animated: true) {
        self?.finish(controller, action: action, values: values)
        completion?()
      }
    }
    if controller.isBeingPresented, let transition = controller.transitionCoordinator,
       transition.animate(alongsideTransition: nil, completion: { _ in close() }) { return }
    close()
  }

  func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
    if !closing { finish(presentationController.presentedViewController, action: nil, values: [:]) }
  }

  func presentationControllerShouldDismiss(_ presentationController: UIPresentationController) -> Bool {
    guard let panel = presentationController.presentedViewController as? PanelController else { return true }
    return panel.canDismissInteractively
  }

  private func finish(_ controller: UIViewController, action: String?, values: Payload) {
    guard current === controller else { return }
    var message = identity
    message["action"] = action
    message["values"] = values
    current = nil
    identity = [:]
    closing = false
    channel.invokeMethod("finish", arguments: message)
  }
}

@available(iOS 26.0, *)
private final class PanelController: UIViewController, UITableViewDataSource, UITableViewDelegate {
  private var data: Payload
  private var values: Payload = [:]
  private var readers: [String: () -> String] = [:]
  private var side: Bool { data["kind"] as? String == "side" }
  private var dismissible: Bool { data["dismissible"] as? Bool != false }
  private var openedAt = Date()
  var canDismissInteractively: Bool {
    dismissible && !submitting && Date().timeIntervalSince(openedAt) >= 1
  }
  private let surface = UIView()
  private let scroll = UIScrollView()
  private let list = UITableView(frame: .zero, style: .plain)
  private var options: [Payload] = []
  private let rows = UIStackView()
  private let actions = UIStackView()
  private let heading = UILabel()
  private let errorLabel = UILabel()
  private var widthConstraint: NSLayoutConstraint?
  var onFinish: ((String?, Payload) -> Void)?
  var onChange: ((String, Any) -> Void)?
  var submitting = false {
    didSet { surface.isUserInteractionEnabled = !submitting }
  }

  init(_ data: Payload) {
    self.data = data
    super.init(nibName: nil, bundle: nil)
    modalPresentationStyle = side ? .overFullScreen : .pageSheet
    if side {
      modalTransitionStyle = .crossDissolve
    } else if let sheet = sheetPresentationController {
      sheet.detents = data["kind"] as? String == "form" ? [.large()] : [.medium(), .large()]
      sheet.prefersGrabberVisible = dismissible
    }
    isModalInPresentation = !dismissible
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  override func viewDidLoad() {
    super.viewDidLoad()
    NotificationCenter.default.addObserver(self, selector: #selector(updateMaterial),
      name: UIAccessibility.reduceTransparencyStatusDidChangeNotification, object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(updateMaterial),
      name: NativeGlassAppearance.changed, object: nil)
    updateMaterial()
    if side {
      let mask = UIControl()
      mask.frame = view.bounds
      mask.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      mask.backgroundColor = UIColor.black.withAlphaComponent(0.16)
      mask.addAction(UIAction { [weak self] _ in
        guard let self, self.canDismissInteractively else { return }
        self.submit(nil)
      }, for: .touchUpInside)
      view.addSubview(mask)
      surface.layer.cornerRadius = 12
      surface.clipsToBounds = true
    }
    view.addSubview(surface)
    surface.translatesAutoresizingMaskIntoConstraints = false
    if side {
      let width = surface.widthAnchor.constraint(equalToConstant: 320)
      widthConstraint = width
      let safe = view.safeAreaLayoutGuide
      NSLayoutConstraint.activate([
        width, surface.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -8),
        surface.topAnchor.constraint(equalTo: safe.topAnchor, constant: 6),
        surface.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -6)
      ])
    } else {
      NSLayoutConstraint.activate([
        surface.leadingAnchor.constraint(equalTo: view.leadingAnchor),
        surface.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        surface.topAnchor.constraint(equalTo: view.topAnchor),
        surface.bottomAnchor.constraint(equalTo: view.bottomAnchor)
      ])
    }
    let container = surface
    let header = UIStackView()
    header.alignment = .center
    header.spacing = 8
    heading.font = .preferredFont(forTextStyle: .headline)
    heading.adjustsFontForContentSizeCategory = true
    heading.numberOfLines = 2
    header.addArrangedSubview(heading)
    if dismissible, let cancel = data["cancel"] as? String, !cancel.isEmpty {
      let close = UIButton(configuration: .plain())
      close.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
      close.setTitle(cancel, for: .normal)
      close.setContentCompressionResistancePriority(.required, for: .horizontal)
      close.addAction(UIAction { [weak self] _ in self?.submit(nil) }, for: .touchUpInside)
      header.addArrangedSubview(close)
    }
    scroll.keyboardDismissMode = .interactive
    scroll.alwaysBounceVertical = true
    rows.axis = .vertical
    rows.spacing = 12
    actions.axis = .vertical
    actions.spacing = 8
    errorLabel.numberOfLines = 0
    errorLabel.textColor = .systemRed
    errorLabel.isHidden = true
    actions.addArrangedSubview(errorLabel)
    let footerActions = data["actions"] as? [Payload] ?? []
    for action in footerActions {
      guard let id = action["id"] as? String else { continue }
      let button = UIButton(configuration: footerActions.count == 1 ? .filled() : .plain())
      button.setTitle(action["label"] as? String, for: .normal)
      if action["destructive"] as? Bool == true { button.tintColor = .systemRed }
      button.isEnabled = action["enabled"] as? Bool != false
      button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
      button.addAction(UIAction { [weak self] _ in self?.submit(id) }, for: .touchUpInside)
      actions.addArrangedSubview(button)
    }
    list.dataSource = self
    list.delegate = self
    list.backgroundColor = .clear
    list.rowHeight = UITableView.automaticDimension
    list.estimatedRowHeight = 64
    list.register(UITableViewCell.self, forCellReuseIdentifier: "option")
    let column = UIStackView(arrangedSubviews: [header, scroll, list, actions])
    column.axis = .vertical
    column.spacing = 10
    container.addSubview(column)
    scroll.addSubview(rows)
    column.translatesAutoresizingMaskIntoConstraints = false
    rows.translatesAutoresizingMaskIntoConstraints = false
    let bottom = column.bottomAnchor.constraint(equalTo: container.safeAreaLayoutGuide.bottomAnchor, constant: -12)
    bottom.priority = .defaultHigh
    NSLayoutConstraint.activate([
      column.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 18),
      column.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -18),
      column.topAnchor.constraint(equalTo: container.safeAreaLayoutGuide.topAnchor, constant: side ? 14 : 22),
      column.bottomAnchor.constraint(lessThanOrEqualTo: view.keyboardLayoutGuide.topAnchor, constant: -8),
      bottom,
      rows.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
      rows.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
      rows.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
      rows.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
      rows.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor)
    ])
    rebuild()
  }

  @objc private func updateMaterial() {
    let opaque = UIAccessibility.isReduceTransparencyEnabled || NativeGlassAppearance.shared.highContrast
    view.backgroundColor = .clear
    // A page sheet already owns its presentation material. Custom side
    // panels and forms need a stable reading surface over the live stream.
    surface.backgroundColor = side || opaque || data["kind"] as? String == "form"
      ? .systemBackground : .clear
  }

  override func viewWillLayoutSubviews() {
    super.viewWillLayoutSubviews()
    guard let widthConstraint else { return }
    let size = view.bounds.size
    let requested = CGFloat((data["width"] as? NSNumber)?.doubleValue ?? 320)
    let compact = size.width > size.height && size.height < 600
    let target = compact ? min(requested, max(280, size.width * 0.4)) : min(requested, size.width * 0.9)
    widthConstraint.constant = max(0, min(view.safeAreaLayoutGuide.layoutFrame.width - 16, target))
  }

  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    openedAt = Date()
  }

  func showError(_ message: String) {
    errorLabel.text = message
    errorLabel.isHidden = false
    UIAccessibility.post(notification: .announcement, argument: message)
  }

  private func submit(_ action: String?) {
    guard !submitting else { return }
    for (id, read) in readers { values[id] = read() }
    onFinish?(action, values)
  }

  func update(_ changes: Payload) {
    for key in ["title", "message", "items"] where changes[key] != nil {
      data[key] = changes[key]
    }
    if isViewLoaded { rebuild() }
  }

  private func label(_ text: String, secondary: Bool = false) -> UILabel {
    let label = UILabel()
    label.text = text
    label.font = .preferredFont(forTextStyle: secondary ? .subheadline : .body)
    label.textColor = secondary ? .secondaryLabel : .label
    label.adjustsFontForContentSizeCategory = true
    label.numberOfLines = 0
    return label
  }

  private func rebuild() {
    heading.text = data["title"] as? String
    rows.arrangedSubviews.forEach { $0.removeFromSuperview() }
    readers.removeAll()
    values.removeAll()
    // Follow lists may contain thousands of rows. Reuse cells rather than
    // building one glass effect and a separate set of constraints per entry.
    let items = data["items"] as? [Payload] ?? []
    let longList = items.count > 20 && (data["message"] as? String ?? "").isEmpty &&
      items.allSatisfy { ["option", "info"].contains($0["kind"] as? String ?? "option") }
    list.isHidden = !longList
    scroll.isHidden = longList
    options = longList ? items : []
    list.reloadData()
    if longList { return }
    if let message = data["message"] as? String, !message.isEmpty {
      let text = UITextView()
      text.text = message
      text.font = .preferredFont(forTextStyle: .body)
      text.adjustsFontForContentSizeCategory = true
      text.backgroundColor = .clear
      text.isEditable = false
      text.isScrollEnabled = false
      text.textContainerInset = .zero
      rows.addArrangedSubview(text)
    }
    for item in items {
      addRow(item)
    }
  }

  func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    options.count
  }

  func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
    let cell = tableView.dequeueReusableCell(withIdentifier: "option", for: indexPath)
    let row = options[indexPath.row]
    let enabled = row["enabled"] as? Bool != false && row["kind"] as? String != "info"
    var content = cell.defaultContentConfiguration()
    content.text = row["label"] as? String
    content.secondaryText = row["subtitle"] as? String
    content.textProperties.color = enabled ? .label : .secondaryLabel
    if let symbol = row["symbol"] as? String { content.image = UIImage(systemName: symbol) }
    cell.contentConfiguration = content
    cell.backgroundColor = .clear
    cell.accessoryType = row["selected"] as? Bool == true ? .checkmark : .none
    cell.selectionStyle = enabled ? .default : .none
    cell.isUserInteractionEnabled = enabled
    return cell
  }

  func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
    guard options.indices.contains(indexPath.row),
          let id = options[indexPath.row]["id"] as? String else { return }
    submit(id)
  }

  private func addRow(_ item: Payload) {
    guard let id = item["id"] as? String else { return }
    let title = item["label"] as? String ?? ""
    let subtitle = item["subtitle"] as? String ?? ""
    let kind = item["kind"] as? String ?? "option"
    let enabled = item["enabled"] as? Bool != false
    values[id] = item["value"]
    let group = UIStackView()
    group.axis = .vertical
    group.spacing = 5
    rows.addArrangedSubview(group)
    if ["info", "text", "progress", "slider", "segments", "duration"].contains(kind), !title.isEmpty {
      group.addArrangedSubview(label(title))
    }
    switch kind {
    case "duration":
      let picker = UIDatePicker()
      picker.datePickerMode = .countDownTimer
      picker.preferredDatePickerStyle = .wheels
      picker.accessibilityLabel = title
      let minutes = min(1439, max(1, item["value"] as? Int ?? 30))
      picker.countDownDuration = TimeInterval(minutes * 60)
      values[id] = minutes
      picker.addAction(UIAction { [weak self, weak picker] _ in
        guard let picker else { return }
        self?.values[id] = Int(picker.countDownDuration / 60)
      }, for: .valueChanged)
      group.addArrangedSubview(picker)
    case "segments":
      let labels = item["labels"] as? [String] ?? []
      let segments = UISegmentedControl(items: labels)
      segments.accessibilityLabel = title
      segments.isEnabled = enabled
      if let index = item["value"] as? Int, labels.indices.contains(index) {
        segments.selectedSegmentIndex = index
      }
      segments.addAction(UIAction { [weak self, weak segments] _ in
        guard let segments else { return }
        self?.values[id] = segments.selectedSegmentIndex
        self?.onChange?(id, segments.selectedSegmentIndex)
      }, for: .valueChanged)
      group.addArrangedSubview(segments)
    case "qr":
      let code = item["value"] as? String ?? ""
      if let filter = CIFilter(name: "CIQRCodeGenerator",
                               parameters: ["inputMessage": Data(code.utf8)]),
         let output = filter.outputImage {
        let image = UIImageView(image: UIImage(ciImage: output.transformed(
          by: CGAffineTransform(scaleX: 8, y: 8))))
        image.contentMode = .scaleAspectFit
        image.layer.magnificationFilter = .nearest
        image.layer.minificationFilter = .nearest
        image.backgroundColor = .white
        image.heightAnchor.constraint(equalToConstant: 200).isActive = true
        image.isAccessibilityElement = true
        image.accessibilityLabel = title
        let frame = UIView()
        frame.backgroundColor = .white
        frame.layer.cornerRadius = 16
        frame.addSubview(image)
        image.translatesAutoresizingMaskIntoConstraints = false
        let margins = frame.layoutMarginsGuide
        frame.directionalLayoutMargins = .init(top: 24, leading: 24, bottom: 24, trailing: 24)
        NSLayoutConstraint.activate([
          image.topAnchor.constraint(equalTo: margins.topAnchor),
          image.bottomAnchor.constraint(equalTo: margins.bottomAnchor),
          image.leadingAnchor.constraint(equalTo: margins.leadingAnchor),
          image.trailingAnchor.constraint(equalTo: margins.trailingAnchor)
        ])
        group.addArrangedSubview(frame)
      }
      group.addArrangedSubview(label(code))
    case "text":
      let text = item["value"] as? String ?? ""
      let placeholder = item["placeholder"] as? String
      let secure = item["secure"] as? Bool == true
      if item["multiline"] as? Bool == true && !secure {
        let input = UITextView()
        input.font = .preferredFont(forTextStyle: .body)
        input.adjustsFontForContentSizeCategory = true
        input.backgroundColor = .tertiarySystemFill
        input.layer.cornerRadius = 12
        input.text = text
        input.accessibilityLabel = title
        input.accessibilityHint = placeholder
        input.autocorrectionType = .no
        input.autocapitalizationType = .none
        input.isEditable = enabled
        input.heightAnchor.constraint(equalToConstant: 148).isActive = true
        readers[id] = { [weak input] in input?.text ?? "" }
        group.addArrangedSubview(input)
        if item["paste"] as? Bool == true {
          let paste = UIPasteControl(configuration: UIPasteControl.Configuration())
          paste.target = input
          group.addArrangedSubview(paste)
        }
        if let placeholder, !placeholder.isEmpty { group.addArrangedSubview(label(placeholder, secondary: true)) }
      } else {
        let field = UITextField()
        field.text = text
        field.placeholder = placeholder
        field.accessibilityLabel = title
        field.isSecureTextEntry = secure
        field.borderStyle = .roundedRect
        field.clearButtonMode = .whileEditing
        field.autocorrectionType = .no
        field.autocapitalizationType = .none
        if item["keyboard"] as? String == "number" { field.keyboardType = .numberPad }
        if item["keyboard"] as? String == "url" { field.keyboardType = .URL }
        field.isEnabled = enabled
        field.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        field.addAction(UIAction { [weak self] _ in
          if let actions = self?.data["actions"] as? [Payload], actions.count == 1,
             actions.first?["enabled"] as? Bool != false,
             let key = actions.first?["id"] as? String { self?.submit(key) }
        }, for: .editingDidEndOnExit)
        readers[id] = { [weak field] in field?.text ?? "" }
        group.addArrangedSubview(field)
      }
    case "toggle":
      let toggle = UISwitch()
      toggle.isOn = item["value"] as? Bool == true
      toggle.accessibilityLabel = title
      toggle.isEnabled = enabled
      toggle.addAction(UIAction { [weak self, weak toggle] _ in
        guard let toggle else { return }
        self?.values[id] = toggle.isOn
        self?.onChange?(id, toggle.isOn)
      }, for: .valueChanged)
      let row = UIStackView(arrangedSubviews: [label(title), toggle])
      row.spacing = 12
      row.alignment = .center
      group.addArrangedSubview(row)
    case "slider":
      let slider = UISlider()
      slider.minimumValue = (item["min"] as? NSNumber)?.floatValue ?? 0
      slider.maximumValue = (item["max"] as? NSNumber)?.floatValue ?? 1
      slider.value = (item["value"] as? NSNumber)?.floatValue ?? 0
      slider.isEnabled = enabled
      slider.accessibilityLabel = title
      let step = (item["step"] as? NSNumber)?.floatValue ?? 0
      let labels = item["labels"] as? [String] ?? []
      let formatted = { (value: Float) -> String in
        let index = Int(value.rounded())
        return labels.indices.contains(index) ? labels[index] : String(format: "%g", Double(value))
      }
      let display = label(item["displayValue"] as? String ?? formatted(slider.value), secondary: true)
      slider.accessibilityValue = display.text
      slider.addAction(UIAction { [weak self, weak slider, weak display] _ in
        guard let slider else { return }
        if step > 0 {
          slider.value = slider.minimumValue + ((slider.value - slider.minimumValue) / step).rounded() * step
        }
        display?.text = formatted(slider.value)
        slider.accessibilityValue = display?.text
        self?.values[id] = Double(slider.value)
        self?.onChange?(id, Double(slider.value))
      }, for: .valueChanged)
      group.addArrangedSubview(display)
      group.addArrangedSubview(slider)
    case "progress":
      if let value = item["value"] as? NSNumber {
        let progress = UIProgressView(progressViewStyle: .default)
        progress.progress = value.floatValue
        group.addArrangedSubview(progress)
      } else {
        let spinner = UIActivityIndicatorView(style: .medium)
        spinner.startAnimating()
        group.addArrangedSubview(spinner)
      }
    case "info": break
    default:
      var config = UIButton.Configuration.plain()
      config.title = title
      config.subtitle = subtitle.isEmpty ? nil : subtitle
      config.titleAlignment = .leading
      config.imagePadding = 10
      config.cornerStyle = .large
      if item["selected"] as? Bool == true {
        config.image = UIImage(systemName: "checkmark.circle.fill")
        config.baseForegroundColor = .tintColor
      } else if let symbol = item["symbol"] as? String {
        config.image = UIImage(systemName: symbol)
      }
      if item["destructive"] as? Bool == true { config.baseForegroundColor = .systemRed }
      let button = UIButton(configuration: config)
      button.contentHorizontalAlignment = .leading
      if item["selected"] as? Bool == true { button.accessibilityTraits.insert(.selected) }
      button.isEnabled = enabled
      button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
      button.addAction(UIAction { [weak self] _ in
        if kind == "button" { self?.onChange?(id, true) } else { self?.submit(id) }
      }, for: .touchUpInside)
      group.addArrangedSubview(button)
      return
    }
    if !subtitle.isEmpty { group.addArrangedSubview(label(subtitle, secondary: true)) }
  }
}
