import Flutter
import UIKit
import ImageIO
import CoreText

private typealias Row = [String: Any]
private typealias DispatchRow = (String, String, Any?) -> Void

@available(iOS 26.0, *)
final class NativeListView: UIView, UITableViewDataSource, UITableViewDelegate, UIGestureRecognizerDelegate {
  private struct Group {
    let title: String
    var ids: [String]
  }

  private let registrar: FlutterPluginRegistrar
  private let stack = UIStackView()
  private let header = UIStackView()
  private var search: NativeSearchField?
  private let table: UITableView
  private let refresh = UIRefreshControl()
  private var refreshing = false
  private var rows: [String: Row] = [:]
  private var groups: [Group] = []
  private var headerData: NSDictionary?
  private var appearance: NSDictionary?
  private var heldID: String?
  var send: ((String, [String: Any]) -> Void)?

  init(registrar: FlutterPluginRegistrar, grouped: Bool) {
    self.registrar = registrar
    table = UITableView(frame: .zero, style: grouped ? .insetGrouped : .plain)
    super.init(frame: .zero)
    header.spacing = 6
    header.alignment = .center
    table.backgroundColor = .clear
    table.contentInsetAdjustmentBehavior = .never
    table.keyboardDismissMode = .onDrag
    table.dataSource = self
    table.delegate = self
    table.estimatedRowHeight = 64
    table.rowHeight = UITableView.automaticDimension
    table.register(ListCell.self, forCellReuseIdentifier: "row")
    table.register(ListCell.self, forCellReuseIdentifier: "destination")
    table.register(ListCell.self, forCellReuseIdentifier: "brand")
    table.allowsSelectionDuringEditing = true
    refresh.addAction(UIAction { [weak self] _ in
      self?.emit("", "refresh")
      // A synchronous reload with unchanged results produces no new snapshot.
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
        if let self, !self.refreshing { self.refresh.endRefreshing() }
      }
    }, for: .valueChanged)
    let press = UILongPressGestureRecognizer(target: self, action: #selector(hold(_:)))
    press.delegate = self
    table.addGestureRecognizer(press)
    stack.addArrangedSubview(header)
    stack.addArrangedSubview(table)
    stack.axis = .vertical
    stack.spacing = 8
    addSubview(stack)
    stack.translatesAutoresizingMaskIntoConstraints = false
    header.isLayoutMarginsRelativeArrangement = true
    header.directionalLayoutMargins = .init(top: 6, leading: 12, bottom: 0, trailing: 12)
    NSLayoutConstraint.activate([
      stack.topAnchor.constraint(equalTo: topAnchor, constant: 6),
      stack.bottomAnchor.constraint(equalTo: bottomAnchor),
      stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
      stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6)
    ])
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  private func emit(_ id: String, _ event: String, _ value: Any? = nil) {
    var data: Row = ["row": id, "type": event]
    if let value { data["value"] = value }
    if let revision = rows[id]?["textRevision"] { data["textRevision"] = revision }
    send?("list", data)
  }

  func suspend() {
    endEditing(true)
    if let heldID {
      self.heldID = nil
      emit(heldID, "holdCancel")
    }
  }

