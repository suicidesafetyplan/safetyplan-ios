import SwiftUI
import UIKit

/// A field for the person's own words. It grows with them and stays above the keyboard.
///
/// It is a UITextView because of Return. A TextField ends the writing when Return comes from a hardware keyboard, and
/// in a TextEditor the letters typed while SwiftUI takes the line break out are lost. Here `onReturn` runs before
/// anything else can be typed, and the cursor never leaves the field. From a contact's name, Return puts the cursor in
/// the number at once for the same reason: with TextField and FocusState the first digits were lost.
struct WritingField: View {
    enum Kind {
        /// The person's own words, in their typeface.
        case words
        case name, number
    }

    @Binding var text: String
    /// Whether the cursor is here. Set it to put the cursor here.
    @Binding var isWriting: Bool
    /// For VoiceOver.
    let label: String
    var showsPlaceholder = true
    var minHeight: CGFloat = 0
    var kind = Kind.words
    /// The name of this field, for `next`.
    var id: AnyHashable?
    /// For a name or number: the field that Return and Tab go to. Without it, Return ends the writing.
    var next: AnyHashable?
    /// What stays in view under the line being typed.
    var roomBelow: CGFloat = 14
    /// "Done" above the number keypad, which has no Return. Not where the screen has a button of its own.
    var hasDone = true
    /// Takes the words before and after the cursor. The field keeps what comes after. False ends the writing.
    /// Without it, Return starts a new line.
    var onReturn: ((String, String) -> Bool)?
    /// Delete in an empty field. Returns the words the field goes on with, or nil to do nothing.
    var onDeleteEmpty: (() -> String?)?

    var body: some View {
        ZStack(alignment: .topLeading) {
            if text.isEmpty && showsPlaceholder {
                Text("plan.writeYourOwn").type(18.5).foregroundStyle(Color.quiet)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 8).accessibilityHidden(true)
                    .transition(.identity)  // At once: fading, it would lie over the first letters.
            }
            Representable(field: self)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private struct Representable: UIViewRepresentable {
        let field: WritingField

        func makeCoordinator() -> Coordinator { Coordinator(field) }

        func makeUIView(context: Context) -> GrowingTextView {
            let view = GrowingTextView()
            view.delegate = context.coordinator
            view.isScrollEnabled = false
            view.backgroundColor = .clear
            view.textColor = UIColor(Color.ink)
            let space: CGFloat = field.kind == .words ? 8 : 11
            view.textContainerInset = UIEdgeInsets(top: space, left: 0, bottom: space, right: 0)
            view.textContainer.lineFragmentPadding = 0
            view.text = field.text
            if field.kind != .words {
                view.autocorrectionType = .no
                view.spellCheckingType = .no
                view.textContentType = field.kind == .name ? .name : .telephoneNumber
                view.autocapitalizationType = field.kind == .name ? .words : .none
                view.keyboardType = field.kind == .name ? .default : .phonePad
                view.returnKeyType = field.next == nil ? .done : .next
                if field.kind == .number, field.hasDone { view.inputAccessoryView = Self.done(view) }
            }
            view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            view.onDeleteEmpty = { [coordinator = context.coordinator] in coordinator.field.onDeleteEmpty?() }
            view.wantsCursor = { [coordinator = context.coordinator] in coordinator.field.isWriting }
            return view
        }

        /// The number keypad has no Return.
        private static func done(_ view: UITextView) -> UIToolbar {
            let bar = UIToolbar(frame: CGRect(x: 0, y: 0, width: 320, height: 44))
            let button = UIBarButtonItem(title: localized("common.done"), primaryAction: UIAction { [weak view] _ in view?.resignFirstResponder() })
            button.tintColor = UIColor(Color.action)
            bar.items = [.flexibleSpace(), button]
            bar.sizeToFit()
            return bar
        }

        func updateUIView(_ view: GrowingTextView, context: Context) {
            context.coordinator.field = field
            view.fieldID = field.id
            view.roomBelow = field.roomBelow
            if view.text != field.text { context.coordinator.takeText(into: view) }
            let font = Self.font(for: field, size: context.environment.dynamicTypeSize)
            if view.font != font { view.font = font }
            view.accessibilityLabel = field.label
            view.updateCursor()
        }

        func sizeThatFits(_ proposal: ProposedViewSize, uiView: GrowingTextView, context: Context) -> CGSize? {
            guard let width = proposal.width, width > 0, width.isFinite else { return nil }
            let height = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
            return CGSize(width: width, height: max(height, field.minHeight))
        }

        /// The same as `ownWords`.
        private static func font(for field: WritingField, size: DynamicTypeSize) -> UIFont {
            var font = UIFont.systemFont(ofSize: field.kind == .words ? 18.5 : 18)
            if field.kind == .words, OwnWords.hasSerif(field.text), let serif = font.fontDescriptor.withDesign(.serif) { font = UIFont(descriptor: serif, size: 18.5) }
            let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(size))
            return UIFontMetrics(forTextStyle: .body).scaledFont(for: font, compatibleWith: traits)
        }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var field: WritingField

        init(_ field: WritingField) { self.field = field }

        func textView(_ view: UITextView, shouldChangeTextIn range: NSRange, replacementText new: String) -> Bool {
            if field.kind != .words { return takesInContact(view, new) }
            // Tab, on a keyboard with one, isn't a letter in a list.
            if new == "\t", field.onReturn != nil { return false }
            guard new == "\n", view.markedTextRange == nil, let onReturn = field.onReturn else { return true }
            let text = view.text as NSString
            let rest = text.substring(from: NSMaxRange(range))
            let goesOn = onReturn(text.substring(to: range.location), rest)
            // Now, not at the next update of the screen: the next letter may be on its way.
            view.text = rest
            view.selectedRange = NSRange(location: 0, length: 0)
            view.invalidateIntrinsicContentSize()
            if !goesOn { view.resignFirstResponder() }
            return false
        }

        /// The app changed the text. While the cursor is here it may only seem so: during an update of the screen the
        /// binding gives the text from when the update began, and writing that would undo what was typed since. So this
        /// looks again after the update.
        func takeText(into view: UITextView) {
            guard view.isFirstResponder else { return view.text = field.text }
            Task { [weak self, weak view] in
                // Never in the middle of a word that is being composed.
                guard let self, let view, view.text != field.text, view.markedTextRange == nil else { return }
                view.text = field.text
                view.invalidateIntrinsicContentSize()
            }
        }

        /// A name and a number are one line each.
        private func takesInContact(_ view: UITextView, _ new: String) -> Bool {
            if new == "\n" || new == "\t" {
                // At once, so that the next key already goes there.
                let next = field.next.flatMap { id in view.window.flatMap { GrowingTextView.find(id, in: $0) } }
                if let next { next.becomeFirstResponder() } else if new == "\n" { view.resignFirstResponder() }
                return false
            }
            guard new.contains(where: \.isNewline) else { return true }
            view.insertText(new.split(whereSeparator: \.isNewline).joined(separator: " "))
            return false
        }

        func textViewDidChange(_ view: UITextView) {
            field.text = view.text
            view.invalidateIntrinsicContentSize()
        }

        func textViewDidChangeSelection(_ view: UITextView) { (view as? GrowingTextView)?.showCursor() }

        func textViewDidBeginEditing(_ view: UITextView) {
            if !field.isWriting { field.isWriting = true }
            (view as? GrowingTextView)?.showCursor()
        }

        func textViewDidEndEditing(_ view: UITextView) { if field.isWriting { field.isWriting = false } }
    }
}

