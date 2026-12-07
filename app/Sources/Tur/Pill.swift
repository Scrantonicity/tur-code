import AppKit
import Combine
import SwiftUI
import TurCore

/// The floating clock: the lane, the clock on a small board and the block's bricks, on the lane's colour.
/// It is the one place the clock can be read when another app is in full screen and the menu bar is gone.
struct PillView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        if let block = model.state.block, let lane = model.lane(of: block) {
            let done = block.focusedSeconds / 600
            HStack(spacing: 12) {
                Text(model.phaseWord(block) ?? lane.name).font(Theme.body(14, bold: true)).lineLimit(1)
                LampText(text: model.clock(block), size: 32, dim: block.phase == .paused)
                    .padding(.horizontal, 10)
                    .background(Theme.board, in: RoundedRectangle(cornerRadius: 8))
                Bricks(done: done, hollow: model.blockLeaked ? done : 0, part: Double(block.focusedSeconds % 600) / 600,
                       empty: block.plannedMinutes / 10 - done - 1, color: Theme.onWall2(lane.colorHex), width: 12, height: 8)
            }
            .foregroundStyle(Theme.onWall(lane.colorHex))
            .padding(.leading, 8).padding(.trailing, 14)
            .frame(height: 52)
            .background(Color(hex: lane.colorHex), in: RoundedRectangle(cornerRadius: 12))
            .fixedSize()
            .environment(\.layoutDirection, .rightToLeft)
            .environment(\.colorScheme, .light)
        }
    }
}

/// A panel that can never take the keyboard: what is being typed elsewhere stays there.
private final class PillPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// The clock's whole surface. A drag moves the panel, kept whole inside the screen it is on; a click opens the card.
private final class PillGrip: NSView {
    var onClick: () -> Void = {}
    var onMoved: (CGPoint) -> Void = { _ in }
    private var start: (mouse: CGPoint, origin: CGPoint)?
    private var moved = false

    override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var acceptsFirstResponder: Bool { false }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        start = (NSEvent.mouseLocation, window.frame.origin)
        moved = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let window, let start else { return }
        let now = NSEvent.mouseLocation
        let dx = now.x - start.mouse.x, dy = now.y - start.mouse.y
        if !moved, abs(dx) + abs(dy) < 3 { return }          // a click may move the pointer a little
        moved = true
        guard let visible = (NSScreen.screens.first { $0.frame.contains(now) } ?? window.screen ?? NSScreen.main)?.visibleFrame else { return }
        window.setFrame(WindowFit.fit(size: window.frame.size, at: CGPoint(x: start.origin.x + dx, y: start.origin.y + dy), in: visible), display: true)
    }

    override func mouseUp(with event: NSEvent) {
        guard start != nil, let window else { return }
        start = nil
        if moved { onMoved(window.frame.origin) } else { onClick() }
    }
}

/// The floating clock's panel: above everything, on every Space, over a full-screen app. It is shown while a block
/// runs (`FloatingClock.shows`), goes the moment a shield comes up, and keeps the place it was dragged to.
@MainActor
final class Pill {
    private unowned let model: AppModel
    private var panel: PillPanel?
    private var host: NSHostingView<AnyView>?
    private var watching: Set<AnyCancellable> = []

    init(model: AppModel) { self.model = model }

    /// For the probe.
    var shown: Bool { panel?.isVisible ?? false }
    var probe: String {
        guard let panel, let visible = (panel.screen ?? NSScreen.main)?.visibleFrame else { return "no panel" }
        return "key=\(panel.isKeyWindow) can take the keyboard=\(panel.canBecomeKey) whole inside the screen=\(visible.contains(panel.frame)) level=\(panel.level.rawValue)"
    }

    /// The snapshot tool draws a running block many times over: the clock must never appear from it on the screen in use.
    func watch() {
        guard ProcessInfo.processInfo.environment["TUR_SNAPSHOT"] == nil else { return }
        // The shield first, and at once: the clock is gone before the wall is ordered in.
        model.$shield.sink { [weak self] shield in if shield != nil { self?.panel?.orderOut(nil) } }.store(in: &watching)
        model.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] in self?.update() }.store(in: &watching)
    }

    private func update() {
        guard FloatingClock.shows(block: model.state.block != nil, shield: model.shield != nil, switchedOn: model.config.look.pill),
              !model.trial else { return panel?.orderOut(nil) ?? () }
        let panel = self.panel ?? make()
        guard let size = host?.fittingSize, size.width > 0 else { return }
        // Its width follows what is in it (a longer clock, one more brick); its place is the saved one, whole on its screen.
        if !panel.isVisible || abs(panel.frame.width - size.width) > 0.5 {
            let at = panel.isVisible ? panel.frame.origin : model.state.pillOrigin
            let screen = at.flatMap { point in NSScreen.screens.first { $0.frame.contains(point) } } ?? NSScreen.main ?? NSScreen.screens.first
            guard let visible = screen?.visibleFrame else { return }
            panel.setFrame(FloatingClock.frame(size: size, saved: at, in: visible), display: true)
        }
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    private func make() -> PillPanel {
        let p = PillPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .statusBar
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.appearance = NSAppearance(named: .aqua)
        let host = NSHostingView(rootView: AnyView(PillView().modifier(Accented()).environmentObject(model)))
        let grip = PillGrip()
        host.frame = grip.bounds
        host.autoresizingMask = [.width, .height]
        grip.addSubview(host)
        grip.onClick = { MenuBar.current?.open() }
        grip.onMoved = { [weak self] origin in
            self?.model.state.pillOrigin = origin
            self?.model.saveState()
        }
        p.contentView = grip
        self.host = host
        panel = p
        return p
    }
}