  func apply(_ state: [String: Any]) {
    let panel = state["panel"] as? Bool == true
    let contrast = state["contrast"] as? Bool == true
    let colors: NSDictionary = ["panel": panel, "contrast": contrast,
      "background": state["background"] ?? NSNull(), "accent": state["accent"] ?? NSNull()]
    if appearance != colors {
      appearance = colors
      backgroundColor = contrast ? .systemGroupedBackground :
        (UIColor(appRGB: state["background"]) ?? .systemGroupedBackground)
      tintColor = contrast ? nil : UIColor(appRGB: state["accent"])
      layer.cornerRadius = panel ? 12 : 0
      clipsToBounds = panel
    }
    updateHeader(state)
    updateSearch(state)
    let bottom = CGFloat((state["bottomInset"] as? NSNumber)?.doubleValue ?? 0)
    if table.contentInset.bottom != bottom { table.contentInset.bottom = bottom }
    if table.verticalScrollIndicatorInsets.bottom != bottom {
      table.verticalScrollIndicatorInsets.bottom = bottom
    }
    refreshing = state["refreshing"] as? Bool == true
    if state["refreshable"] as? Bool == true {
      if table.refreshControl == nil { table.refreshControl = refresh }
      if !refreshing { refresh.endRefreshing() }
    } else if table.refreshControl != nil {
      refresh.endRefreshing()
      table.refreshControl = nil
    }
    var next: [Group] = []
    var records: [String: Row] = [:]
    var editing = false
    for item in state["items"] as? [Row] ?? [] {
      guard let id = item["id"] as? String, records[id] == nil else { continue }
      let section = item["section"] as? String ?? ""
      if next.last?.title != section { next.append(Group(title: section, ids: [])) }
      next[next.count - 1].ids.append(id)
      records[id] = item
      if item["reorder"] as? Bool == true { editing = true }
    }
    if let heldID, records[heldID] == nil { suspend() }
    let changed = groups.count != next.count || zip(groups, next).contains { pair in
      pair.0.title != pair.1.title || pair.0.ids != pair.1.ids
    }
    let previous = groups
    rows = records
    groups = next
    if changed {
      // Keep unaffected sections alive, especially an address being typed
      // above the list of devices discovered on the network.
      if previous.count == next.count, table.numberOfSections == previous.count {
        let sections = IndexSet(next.indices.filter {
          previous[$0].title != next[$0].title || previous[$0].ids != next[$0].ids
        })
        if next.count == 1, previous[0].title == next[0].title,
           next[0].ids.starts(with: previous[0].ids),
           table.numberOfRows(inSection: 0) == previous[0].ids.count {
          table.insertRows(at: (previous[0].ids.count..<next[0].ids.count).map {
            IndexPath(row: $0, section: 0)
          }, with: .none)
        } else {
          UIView.performWithoutAnimation { table.reloadSections(sections, with: .none) }
        }
      } else {
        table.reloadData()
      }
    }
    if table.isEditing != editing { table.setEditing(editing, animated: false) }
    // Never tear down a text field, dragged slider or long press just because
    // a timer updated another row.
    for path in table.indexPathsForVisibleRows ?? [] {
      guard let cell = table.cellForRow(at: path) as? ListCell,
            let id = key(at: path), let item = rows[id] else { continue }
      // A section reload or insertion may already have configured this cell.
      if cell.displays(item) { continue }
      bind(cell, item)
    }
  }

  private func updateHeader(_ state: Row) {
    let title = state["title"] as? String ?? ""
    let buttons = state["actions"] as? [Row] ?? []
    let signature: NSDictionary = ["title": title, "buttons": buttons]
    if signature != headerData {
      headerData = signature
      header.arrangedSubviews.forEach { $0.removeFromSuperview() }
      header.isHidden = title.isEmpty && buttons.isEmpty
      if header.isHidden { return }
      let label = UILabel()
      label.text = title
      label.font = .preferredFont(forTextStyle: .headline)
      label.adjustsFontForContentSizeCategory = true
      label.numberOfLines = 2
      label.accessibilityTraits.insert(.header)
      label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
      header.addArrangedSubview(label)
      for data in buttons {
        guard let id = data["id"] as? String else { continue }
        let name = data["label"] as? String ?? ""
        var config = UIButton.Configuration.plain()
        if let symbol = data["symbol"] as? String, let image = UIImage(systemName: symbol) {
          config.image = image
        } else { config.title = name }
        let button = UIButton(configuration: config)
        button.accessibilityLabel = name
        button.isEnabled = data["enabled"] as? Bool != false
        if data["destructive"] as? Bool == true { button.tintColor = .systemRed }
        button.addAction(UIAction { [weak self] _ in self?.emit(id, "tap") }, for: .touchUpInside)
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        header.addArrangedSubview(button)
      }
    }
  }

