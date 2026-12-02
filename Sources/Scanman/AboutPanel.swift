import AppKit

/// The About window: the standard panel (name, icon, version, and the copyright line from
/// Info.plist, which names the author), with the license and the website as links below.
enum AboutPanel {
    static let website = URL(string: "https://github.com/hleinone/scanman")!
    static let license = URL(string: "https://github.com/hleinone/scanman/blob/main/LICENSE")!

    /// The panel's credits: the license and the website, one per line, centered, as links.
    static var credits: NSAttributedString {
        let centered = NSMutableParagraphStyle()
        centered.alignment = .center
        let base: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.secondaryLabelColor,
            .paragraphStyle: centered,
        ]
        let text = NSMutableAttributedString()
        text.append(NSAttributedString(string: String(localized: "MIT License"), attributes: base.merging([.link: license]) { $1 }))
        text.append(NSAttributedString(string: "\n", attributes: base))
        let host = website.host! + website.path
        text.append(NSAttributedString(string: host, attributes: base.merging([.link: website]) { $1 }))
        return text
    }

    static func show() {
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
        NSApp.activate(ignoringOtherApps: true)
    }
}
