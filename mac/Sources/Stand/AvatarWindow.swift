import AppKit
import StandAvatar

/// The public portrait only. Private operator notes and the meeting panel never enter this window.
@MainActor
final class AvatarWindowController: NSObject, NSWindowDelegate {
    private let window: NSWindow
    private let portrait: AvatarPortraitView
    private var timer: Timer?
    /// Called when the window opens or closes, so the face clock runs only while it is open.
    var onVisibilityChange: ((Bool) -> Void)?

    init(state: AvatarState) {
        portrait = AvatarPortraitView(state: state)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 768, height: 432),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        super.init()
        window.title = state.name + ": the face"
        window.contentView = portrait
        window.contentAspectRatio = NSSize(width: 16, height: 9)
        window.minSize = NSSize(width: 400, height: 250)
        window.isReleasedWhenClosed = false
        window.sharingType = .readOnly
        window.delegate = self
        window.center()
        window.setFrameAutosaveName("StandAvatar")
    }

    func show() {
        window.makeKeyAndOrderFront(nil)
        onVisibilityChange?(true)
        if timer == nil {
            let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.portrait.needsDisplay = true }
            }
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }
    }

    func update(_ state: AvatarState) {
        portrait.state = state
        window.title = state.name + ": the face"
        portrait.needsDisplay = true
    }

    func close() {
        stopTimer()
        window.close()
    }

    func windowWillClose(_ notification: Notification) {
        stopTimer()
        onVisibilityChange?(false)
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }
}

@MainActor
private final class AvatarPortraitView: NSView {
    var state: AvatarState
    init(state: AvatarState) {
        self.state = state
        super.init(frame: .zero)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
    override var isOpaque: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        AvatarRenderer.draw(state: state, in: context, size: bounds.size, time: ProcessInfo.processInfo.systemUptime)
    }
}
