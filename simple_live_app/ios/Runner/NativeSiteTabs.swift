import Flutter
import UIKit

final class NativeSiteTabs: UISegmentedControl {
  private var labels: [Int: (normal: UIImage, selected: UIImage)] = [:]
  private var highlightedIndex = UISegmentedControl.noSegment

  func configure(_ items: [[String: String]], registrar: FlutterPluginRegistrar,
                 iconOnly: Bool, dark: Bool, accentColor: UIColor) {
    removeAllSegments()
    labels.removeAll()
    highlightedIndex = UISegmentedControl.noSegment
    overrideUserInterfaceStyle = dark ? .dark : .light
    let traits = UITraitCollection(userInterfaceStyle: overrideUserInterfaceStyle)
    let textColor = UIColor.label.resolvedColor(with: traits)
    let accent = accentColor.resolvedColor(with: traits)
    for (index, item) in items.enumerated() {
      let title = item["title"] ?? ""
      if let asset = item["asset"],
         let logo = UIImage(named: registrar.lookupKey(forAsset: asset)) {
        let normal = Self.segmentImage(logo, title: title, color: iconOnly ? nil : textColor)
        if !iconOnly {
          let selected = Self.segmentImage(logo, title: title, color: accent, selected: true)
          labels[index] = (normal, selected)
        }
        insertSegment(with: normal, at: index, animated: false)
      } else {
        insertSegment(withTitle: title, at: index, animated: false)
      }
    }
  }

  func select(_ index: Int) {
    selectedSegmentIndex = index
    updateHighlight()
  }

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
    let index = selectedSegmentIndex
    guard index != highlightedIndex else { return }
    if let previous = labels[highlightedIndex] {
      setImage(previous.normal, forSegmentAt: highlightedIndex)
    }
    if let current = labels[index] {
      setImage(current.selected, forSegmentAt: index)
    }
    highlightedIndex = index
  }
}
