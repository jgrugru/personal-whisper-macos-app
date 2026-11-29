import AppKit

// Borderless, non-activating, click-through: it never takes focus from the app being dictated into.
@MainActor final class PreviewPanel {
    private let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    private let label = NSTextField(wrappingLabelWithString: Settings.previewListening)

    init() {
        label.font = .systemFont(ofSize: Settings.previewFontSize)
        label.preferredMaxLayoutWidth = Settings.previewMaxWidth
        label.translatesAutoresizingMaskIntoConstraints = false

        let background = NSVisualEffectView()
        background.material = .hudWindow
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = Settings.previewCornerRadius
        background.layer?.masksToBounds = true
        background.addSubview(label)
        let padding = Settings.previewPadding
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: padding),
            label.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -padding),
            label.topAnchor.constraint(equalTo: background.topAnchor, constant: padding),
            label.bottomAnchor.constraint(equalTo: background.bottomAnchor, constant: -padding),
        ])

        panel.contentView = background
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
    }

    // Top-center of the screen under the mouse, just below the menu bar.
    func show(_ text: String) {
        label.stringValue = text
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main,
              let content = panel.contentView else { return }
        let size = content.fittingSize
        let area = screen.visibleFrame
        let origin = NSPoint(x: area.midX - size.width / 2, y: area.maxY - size.height - Settings.previewTopMargin)
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        panel.orderFrontRegardless()
    }

    func hide() {
        panel.orderOut(nil)
    }
}
