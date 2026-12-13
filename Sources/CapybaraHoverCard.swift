import Cocoa

/// Invisible tracking view attached to the status bar button (or any view) to
/// report mouse hover without interfering with clicks or menus.
final class HoverTrackingView: NSView {
    var onHoverChanged: ((Bool) -> Void)?
    private var trackingArea: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        onHoverChanged?(true)
    }

    override func mouseExited(with event: NSEvent) {
        onHoverChanged?(false)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
}

/// Floating HUD card shown on mouse hover over the desktop widget or status bar icon.
final class CapybaraHoverCard {
    struct Info {
        let title: String
        let statusColor: NSColor
        let rows: [(label: String, value: String)]
    }

    private let panel: NSPanel
    private let effectView: NSVisualEffectView
    private let stackView: NSStackView
    private let dotView: NSView
    private let titleLabel: NSTextField
    private var rowViews: [(label: NSTextField, value: NSTextField)] = []

    init() {
        panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 220, height: 110),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.ignoresMouseEvents = true
        panel.isReleasedWhenClosed = false

        effectView = NSVisualEffectView(frame: .zero)
        effectView.material = .hudWindow
        effectView.state = .active
        effectView.blendingMode = .behindWindow
        effectView.wantsLayer = true
        effectView.layer?.cornerRadius = 10
        effectView.layer?.masksToBounds = true
        effectView.translatesAutoresizingMaskIntoConstraints = false

        dotView = NSView(frame: .zero)
        dotView.wantsLayer = true
        dotView.layer?.cornerRadius = 4
        dotView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            dotView.widthAnchor.constraint(equalToConstant: 8),
            dotView.heightAnchor.constraint(equalToConstant: 8),
        ])

        titleLabel = NSTextField(labelWithString: "")
        titleLabel.font = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
        titleLabel.textColor = .labelColor
        titleLabel.lineBreakMode = .byTruncatingTail

        let header = NSStackView(views: [dotView, titleLabel])
        header.orientation = .horizontal
        header.alignment = .centerY
        header.spacing = 6

        let separator = NSBox()
        separator.boxType = .separator

        stackView = NSStackView(views: [header, separator])
        stackView.orientation = .vertical
        stackView.alignment = .leading
        stackView.spacing = 6
        stackView.translatesAutoresizingMaskIntoConstraints = false

        effectView.addSubview(stackView)
        panel.contentView = effectView

        NSLayoutConstraint.activate([
            separator.widthAnchor.constraint(equalTo: stackView.widthAnchor),
            stackView.topAnchor.constraint(equalTo: effectView.topAnchor, constant: 10),
            stackView.bottomAnchor.constraint(equalTo: effectView.bottomAnchor, constant: -10),
            stackView.leadingAnchor.constraint(equalTo: effectView.leadingAnchor, constant: 12),
            stackView.trailingAnchor.constraint(equalTo: effectView.trailingAnchor, constant: -12),
        ])
    }

    var isVisible: Bool { panel.isVisible }

    func show(info: Info, near anchorRect: NSRect, preferBelow: Bool) {
        update(info: info)
        let fitting = effectView.fittingSize
        let size = NSSize(width: max(210, fitting.width), height: fitting.height)
        let origin = Self.bestOrigin(cardSize: size, anchor: anchorRect, preferBelow: preferBelow)
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        panel.orderFrontRegardless()
    }

    func update(info: Info) {
        titleLabel.stringValue = info.title
        dotView.layer?.backgroundColor = info.statusColor.cgColor

        while rowViews.count < info.rows.count {
            let label = NSTextField(labelWithString: "")
            label.font = NSFont.systemFont(ofSize: 11.5, weight: .regular)
            label.textColor = .secondaryLabelColor

            let value = NSTextField(labelWithString: "")
            value.font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
            value.textColor = .labelColor
            value.alignment = .right

            let row = NSStackView(views: [label, value])
            row.orientation = .horizontal
            row.distribution = .fill
            row.spacing = 12
            row.translatesAutoresizingMaskIntoConstraints = false
            stackView.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: stackView.widthAnchor).isActive = true
            rowViews.append((label, value))
        }

        for (index, pair) in rowViews.enumerated() {
            if index < info.rows.count {
                pair.label.stringValue = info.rows[index].label
                pair.value.stringValue = info.rows[index].value
                pair.label.superview?.isHidden = false
            } else {
                pair.label.superview?.isHidden = true
            }
        }
    }

    func hide() {
        panel.orderOut(nil)
    }

    private static func bestOrigin(cardSize: NSSize, anchor: NSRect, preferBelow: Bool) -> NSPoint {
        let screenFrame = NSScreen.screens
            .first(where: { $0.frame.intersects(anchor) })?.visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1280, height: 800)

        let gap: CGFloat = 8
        var x: CGFloat
        var y: CGFloat

        if preferBelow {
            x = anchor.midX - cardSize.width / 2
            y = anchor.minY - cardSize.height - gap
            if y < screenFrame.minY {
                y = anchor.maxY + gap
            }
        } else {
            x = anchor.minX - cardSize.width - gap
            if x < screenFrame.minX {
                x = anchor.maxX + gap
            }
            y = anchor.midY - cardSize.height / 2
        }

        x = min(max(x, screenFrame.minX + 6), screenFrame.maxX - cardSize.width - 6)
        y = min(max(y, screenFrame.minY + 6), screenFrame.maxY - cardSize.height - 6)
        return NSPoint(x: x, y: y)
    }
}
