import Cocoa

/// Draws the capybara image on a fully transparent background.
///
/// This replaces `NSImageView`, which left a black rectangle behind the figure
/// in the desktop widget. Here the view clears its own area first and draws only the image.
final class CapybaraView: NSView {
    var image: NSImage? {
        didSet { needsDisplay = true }
    }
    var onHoverChanged: ((Bool) -> Void)?
    private var hoverArea: NSTrackingArea?

    override var isOpaque: Bool { false }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = hoverArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        onHoverChanged?(true)
    }

    override func mouseExited(with event: NSEvent) {
        onHoverChanged?(false)
    }

    override func mouseDown(with event: NSEvent) {
        onHoverChanged?(false)
        super.mouseDown(with: event)
    }

    override func rightMouseDown(with event: NSEvent) {
        onHoverChanged?(false)
        super.rightMouseDown(with: event)
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.clear.set()
        bounds.fill(using: .copy)
        image?.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: 1.0)
    }
}

/// A small borderless window that shows the capybara on the desktop.
///
/// Left-drag moves it, and the position is remembered. Right-click or Control-click
/// opens the same menu as the menu-bar item, so the widget works without a menu-bar icon.
final class CapybaraWidget {
    private static let originKey = "capybaraWidgetOrigin"

    private let panel: NSPanel
    private let view: CapybaraView
    private var moveObserver: NSObjectProtocol?

    init(menu: NSMenu) {
        let side = CapybaraStyle.desktop.size
        let rect = Self.restoredFrame(side: side)
        panel = NSPanel(contentRect: rect,
                        styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered,
                        defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false

        view = CapybaraView(frame: NSRect(origin: .zero, size: rect.size))
        view.menu = menu
        panel.contentView = view

        moveObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification, object: panel, queue: .main
        ) { [weak self] _ in
            self?.rememberOrigin()
        }
    }

    var isVisible: Bool { panel.isVisible }
    var frame: NSRect { panel.frame }

    func setHoverHandler(_ handler: @escaping (Bool) -> Void) {
        view.onHoverChanged = handler
    }

    func show() {
        panel.orderFrontRegardless()
    }

    func hide() {
        panel.orderOut(nil)
    }

    func update(_ image: NSImage) {
        view.image = image
    }

    private func rememberOrigin() {
        UserDefaults.standard.set(NSStringFromPoint(panel.frame.origin), forKey: Self.originKey)
    }

    /// The saved position, if it still lies on a connected screen; otherwise the
    /// top-right corner of the main screen, just below the menu bar.
    private static func restoredFrame(side: CGFloat) -> NSRect {
        if let text = UserDefaults.standard.string(forKey: originKey) {
            let origin = NSPointFromString(text)
            let rect = NSRect(origin: origin, size: NSSize(width: side, height: side))
            if NSScreen.screens.contains(where: { $0.visibleFrame.intersects(rect) }) {
                return rect
            }
        }
        let visible = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let origin = NSPoint(x: visible.maxX - side - 24, y: visible.maxY - side - 24)
        return NSRect(origin: origin, size: NSSize(width: side, height: side))
    }
}
