import Flutter
import UIKit

/// One view for an entire toolbar or selector. The Dart owner handles routing,
/// settings and selection. Only UIKit tracks a finger during a drag.
@available(iOS 26.0, *)
final class NativeGlassControls: UIView {
  typealias DataMap = [String: Any]
  var send: ((String, DataMap) -> Void)?
  private var data: DataMap = [:]
  private var items: [DataMap] = []
  private var generation = 0
  private var buttons: [UIButton] = []
  private let caption = UILabel()
  private var selector: UISegmentedControl?
  private var scroller: UIScrollView?
  private var toggle: UISwitch?
  private var slider: UISlider?
  private var search: NativeSearchField?
  private var needsButtons = true
  private var revealSelection = true
  private var lastSize = CGSize.zero
  private var kind: String { data["kind"] as? String ?? "" }

  func apply(_ next: DataMap, registrar: FlutterPluginRegistrar) {
    let nextItems = next["items"] as? [DataMap] ?? []
    let changed = !(items as NSArray).isEqual(nextItems as NSArray)
    if changed || data["split"] as? Int != next["split"] as? Int ||
        (data["accent"] == nil) != (next["accent"] == nil) ||
        data["floating"] as? Bool != next["floating"] as? Bool {
      needsButtons = true
    }
    data = next
    items = nextItems
    switch kind {
    case "buttons":
      tintColor = UIColor(appRGB: next["accent"])
      if caption.superview == nil {
        caption.font = .preferredFont(forTextStyle: .subheadline)
        caption.adjustsFontForContentSizeCategory = true
        caption.textColor = .label
        caption.textAlignment = .center
        caption.lineBreakMode = .byTruncatingTail
        caption.layer.shadowColor = UIColor.black.cgColor
        caption.layer.shadowOffset = CGSize(width: 0, height: 1)
        caption.layer.shadowRadius = 2
        addSubview(caption)
      }
      caption.layer.shadowOpacity = traitCollection.userInterfaceStyle == .dark ? 0.9 : 0
      caption.text = next["status"] as? String
    case "segments":
      updateSelector(registrar, changed: changed)
    case "switch":
      let control = toggle ?? UISwitch()
      if toggle == nil {
        toggle = control
        addSubview(control)
        control.addAction(UIAction { [weak self, weak control] _ in
          guard let self, let control else { return }
          let value = control.isOn
          // A change can require confirmation, so keep Flutter authoritative.
          control.setOn(self.data["value"] as? Bool == true, animated: false)
          self.send?("change", ["value": value])
        }, for: .valueChanged)
      }
      control.isEnabled = next["enabled"] as? Bool == true
      control.accessibilityLabel = next["label"] as? String
      control.setOn(next["value"] as? Bool == true, animated: window != nil)
    case "search":
      let field = search ?? NativeSearchField(frame: .zero)
      if search == nil {
        search = field
        field.autofocus = false
        field.leftViewMode = .always
        field.onEdit = { [weak self] text in self?.send?("edit", ["text": text]) }
        field.onSubmit = { [weak self] text in self?.send?("submit", ["text": text]) }
        addSubview(field)
      }
      field.placeholder = next["placeholder"] as? String
      field.accessibilityLabel = next["placeholder"] as? String
      field.isEnabled = next["enabled"] as? Bool == true
      if !field.isFirstResponder, let text = next["text"] as? String, field.text != text {
        field.text = text
      }
    case "slider":
      let control = slider ?? UISlider()
      if slider == nil {
        slider = control
        addSubview(control)
        control.addAction(UIAction { [weak self, weak control] _ in
          guard let self, let control else { return }
          if let divisions = self.data["divisions"] as? Int, divisions > 0 {
            let steps = Float(divisions)
            control.value = (control.value * steps).rounded() / steps
          }
          self.send?("change", ["value": Double(control.value)])
        }, for: .valueChanged)
      }
      control.isEnabled = next["enabled"] as? Bool == true
      control.accessibilityLabel = next["label"] as? String
      control.accessibilityValue = next["displayValue"] as? String
      if !control.isTracking {
        control.value = (next["value"] as? NSNumber)?.floatValue ?? 0
      }
    default: break
    }
    setNeedsLayout()
  }

  func setSearchText(_ text: String) {
    if search?.text != text && search?.markedTextRange == nil { search?.text = text }
  }

  func blurSearch() { search?.blur() }