final class GrowingTextView: UITextView {
    var wantsCursor: () -> Bool = { false }
    var onDeleteEmpty: () -> String? = { nil }
    var fieldID: AnyHashable?
    var roomBelow: CGFloat = 14

    static func find(_ id: AnyHashable, in view: UIView) -> GrowingTextView? {
        if let field = view as? GrowingTextView { return field.fieldID == id ? field : nil }
        for part in view.subviews { if let found = find(id, in: part) { return found } }
        return nil
    }
    private var keyboard: (any NSObjectProtocol)?

    /// Takes a word that is still being composed as it stands. The app can't clear the field before that.
    @objc func finishWord() {
        guard markedTextRange != nil else { return }
        unmarkText()
        delegate?.textViewDidChange?(self)
    }

    override func deleteBackward() {
        guard text.isEmpty, let words = onDeleteEmpty() else { return super.deleteBackward() }
        insertText(words)
        // Undo would take these words away again and leave nothing.
        undoManager?.removeAllActions()
        // The keyboard still thinks it is at a start, and would begin the next letter with a capital.
        Task { [weak self] in
            guard let self else { return }
            inputDelegate?.selectionWillChange(self)
            inputDelegate?.selectionDidChange(self)
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        updateCursor()
        if window == nil {
            keyboard.map(NotificationCenter.default.removeObserver)
            keyboard = nil
        } else if keyboard == nil {
            keyboard = NotificationCenter.default.addObserver(forName: UIResponder.keyboardDidShowNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.showCursor() }
            }
        }
    }

    /// Takes or gives up the cursor as the screen asks. Not during an update of the screen, which this could change.
    func updateCursor() {
        guard window != nil, wantsCursor() != isFirstResponder else { return }
        Task { [weak self] in
            guard let self, window != nil, wantsCursor() != isFirstResponder else { return }
            _ = isFirstResponder ? resignFirstResponder() : becomeFirstResponder()
        }
    }

    /// Scrolls the line with the cursor into view, once the screen has made room for it.
    func showCursor() {
        guard isFirstResponder else { return }
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(50))
            guard let self, isFirstResponder, let end = selectedTextRange?.end, let page = enclosingScrollView else { return }
            let cursor = caretRect(for: end)
            guard cursor.minY.isFinite, cursor.height.isFinite else { return }
            let line = CGRect(x: cursor.minX, y: cursor.minY - 14, width: cursor.width, height: cursor.height + 14 + roomBelow)
            page.scrollRectToVisible(page.convert(line, from: self), animated: true)
        }
    }

    private var enclosingScrollView: UIScrollView? {
        var view = superview
        while let current = view, !(current is UIScrollView) { view = current.superview }
        return view as? UIScrollView
    }
}
