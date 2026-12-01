import SwiftUI
import AppKit

/// A text field whose whole text is selected when it's clicked or tabbed into, so typing
/// replaces all of it; what's typed is handed over on Return or when it loses focus.
struct SelectAllField: NSViewRepresentable {
    let text: String
    var placeholder = ""
    var alignment: NSTextAlignment = .left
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