  private func updateSelector(_ registrar: FlutterPluginRegistrar, changed: Bool) {
    let control = selector ?? UISegmentedControl(items: [])
    if selector == nil {
      let scroll = UIScrollView()
      scroll.showsHorizontalScrollIndicator = false
      scroll.contentInsetAdjustmentBehavior = .never
      scroll.delaysContentTouches = false
      scroll.addSubview(control)
      addSubview(scroll)
      scroller = scroll
      selector = control
      control.addAction(UIAction { [weak self] _ in
        guard let self, let index = self.selector?.selectedSegmentIndex,
              self.items.indices.contains(index),
              let id = self.items[index]["id"] as? String else { return }
        self.send?("select", ["index": index, "id": id])
      }, for: .valueChanged)
    }
    if changed {
      while control.numberOfSegments > items.count {
        control.removeSegment(at: control.numberOfSegments - 1, animated: false)
      }
      for (i, item) in items.enumerated() {
        let label = item["label"] as? String ?? ""
        if i >= control.numberOfSegments {
          control.insertSegment(withTitle: label, at: i, animated: false)
        }
        if let icon = icon(item, registrar: registrar) {
          control.setImage(segment(icon, label), forSegmentAt: i)
        } else {
          control.setTitle(label, forSegmentAt: i)
        }
      }
    }
    control.isEnabled = data["enabled"] as? Bool != false
    let selection = data["selected"] as? Int ?? 0
    if selection != control.selectedSegmentIndex || changed { revealSelection = true }
    control.selectedSegmentIndex = selection
  }

  private func icon(_ item: DataMap, registrar: FlutterPluginRegistrar) -> UIImage? {
    if let asset = item["asset"] as? String {
      return UIImage(named: registrar.lookupKey(forAsset: asset))?.withRenderingMode(.alwaysOriginal)
    }
    guard let symbol = item["symbol"] as? String, !symbol.isEmpty else { return nil }
    return UIImage(systemName: symbol)
  }

  // UIKit accepts only one of an image and a title per segment. Use a
  // template for SF Symbols so UIKit supplies the active and inactive tints.
  private func segment(_ image: UIImage, _ label: String) -> UIImage {
    let original = image.renderingMode == .alwaysOriginal
    let title = NSAttributedString(string: label, attributes: [
      .font: UIFont.systemFont(ofSize: 11, weight: .medium),
      .foregroundColor: original ? UIColor.label : UIColor.black
    ])
    let width = min(100, max(20, ceil(title.size().width)))
    let size = CGSize(width: width, height: 34)
    let result = UIGraphicsImageRenderer(size: size).image { _ in
      let scale = 18 / max(1, max(image.size.width, image.size.height))
      let w = image.size.width * scale
      let h = image.size.height * scale
      image.draw(in: CGRect(x: (width-w)/2, y: (18-h)/2, width: w, height: h))
      title.draw(with: CGRect(x: 0, y: 20, width: width, height: 14),
                 options: [.truncatesLastVisibleLine, .usesLineFragmentOrigin], context: nil)
    }.withRenderingMode(original ? .alwaysOriginal : .alwaysTemplate)
    result.accessibilityLabel = label
    return result
  }

  private func entry(_ item: DataMap, source: UIButton) -> UIMenuElement {
    let title = item["label"] as? String ?? ""
    let symbol = (item["symbol"] as? String).flatMap { $0.isEmpty ? nil : UIImage(systemName: $0) }
    if let children = item["children"] as? [DataMap], !children.isEmpty {
      return UIMenu(title: title, image: symbol, children: children.map { entry($0, source: source) })
    }
    let revision = generation
    return UIAction(title: title, image: symbol,
                    attributes: item["enabled"] as? Bool == true ? [] : .disabled,
                    state: item["selected"] as? Bool == true ? .on : .off) { [weak self, weak source] _ in
      guard let self, let source, self.generation == revision,
            let id = item["id"] as? String else { return }
      let frame = source.convert(source.bounds, to: self)
      self.send?(id, ["frame": [Double(frame.minX), Double(frame.minY),
                                Double(frame.width), Double(frame.height)]])
    }
  }