  private func updateSearch(_ state: Row) {
    guard let hint = state["searchHint"] as? String else {
      search?.isHidden = true
      return
    }
    // Most tables never search. Keep the same field once created so updates
    // don't interrupt an active keyboard or marked text.
    if search == nil {
      let field = NativeSearchField(frame: .zero)
      field.autofocus = false
      field.leftViewMode = .always
      field.onEdit = { [weak self] in self?.emit("", "search", $0) }
      stack.insertArrangedSubview(field, at: 1)
      let height = field.heightAnchor.constraint(greaterThanOrEqualToConstant: 40)
      height.priority = .defaultHigh
      height.isActive = true
      search = field
    }
    guard let search else { return }
    if search.isHidden { search.isHidden = false }
    if search.placeholder != hint {
      search.placeholder = hint
      search.accessibilityLabel = hint
    }
    if let text = state["searchText"] as? String, search.markedTextRange == nil,
       search.text != text, !search.isFirstResponder || text.isEmpty {
      search.text = text
    }
  }

  private func key(at path: IndexPath) -> String? {
    guard groups.indices.contains(path.section), groups[path.section].ids.indices.contains(path.row)
      else { return nil }
    return groups[path.section].ids[path.row]
  }

  private func bind(_ cell: ListCell, _ item: Row) {
    cell.configure(item, registrar: registrar) { [weak self] id, event, value in
      self?.emit(id, event, value)
    }
  }

  func numberOfSections(in tableView: UITableView) -> Int { groups.count }
  func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    groups[section].ids.count
  }
  func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
    let text = groups[section].title
    return text.isEmpty ? nil : text
  }
  func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
    let item = key(at: path).flatMap { rows[$0] }
    // Keep the logo, menu icons and live thumbnails in separate reuse pools.
    let destination = item?["disclosure"] as? Bool == true
    let reuse = destination ? (item?["asset"] == nil ? "destination" : "brand") : "row"
    let cell = table.dequeueReusableCell(withIdentifier: reuse, for: path) as! ListCell
    if table.style == .plain { cell.backgroundColor = .clear }
    if let item { bind(cell, item) }
    return cell
  }
  func tableView(_ tableView: UITableView, didSelectRowAt path: IndexPath) {
    table.deselectRow(at: path, animated: true)
    guard let id = key(at: path), let item = rows[id], item["enabled"] as? Bool != false else { return }
    switch item["kind"] as? String ?? "option" {
    case "check", "toggle": emit(id, "change", item["value"] as? Bool != true)
    case "button", "option": emit(id, "tap")
    default: break
    }
  }

  func tableView(_ tableView: UITableView, canMoveRowAt path: IndexPath) -> Bool {
    guard let id = key(at: path) else { return false }
    return rows[id]?["reorder"] as? Bool == true && rows[id]?["enabled"] as? Bool != false
  }
  func tableView(_ tableView: UITableView, targetIndexPathForMoveFromRowAt source: IndexPath,
                 toProposedIndexPath proposed: IndexPath) -> IndexPath {
    guard source.section == proposed.section, self.tableView(tableView, canMoveRowAt: proposed)
    else { return source }
    return proposed
  }
  func tableView(_ tableView: UITableView, moveRowAt source: IndexPath, to target: IndexPath) {
    guard source != target, let id = key(at: source) else { return }
    groups[source.section].ids.remove(at: source.row)
    groups[target.section].ids.insert(id, at: target.row)
    let position = groups[target.section].ids.prefix(target.row).filter { rows[$0]?["reorder"] as? Bool == true }.count
    emit(id, "move", position)
  }
  func tableView(_ tableView: UITableView, editingStyleForRowAt indexPath: IndexPath)
      -> UITableViewCell.EditingStyle { .none }
  func tableView(_ tableView: UITableView, shouldIndentWhileEditingRowAt indexPath: IndexPath)
      -> Bool { false }
  func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt path: IndexPath)
      -> UISwipeActionsConfiguration? {
    guard let id = key(at: path), let actions = rows[id]?["actions"] as? [Row] else { return nil }
    let buttons = actions.compactMap { data -> UIContextualAction? in
      guard let action = data["id"] as? String, data["enabled"] as? Bool != false else { return nil }
      let style: UIContextualAction.Style = data["destructive"] as? Bool == true ? .destructive : .normal
      return UIContextualAction(style: style, title: data["label"] as? String) { [weak self] _, _, finish in
        finish(true)
        self?.emit(action, "tap")
      }
    }
    let config = UISwipeActionsConfiguration(actions: buttons)
    config.performsFirstActionWithFullSwipe = false
    return config
  }

  override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
    guard gestureRecognizer.view === table, gestureRecognizer is UILongPressGestureRecognizer
      else { return super.gestureRecognizerShouldBegin(gestureRecognizer) }
    guard let path = table.indexPathForRow(at: gestureRecognizer.location(in: table)),
          let id = key(at: path), let item = rows[id] else { return false }
    return item["hold"] as? Bool == true && item["enabled"] as? Bool != false
  }

  @objc private func hold(_ gesture: UILongPressGestureRecognizer) {
    switch gesture.state {
    case .began:
      guard let path = table.indexPathForRow(at: gesture.location(in: table)),
            let id = key(at: path), rows[id]?["hold"] as? Bool == true else { return }
      heldID = id
      emit(id, "holdStart")
    case .ended, .failed, .cancelled:
      guard let id = heldID else { return }
      heldID = nil
      emit(id, gesture.state == .ended ? "holdEnd" : "holdCancel")
    default: break
    }
  }
}

