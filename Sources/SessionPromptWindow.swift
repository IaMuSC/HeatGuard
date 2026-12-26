import Cocoa

/// The question window shown while HeatGuard holds sleep prevention. It is not
/// modal, so sampling and the menu keep running while it is open. It can stay
/// on screen across Spaces and full-screen apps.
///
/// - `.timerExpired(aiNames:)` (Prompt A): the auto-off timer ran out. Choices:
///   extend 1 hour, extend 2 hours, turn off the auto-off timer for this session,
///   or turn sleep prevention off now. `aiNames` adds a grey note when a watched
///   AI tool is running at that moment.
/// - `.aiExited` (Prompt B): a watched AI tool that ran during this session has
///   exited. Choices: keep sleep prevention, or turn it off now. No extend option.
///
/// - `.aiIdle(minutes:)`: a watched tool is still running but has been idle that long.
///   Same choices as `.aiExited`.
///
/// All kinds count down `timeoutSeconds`. Changing the popup selection never
/// restarts or cancels the countdown, and confirm applies the chosen item at once.
/// Running out of time or closing the window reports `.dismissed`; the caller
/// then turns sleep prevention off.
final class SessionPromptWindow: NSObject {
    enum Kind: Equatable {
        case timerExpired(aiNames: String?)
        case aiExited
        case aiIdle(minutes: Int)
    }

    enum Result: Equatable {
        case extend(minutes: Int)
        case suspendTimer
        case stopNow
        case keep
        case dismissed
    }

    static let timeoutSeconds = 10

    /// Popup tags, one per choice.
    private enum Tag {
        static let extendOne = 1
        static let extendTwo = 2
        static let suspend = 3
        static let stop = 4
        static let keep = 5
    }

    let kind: Kind
    private let completion: (Result) -> Void
    private let window: NSPanel
    private let messageLabel = NSTextField(wrappingLabelWithString: "")
    private let noteLabel = NSTextField(wrappingLabelWithString: "")
    private let popup = NSPopUpButton()
    private let countdownLabel = NSTextField(wrappingLabelWithString: "")
    private let confirmButton = NSButton(title: "", target: nil, action: nil)
    private var ticker: Timer?
    private var remaining = SessionPromptWindow.timeoutSeconds
    private var finished = false

    init(kind: Kind, completion: @escaping (Result) -> Void) {
        self.kind = kind
        self.completion = completion
        window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 400, height: 200),
                         styleMask: [.titled, .closable],
                         backing: .buffered, defer: false)
        super.init()
        buildWindow()
        configure()
    }

    /// True for Prompt A. The app uses it to decide whether a timer question is already on screen.
    var isTimerExpired: Bool {
        if case .timerExpired = kind { return true }
        return false
    }

    func show() {
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        remaining = Self.timeoutSeconds
        renderCountdown()
        startTicker()
    }

    /// Closes the window without reporting a result, used when the session ends elsewhere.
    func close() {
        guard !finished else { return }
        finished = true
        stopTicker()
        window.delegate = nil
        window.orderOut(nil)
    }

    // MARK: - Choices

    private var choiceTags: [Int] {
        switch kind {
        case .timerExpired: return [Tag.extendOne, Tag.extendTwo, Tag.suspend, Tag.stop]
        case .aiExited, .aiIdle: return [Tag.keep, Tag.stop]
        }
    }

    private func choiceTitle(_ tag: Int) -> String {
        switch tag {
        case Tag.extendOne: return L("prompt.option.extend1")
        case Tag.extendTwo: return L("prompt.option.extend2")
        case Tag.suspend: return L("prompt.option.suspend")
        case Tag.stop: return L("prompt.option.stopNow")
        default: return L("prompt.option.keep")
        }
    }

    private func result(forTag tag: Int) -> Result {
        switch tag {
        case Tag.extendOne: return .extend(minutes: 60)
        case Tag.extendTwo: return .extend(minutes: 120)
        case Tag.suspend: return .suspendTimer
        case Tag.stop: return .stopNow
        default: return .keep
        }
    }

    // MARK: - Layout

    private func buildWindow() {
        window.title = ""
        window.isReleasedWhenClosed = false
        window.level = .floating
        window.hidesOnDeactivate = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.delegate = self

        messageLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        messageLabel.maximumNumberOfLines = 0
        noteLabel.font = .systemFont(ofSize: 11)
        noteLabel.textColor = .secondaryLabelColor
        noteLabel.maximumNumberOfLines = 0
        countdownLabel.font = .systemFont(ofSize: 11)
        countdownLabel.textColor = .secondaryLabelColor
        countdownLabel.maximumNumberOfLines = 0

        confirmButton.title = L("prompt.confirm")
        confirmButton.bezelStyle = .rounded
        confirmButton.keyEquivalent = "\r"
        confirmButton.target = self
        confirmButton.action = #selector(confirmPressed)

        let buttonRow = NSStackView(views: [NSView(), confirmButton])
        buttonRow.orientation = .horizontal
        buttonRow.distribution = .fill

        let stack = NSStackView(views: [messageLabel, noteLabel, popup, countdownLabel, buttonRow])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        buttonRow.translatesAutoresizingMaskIntoConstraints = false

        let content = NSView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -20),
            buttonRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
            popup.widthAnchor.constraint(equalTo: stack.widthAnchor),
            messageLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
            noteLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
            countdownLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
        window.contentView = content
    }

    /// Fills in the texts and popup items for this kind. Runs once, at creation.
    private func configure() {
        switch kind {
        case .timerExpired(let names):
            window.title = L("prompt.timer.title")
            messageLabel.stringValue = L("prompt.timer.body", String(Self.timeoutSeconds))
            noteLabel.stringValue = names.map { L("prompt.aiRunning", $0) } ?? ""
        case .aiExited:
            window.title = L("prompt.exit.title")
            messageLabel.stringValue = L("prompt.exit.body")
            noteLabel.stringValue = ""
        case .aiIdle(let minutes):
            window.title = L("prompt.idle.title")
            messageLabel.stringValue = L("prompt.idle.body", String(minutes))
            noteLabel.stringValue = ""
        }
        noteLabel.isHidden = noteLabel.stringValue.isEmpty
        for tag in choiceTags {
            popup.addItem(withTitle: choiceTitle(tag))
            popup.lastItem?.tag = tag
        }
        window.setContentSize(window.contentView?.fittingSize ?? window.frame.size)
    }

    // MARK: - Countdown

    @objc private func confirmPressed() {
        finish(result(forTag: popup.selectedTag()))
    }

    private func startTicker() {
        stopTicker()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    private func tick() {
        remaining -= 1
        if remaining <= 0 {
            finish(.dismissed)
            return
        }
        renderCountdown()
    }

    private func renderCountdown() {
        switch kind {
        case .timerExpired: countdownLabel.stringValue = L("prompt.timer.countdown", String(remaining))
        case .aiExited, .aiIdle: countdownLabel.stringValue = L("prompt.exit.countdown", String(remaining))
        }
    }

    private func stopTicker() {
        ticker?.invalidate()
        ticker = nil
    }

    private func finish(_ result: Result) {
        guard !finished else { return }
        finished = true
        stopTicker()
        window.delegate = nil
        window.orderOut(nil)
        completion(result)
    }
}

extension SessionPromptWindow: NSWindowDelegate {
    /// Closing the window with the title bar button counts as no answer.
    func windowWillClose(_ notification: Notification) {
        finish(.dismissed)
    }
}
