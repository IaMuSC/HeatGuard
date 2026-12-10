import Cocoa

final class AboutWindowController: NSObject {
    private let window: NSWindow
    private let projectURL: URL?

    override init() {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        let rawProjectURL = Bundle.main.infoDictionary?["HeatGuardProjectURL"] as? String ?? ""
        if let url = URL(string: rawProjectURL), url.host == "github.com", !rawProjectURL.contains("OWNER") {
            projectURL = url
        } else {
            projectURL = nil
        }
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 260),
                          styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "\(L("app.name"))"
        window.isReleasedWhenClosed = false
        super.init()

        let heading = NSTextField(labelWithString: "\(L("app.name")) · \(version) (\(build))")
        heading.font = .boldSystemFont(ofSize: 16)
        let license = NSTextField(labelWithString: L("about.license"))
        let copyright = NSTextField(labelWithString: L("about.authors"))
        let project = linkButton(title: L("about.project"), action: #selector(openProject))
        project.isEnabled = projectURL != nil
        let projectDescription = NSTextField(labelWithString: projectURL == nil ? L("about.projectDescription") : "")
        projectDescription.textColor = .secondaryLabelColor
        let macmon = linkButton(title: L("about.macmon"), action: #selector(openMacmon))
        let close = NSButton(title: L("button.ok"), target: self, action: #selector(closeWindow))
        close.keyEquivalent = "\r"

        let links = NSStackView(views: [project, projectDescription, macmon])
        links.orientation = .vertical
        links.alignment = .leading
        links.spacing = 8
        let root = NSStackView(views: [heading, license, copyright, links, close])
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = 18
        root.edgeInsets = NSEdgeInsets(top: 24, left: 24, bottom: 24, right: 24)
        window.contentView = root
        window.center()
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func linkButton(title: String, action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.isBordered = false
        button.attributedTitle = NSAttributedString(string: title, attributes: [
            .foregroundColor: NSColor.linkColor,
            .underlineStyle: NSUnderlineStyle.single.rawValue
        ])
        button.alignment = .left
        return button
    }

    @objc private func openProject() {
        if let projectURL { NSWorkspace.shared.open(projectURL) }
    }

    @objc private func openMacmon() {
        NSWorkspace.shared.open(URL(string: "https://github.com/vladkens/macmon")!)
    }

    @objc private func closeWindow() { window.orderOut(nil) }
}
