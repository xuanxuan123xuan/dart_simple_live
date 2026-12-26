import UIKit

/// Keep the field alive across mode, appearance and layout changes. Echoing
/// the composed string through UITextField.text would interrupt Chinese input.
final class NativeSearchField: UISearchTextField {
  var onEdit: ((String) -> Void)?
  var onSubmit: ((String) -> Void)?
  private var autofocus = true

  override init(frame: CGRect) {
    super.init(frame: frame)
    placeholder = "搜点什么吧"
    accessibilityLabel = "搜索"
    returnKeyType = .search
    autocapitalizationType = .none
    autocorrectionType = .no
    clearButtonMode = .whileEditing
    // The toolbar already has a magnifying glass that submits the query.
    leftViewMode = .never
    textAlignment = .left
    addTarget(self, action: #selector(changed), for: .editingChanged)
    addTarget(self, action: #selector(submit), for: .editingDidEndOnExit)
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    guard autofocus, window != nil, isEnabled else { return }
    autofocus = false
    becomeFirstResponder()
  }

  func blur() {
    autofocus = false
    resignFirstResponder()
  }

  @objc private func changed() {
    onEdit?(text ?? "")
  }

  @objc func submit() {
    guard markedTextRange == nil else { return }
    blur()
    onSubmit?(text ?? "")
  }
}