@available(iOS 26.0, *)
private final class ListCell: UITableViewCell, UITextViewDelegate, UITextFieldDelegate {
  private let line = UIStackView()
  private let column = UIStackView()
  private let title = UILabel()
  private let detail = UILabel()
  private let icon = UIImageView()
  private var badgeDot: UIView?
  private var control: UIView?
  private var download: URLSessionDataTask?
  private var item: Row = [:]
  private var send: DispatchRow?
  private var kind: String { item["kind"] as? String ?? "option" }
  var rowID: String { item["id"] as? String ?? "" }
  func displays(_ data: Row) -> Bool { (item as NSDictionary).isEqual(data) }
  private var enabled: Bool { item["enabled"] as? Bool != false }
  private static let images: NSCache<NSString, UIImage> = {
    let cache = NSCache<NSString, UIImage>()
    cache.countLimit = 120
    return cache
  }()

  override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
    super.init(style: style, reuseIdentifier: reuseIdentifier)
    let brand = reuseIdentifier == "brand"
    let destination = brand || reuseIdentifier == "destination"
    let iconSize: CGFloat = brand ? 56 : (destination ? 24 : 34)
    line.alignment = .center
    line.spacing = destination ? 16 : 10
    line.addArrangedSubview(icon)
    line.addArrangedSubview(column)
    column.axis = .vertical
    column.spacing = 5
    column.addArrangedSubview(title)
    column.addArrangedSubview(detail)
    title.font = .preferredFont(forTextStyle: .body)
    detail.font = .preferredFont(forTextStyle: .subheadline)
    if destination {
      title.font = UIFontMetrics(forTextStyle: .body).scaledFont(for: .systemFont(ofSize: 16))
      detail.font = UIFontMetrics(forTextStyle: .subheadline).scaledFont(for: .systemFont(ofSize: 14))
      let arrow = UIImageView(image: UIImage(systemName: "chevron.forward",
        withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)))
      arrow.contentMode = .center
      arrow.tintColor = brand ? .secondaryLabel : .systemGray
      arrow.widthAnchor.constraint(equalToConstant: 24).isActive = true
      line.addArrangedSubview(arrow)
      // The table already has a 6pt outer inset. Match the Flutter tiles'
      // 20pt leading edge, 28pt trailing edge and 16pt top clearance.
      contentView.preservesSuperviewLayoutMargins = false
      contentView.directionalLayoutMargins = .init(
        top: brand ? 18 : 8, leading: 14, bottom: brand ? 16 : 8, trailing: 22)
    }
    detail.textColor = .secondaryLabel
    for label in [title, detail] {
      label.adjustsFontForContentSizeCategory = true
      label.numberOfLines = 0
      label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }
    contentView.addSubview(line)
    line.translatesAutoresizingMaskIntoConstraints = false
    let guide = contentView.layoutMarginsGuide
    // Include both halves of the Flutter Divider in the row's tap target.
    let minimum = contentView.heightAnchor.constraint(greaterThanOrEqualToConstant: destination ? 72 : 48)
    minimum.priority = .defaultHigh
    let iconWidth = icon.widthAnchor.constraint(equalToConstant: iconSize)
    iconWidth.priority = .defaultHigh
    NSLayoutConstraint.activate([
      line.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
      line.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
      line.topAnchor.constraint(equalTo: guide.topAnchor),
      line.bottomAnchor.constraint(equalTo: guide.bottomAnchor),
      minimum, iconWidth, icon.heightAnchor.constraint(equalToConstant: iconSize)
    ])
    icon.contentMode = .scaleAspectFit
    if destination {
      separatorInset = UIEdgeInsets(top: 0, left: 10, bottom: 0, right: 10)
    } else {
      icon.clipsToBounds = true
      icon.layer.cornerRadius = 8
    }
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  override func prepareForReuse() {
    super.prepareForReuse()
    download?.cancel()
    download = nil
    send = nil
    item = [:]
    icon.image = nil
    badgeDot?.isHidden = true
    control?.removeFromSuperview()
    control = nil
  }

  func configure(_ data: Row, registrar: FlutterPluginRegistrar, send: @escaping DispatchRow) {
    let old = item
    let oldKind = kind
    self.send = send
    item = data
    let same = old["id"] as? String == rowID && oldKind == kind
    if !same || old["labels"] as? [String] != data["labels"] as? [String] {
      control?.removeFromSuperview()
      control = nil
    }
    let label = data["label"] as? String ?? ""
    title.text = label
    title.isHidden = label.isEmpty
    title.textColor = !enabled ? .secondaryLabel :
      (data["destructive"] as? Bool == true ? .systemRed : (kind == "button" ? .tintColor : .label))
    detail.text = data["subtitle"] as? String
    // A menu's secondary value (cache size) stays available to VoiceOver
    // and in the confirmation dialog without adding a second visible line.
    detail.isHidden = detail.text?.isEmpty != false || reuseIdentifier == "destination"
    let selected = data["selected"] as? Bool == true
    let tappable = enabled && ["button", "option", "toggle", "check"].contains(kind)
    selectionStyle = tappable ? .default : .none
    showsReorderControl = data["reorder"] as? Bool == true
    let destination = data["disclosure"] as? Bool == true
    if destination { icon.tintColor = UIColor(appRGB: data["iconTint"]) ?? .label }
    accessoryType = selected ? .checkmark : .none
    accessibilityCustomActions = nil
    isAccessibilityElement = !["text", "slider", "toggle", "segments"].contains(kind)
      && data["actions"] == nil && !showsReorderControl
    accessibilityTraits = tappable ? .button : .staticText
    if selected { accessibilityTraits.insert(.selected) }
    if !enabled { accessibilityTraits.insert(.notEnabled) }
    accessibilityLabel = [label, detail.text].compactMap { $0 }.joined(separator: "，")
    accessibilityValue = data["badge"] as? Bool == true ? "有更新" : nil
    if data["hold"] as? Bool == true && enabled {
      let name = data["holdLabel"] as? String ?? "预览"
      accessibilityCustomActions = [UIAccessibilityCustomAction(name: name) { [weak self] _ in
        guard let self else { return false }
        self.send?(self.rowID, "holdStart", nil)
        self.send?(self.rowID, "holdEnd", nil)
        return true
      }]
    }
    if kind == "check" {
      let value = data["value"] as? Bool
      let symbol = value == nil ? "minus.circle.fill" : (value == true ? "checkmark.circle.fill" : "circle")
      icon.image = UIImage(systemName: symbol)
      icon.isHidden = false
      accessibilityValue = value == nil ? "部分选中" : (value == true ? "已选中" : "未选中")
    } else if !same || old["iconCode"] as? Int != data["iconCode"] as? Int ||
        ["asset", "symbol", "image", "iconFamily"].contains(where: {
      old[$0] as? String != data[$0] as? String
    }) {
      updateIcon(registrar)
    }

    switch kind {
    case "toggle":
      let toggle = control as? UISwitch ?? UISwitch()
      if control == nil {
        install(toggle, in: line)
        toggle.addAction(UIAction { [weak self, weak toggle] _ in
          guard let self, let toggle else { return }
          let value = toggle.isOn
          toggle.setOn(self.item["value"] as? Bool == true, animated: false)
          self.send?(self.rowID, "change", value)
        }, for: .valueChanged)
      }
      toggle.accessibilityLabel = accessibilityLabel
      toggle.isEnabled = enabled
      toggle.setOn(data["value"] as? Bool == true, animated: window != nil)
    case "slider":
      let slider = control as? UISlider ?? UISlider()
      if control == nil {
        install(slider, in: column)
        slider.addAction(UIAction { [weak self, weak slider] _ in
          guard let self, let slider else { return }
          let step = (self.item["step"] as? NSNumber)?.floatValue ?? 0
          if step > 0 {
            let offset = ((slider.value - slider.minimumValue) / step).rounded()
            slider.value = slider.minimumValue + offset * step
          }
          self.display(slider, live: true)
          self.send?(self.rowID, "change", Double(slider.value))
        }, for: .valueChanged)
      }
      slider.accessibilityLabel = label
      slider.isEnabled = enabled
      if !slider.isTracking {
        slider.minimumValue = (data["min"] as? NSNumber)?.floatValue ?? 0
        slider.maximumValue = (data["max"] as? NSNumber)?.floatValue ?? 1
        slider.value = (data["value"] as? NSNumber)?.floatValue ?? 0
      }
      display(slider, live: slider.isTracking)
    case "segments":
      let labels = data["labels"] as? [String] ?? []
      let segments: UISegmentedControl
      if let existing = (control as? UIScrollView)?.subviews.first(where: { $0 is UISegmentedControl }) as? UISegmentedControl {
        segments = existing
      } else {
        segments = UISegmentedControl(items: labels)
        let scroll = UIScrollView()
        scroll.showsHorizontalScrollIndicator = false
        scroll.delaysContentTouches = false
        install(scroll, in: column)
        scroll.addSubview(segments)
        segments.translatesAutoresizingMaskIntoConstraints = false
        let guide = scroll.contentLayoutGuide
        let minimum = labels.map { ($0 as NSString).size(withAttributes: [
          .font: UIFont.systemFont(ofSize: 14)]).width }.max() ?? 0
        NSLayoutConstraint.activate([
          scroll.heightAnchor.constraint(equalToConstant: 40),
          segments.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
          segments.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
          segments.topAnchor.constraint(equalTo: guide.topAnchor),
          segments.bottomAnchor.constraint(equalTo: guide.bottomAnchor),
          segments.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor),
          segments.widthAnchor.constraint(greaterThanOrEqualTo: scroll.frameLayoutGuide.widthAnchor),
          segments.widthAnchor.constraint(greaterThanOrEqualToConstant: CGFloat(labels.count) * (minimum + 22))
        ])
        segments.addAction(UIAction { [weak self, weak segments] _ in
          guard let self, let segments else { return }
          self.send?(self.rowID, "change", segments.selectedSegmentIndex)
        }, for: .valueChanged)
      }
      segments.accessibilityLabel = label
      segments.isEnabled = enabled
      segments.selectedSegmentIndex = data["value"] as? Int ?? UISegmentedControl.noSegment
    case "text":
      editor(reset: !same || old["textRevision"] as? Int != data["textRevision"] as? Int)
    case "progress":
      if let amount = data["value"] as? NSNumber {
        let progress = control as? UIProgressView ?? UIProgressView(progressViewStyle: .default)
        if control !== progress { install(progress, in: column) }
        progress.progress = amount.floatValue
      } else {
        let spinner = control as? UIActivityIndicatorView ?? UIActivityIndicatorView(style: .medium)
        if control !== spinner { install(spinner, in: line) }
        spinner.startAnimating()
      }
    default:
      if let extras = data["actions"] as? [Row], !extras.isEmpty {
        let menu = UIButton(configuration: .plain())
        menu.setImage(UIImage(systemName: "ellipsis"), for: .normal)
        menu.accessibilityLabel = label + "，更多操作"
        menu.showsMenuAsPrimaryAction = true
        menu.menu = UIMenu(children: extras.compactMap { action -> UIAction? in
          guard let id = action["id"] as? String else { return nil }
          let symbol = (action["symbol"] as? String).flatMap { UIImage(systemName: $0) }
          var attributes: UIMenuElement.Attributes = []
          if action["destructive"] as? Bool == true { attributes.insert(.destructive) }
          if action["enabled"] as? Bool == false { attributes.insert(.disabled) }
          return UIAction(title: action["label"] as? String ?? "", image: symbol,
                          attributes: attributes) { _ in send(id, "tap", nil) }
        })
        install(menu, in: line)
      } else if destination {
        showBadge(data["badge"] as? Bool == true)
      } else if data["badge"] as? Bool == true {
        let badge = UIImageView(image: UIImage(systemName: "circle.fill"))
        badge.tintColor = .systemRed
        install(badge, in: line)
      } else {
        control?.removeFromSuperview()
        control = nil
      }
    }
  }

  private func showBadge(_ visible: Bool) {
    if visible && badgeDot == nil {
      let dot = UIView()
      dot.isUserInteractionEnabled = false
      dot.backgroundColor = .systemRed
      dot.layer.cornerRadius = 4
      dot.translatesAutoresizingMaskIntoConstraints = false
      icon.addSubview(dot)
      NSLayoutConstraint.activate([
        dot.widthAnchor.constraint(equalToConstant: 8),
        dot.heightAnchor.constraint(equalToConstant: 8),
        dot.trailingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 2),
        dot.topAnchor.constraint(equalTo: icon.topAnchor, constant: -2)
      ])
      badgeDot = dot
    }
    badgeDot?.isHidden = !visible
  }

  private func install(_ view: UIView, in stack: UIStackView) {
    control?.removeFromSuperview()
    control = view
    stack.addArrangedSubview(view)
  }

  private func display(_ slider: UISlider, live: Bool) {
    let labels = item["labels"] as? [String] ?? []
    let step = (item["step"] as? NSNumber)?.floatValue ?? 1
    let index = Int(((slider.value - slider.minimumValue) / max(0.0001, step)).rounded())
    let formatted = labels.indices.contains(index) ? labels[index] : String(format: "%g", Double(slider.value))
    let value = (live ? nil : item["displayValue"] as? String) ?? formatted
    slider.accessibilityValue = value
    title.text = (item["label"] as? String ?? "") + "  " + value
  }

  private func editor(reset: Bool) {
    let value = item["value"] as? String ?? ""
    let hint = item["placeholder"] as? String
    let secure = item["secure"] as? Bool == true
    let writable = enabled && item["readOnly"] as? Bool != true
    if item["multiline"] as? Bool == true && !secure {
      let text = control as? UITextView ?? UITextView()
      if control == nil {
        install(text, in: column)
        text.font = .preferredFont(forTextStyle: .body)
        text.adjustsFontForContentSizeCategory = true
        text.backgroundColor = .tertiarySystemFill
        text.layer.cornerRadius = 10
        text.autocorrectionType = .no
        text.autocapitalizationType = .none
        text.heightAnchor.constraint(equalToConstant: 140).isActive = true
        text.delegate = self
      }
      text.isEditable = writable
      text.accessibilityLabel = title.text
      text.accessibilityHint = hint
      if reset || (!text.isFirstResponder && text.text != value) { text.text = value }
    } else {
      let field = control as? UITextField ?? UITextField()
      if control == nil {
        install(field, in: column)
        field.delegate = self
        field.borderStyle = .roundedRect
        field.autocorrectionType = .no
        field.autocapitalizationType = .none
        field.clearButtonMode = .whileEditing
        field.isSecureTextEntry = secure
        if secure {
          let reveal = UIButton(type: .system)
          reveal.setImage(UIImage(systemName: "eye"), for: .normal)
          reveal.accessibilityLabel = "显示密码"
          reveal.addAction(UIAction { [weak field, weak reveal] _ in
            guard let field else { return }
            field.isSecureTextEntry.toggle()
            reveal?.accessibilityLabel = field.isSecureTextEntry ? "显示密码" : "隐藏密码"
            reveal?.setImage(UIImage(systemName: field.isSecureTextEntry ? "eye" : "eye.slash"), for: .normal)
          }, for: .touchUpInside)
          reveal.frame = CGRect(x: 0, y: 0, width: 44, height: 44)
          field.rightView = reveal
          field.rightViewMode = .always
        }
        field.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        field.addAction(UIAction { [weak self, weak field] _ in
          guard let self, let field, field.markedTextRange == nil else { return }
          self.send?(self.rowID, "change", field.text ?? "")
        }, for: .editingChanged)
      }
      field.keyboardType = item["keyboard"] as? String == "url" ? .URL :
        (item["keyboard"] as? String == "number" ? .numberPad : .default)
      field.placeholder = hint
      field.isEnabled = writable
      field.accessibilityLabel = title.text
      if reset || (!field.isFirstResponder && field.text != value) { field.text = value }
    }
  }

  func textViewDidChange(_ textView: UITextView) {
    if textView.markedTextRange == nil { send?(rowID, "change", textView.text ?? "") }
  }

  func textFieldShouldReturn(_ textField: UITextField) -> Bool {
    guard textField.markedTextRange == nil else { return false }
    textField.resignFirstResponder()
    send?(rowID, "submit", textField.text ?? "")
    return true
  }

  // Use the same two bundled icon fonts as Flutter without registering
  // process-wide fonts. A missing asset or subset glyph falls back to the
  // supplied system symbol. Apply the list's icon tint without rerasterizing.
  private static var iconFonts: [String: CTFont] = [:]

  private func menuIcon(_ registrar: FlutterPluginRegistrar) -> UIImage? {
    guard let family = item["iconFamily"] as? String, let code = item["iconCode"] as? Int,
          var character = UniChar(exactly: code) else { return nil }
    let key = "glyph:\(family):\(code)" as NSString
    if let image = Self.images.object(forKey: key) { return image }
    if Self.iconFonts[family] == nil {
      let asset: String
      switch family {
      case "Remix": asset = "packages/remixicon/fonts/Remix.ttf"
      case "MaterialIcons": asset = "fonts/MaterialIcons-Regular.otf"
      default: return nil
      }
      let resource = registrar.lookupKey(forAsset: asset)
      guard let url = Bundle.main.url(forResource: resource, withExtension: nil),
            let provider = CGDataProvider(url: url as CFURL), let face = CGFont(provider) else { return nil }
      Self.iconFonts[family] = CTFontCreateWithGraphicsFont(face, 24, nil, nil)
    }
    var glyph = CGGlyph()
    guard let font = Self.iconFonts[family],
          CTFontGetGlyphsForCharacters(font, &character, &glyph, 1),
          let path = CTFontCreatePathForGlyph(font, glyph, nil) else { return nil }
    let bounds = path.boundingBoxOfPath
    let renderer = UIGraphicsImageRenderer(size: CGSize(width: 24, height: 24))
    let image = renderer.image { renderer in
      let context = renderer.cgContext
      context.translateBy(x: 12 - bounds.midX, y: 12 + bounds.midY)
      context.scaleBy(x: 1, y: -1)
      context.addPath(path)
      context.fillPath()
    }.withRenderingMode(.alwaysTemplate)
    Self.images.setObject(image, forKey: key)
    return image
  }

  private func updateIcon(_ registrar: FlutterPluginRegistrar) {
    download?.cancel()
    icon.image = nil
    if let asset = item["asset"] as? String {
      icon.image = UIImage(named: registrar.lookupKey(forAsset: asset))
    } else if let image = menuIcon(registrar) {
      icon.image = image
    } else if let symbol = item["symbol"] as? String {
      icon.image = UIImage(systemName: symbol)
    }
    icon.isHidden = icon.image == nil
    guard let path = item["image"] as? String, let url = URL(string: path),
          ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return }
    icon.isHidden = false
    if let image = Self.images.object(forKey: path as NSString) { icon.image = image; return }
    download = URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
      guard let data, let source = CGImageSourceCreateWithData(data as CFData, nil),
            let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
              kCGImageSourceCreateThumbnailFromImageAlways: true,
              kCGImageSourceThumbnailMaxPixelSize: 120,
              kCGImageSourceCreateThumbnailWithTransform: true
            ] as CFDictionary) else { return }
      DispatchQueue.main.async { [weak self] in
        guard let self, self.item["image"] as? String == path else { return }
        let thumb = UIImage(cgImage: image)
        Self.images.setObject(thumb, forKey: path as NSString)
        self.icon.image = thumb
      }
    }
    download?.resume()
  }
}