  private func makeButton(_ item: DataMap, width: CGFloat) -> UIButton {
    let button = UIButton(type: .system)
    let element = entry(item, source: button)
    if let menu = element as? UIMenu {
      button.menu = menu
      button.showsMenuAsPrimaryAction = true
    } else if let action = element as? UIAction {
      button.addAction(action, for: .primaryActionTriggered)
    }
    let floating = data["floating"] as? Bool == true
    var style: UIButton.Configuration = floating ? .glass() : .plain()
    style.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4)
    if floating {
      style.baseForegroundColor = item["selected"] as? Bool == true ? .tintColor : .label
    } else if data["accent"] == nil {
      style.baseForegroundColor = .label
    }
    let showText = element.image == nil || (item["showLabel"] as? Bool == true && width >= 58)
    if showText {
      style.title = element.title
      style.titleLineBreakMode = .byTruncatingTail
      style.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { input in
        var output = input
        output.font = UIFont.systemFont(ofSize: 14, weight: .medium)
        return output
      }
    }
    if !showText || width >= CGFloat(element.title.count) * 14 + 42 {
      style.image = element.image
      style.imagePadding = 5
    }
    button.configuration = style
    button.accessibilityLabel = element.title
    button.isEnabled = item["enabled"] as? Bool == true
    if item["selected"] as? Bool == true { button.accessibilityTraits.insert(.selected) }
    addSubview(button)
    return button
  }

  private func layoutButtons() {
    let gap: CGFloat = 6
    let capacity = max(1, Int((bounds.width + gap) / (44 + gap)))
    var visible = items
    var split = data["split"] as? Int
    if items.count > capacity {
      // Keep the final exit/close control directly accessible on narrow panes.
      let prefix = max(0, capacity - 2)
      let end = items.count - (capacity > 1 ? 1 : 0)
      let overflow: DataMap = ["symbol": "ellipsis", "label": "更多", "enabled": true,
                               "children": Array(items[prefix..<end])]
      visible = Array(items.prefix(prefix)) + [overflow] + Array(items.dropFirst(end))
      if let boundary = split { split = min(boundary, prefix) }
    }
    let count = visible.count
    guard count > 0 else { return }
    let available = bounds.width - CGFloat(count - 1) * gap
    let equalWidth = available / CGFloat(count)
    let labelCount = visible.filter { $0["showLabel"] as? Bool == true }.count
    let flexible = available - CGFloat(count - labelCount) * 44
    let roomForText = max(0, available - CGFloat(count) * 44)
    let reserve = caption.text?.isEmpty == false ? min(90, roomForText) : 0
    let labelWidth = min(134, (flexible - reserve) / CGFloat(max(1, labelCount)))
    let widths: [CGFloat] = visible.map {
      if split == nil { return equalWidth }
      return $0["showLabel"] as? Bool == true ? labelWidth : min(44, equalWidth)
    }
    if needsButtons || lastSize != bounds.size {
      generation += 1
      buttons.forEach { $0.removeFromSuperview() }
      buttons = visible.enumerated().map { makeButton($0.element, width: widths[$0.offset]) }
      needsButtons = false
      lastSize = bounds.size
    }
    let boundary = min(max(0, split ?? count), count)
    var x: CGFloat = 0
    var leading: CGFloat = 0
    for (i, button) in buttons.enumerated() {
      if i == boundary {
        leading = x
        x = bounds.width - widths[i...].reduce(0,+) - CGFloat(count-i-1) * gap
      }
      button.bounds.size = CGSize(width: widths[i], height: min(46, bounds.height))
      button.center = CGPoint(x: x + widths[i]/2, y: bounds.midY)
      x += widths[i] + gap
    }
    if boundary == count { leading = x }
    let end = boundary < count ? buttons[boundary].center.x - widths[boundary]/2 - gap : bounds.width
    caption.frame = CGRect(x: leading, y: 0, width: max(0, end-leading), height: bounds.height)
    caption.textAlignment = data["statusLeading"] as? Bool == true || boundary <= 1
      ? .left : .center
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard bounds.width > 0, bounds.height > 0 else { return }
    if kind == "buttons" { layoutButtons() }
    if let selector, let scroller, !items.isEmpty {
      if scroller.frame.size != bounds.size { revealSelection = true }
      scroller.frame = bounds
      let minimum = items.map { item -> CGFloat in
        let length = (item["label"] as? String)?.count ?? 0
        return max(44, min(112, CGFloat(length) * (item["symbol"] == nil ? 14 : 11) + 12))
      }.max() ?? 44
      let width = max(bounds.width, minimum * CGFloat(items.count))
      selector.frame = CGRect(x: 0, y: 0, width: width, height: bounds.height)
      scroller.contentSize = selector.bounds.size
      let slot = width / CGFloat(items.count)
      let selected = CGFloat(max(0, selector.selectedSegmentIndex))
      if revealSelection && !scroller.isDragging && !scroller.isDecelerating {
        scroller.scrollRectToVisible(CGRect(x: selected * slot, y: 0,
                                           width: slot, height: bounds.height), animated: false)
        revealSelection = false
      }
    }
    if let toggle {
      toggle.sizeToFit()
      toggle.center = CGPoint(x: bounds.midX, y: bounds.midY)
    }
    slider?.frame = bounds.insetBy(dx: 3, dy: 0)
    search?.frame = bounds.insetBy(dx: 0, dy: 2)
  }
}
