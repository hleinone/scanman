import SwiftUI
import AppKit

/// A text field whose whole text is selected when it's clicked or tabbed into, so typing
/// replaces all of it. Each change is handed over as it's typed (`onChange`, so nothing is
/// lost if the window closes mid-typing), and the text once more on Return or when the field
/// loses focus (`onCommit`), to be checked and tidied.
struct SelectAllField: NSViewRepresentable {
    let text: String
    var placeholder = ""
    var alignment: NSTextAlignment = .left
    /// The text as it's typed, on every change.
    var onChange: (String) -> Void = { _ in }
    /// The typed text, on Return or leaving the field.
    let onCommit: (String) -> Void

    final class Field: NSTextField {
        override func becomeFirstResponder() -> Bool {
            let became = super.becomeFirstResponder()
            // After the click has placed the caret: select it all.
            if became { DispatchQueue.main.async { [weak self] in self?.currentEditor()?.selectAll(nil) } }
            return became
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: SelectAllField
        init(_ parent: SelectAllField) { self.parent = parent }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            parent.onChange(field.stringValue)
        }

        func controlTextDidEndEditing(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            parent.onCommit(field.stringValue)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSTextField {
        let field = Field()
        field.delegate = context.coordinator
        field.bezelStyle = .roundedBezel
        field.alignment = alignment
        field.placeholderString = placeholder
        field.stringValue = text
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.parent = self
        // Not while it's being typed in.
        if field.currentEditor() == nil, field.stringValue != text { field.stringValue = text }
    }
}
