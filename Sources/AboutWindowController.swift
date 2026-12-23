import Cocoa

final class AboutWindowController: NSObject {
    private let window: NSWindow
    private let projectURL: URL?
    private let kofiURL = SponsorLink.kofiDestination
    private let localURL = SponsorLink.localDestination

    override init() {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "3"
        let rawProjectURL = Bundle.main.infoDictionary?["HeatGuardProjectURL"] as? String ?? ""
        if let url = URL(string: rawProjectURL), url.host == "github.com", !rawProjectURL.contains("OWNER") {
            projectURL = url
        } else {
            projectURL = nil
        }
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 300),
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
        var linkViews: [NSView] = [project, projectDescription, macmon]
        if kofiURL != nil || localURL != nil {
            // Each button exists only when its real destination is configured.
            if kofiURL != nil {
                linkViews.append(linkButton(title: L("about.sponsor.kofi"), action: #selector(openKofiSponsor)))
            }
            if localURL != nil {
                linkViews.append(linkButton(title: L("about.sponsor.local"), action: #selector(openLocalSponsor)))
            }
            let note = NSTextField(labelWithString: L("about.sponsor.note"))
            note.textColor = .secondaryLabelColor
            linkViews.append(note)
        }
        let links = NSStackView(views: linkViews)
        links.orientation = .vertical
        links.alignment = .leading
        links.spacing = 8
        let close = NSButton(title: L("button.ok"), target: self, action: #selector(closeWindow))
        close.keyEquivalent = "\r"

        let root = NSStackView(views: [heading, license, copyright, links, close])
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = 18
        root.edgeInsets = NSEdgeInsets(top: 24, left: 24, bottom: 24, right: 24)
        window.contentView = root
        // Fit the window to the rows, which vary with the sponsor and charity links.
        window.setContentSize(root.fittingSize)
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

    @objc private func openKofiSponsor() {
        if let kofiURL { NSWorkspace.shared.open(kofiURL) }
    }

    @objc private func openLocalSponsor() {
        if let localURL { NSWorkspace.shared.open(localURL) }
    }

    @objc private func closeWindow() { window.orderOut(nil) }
}
