import AppKit
import Carbon.HIToolbox
import SwiftUI
import TurCore

/// Carbon calls this on the main thread, outside Swift's actors.
private func hotkeyPressed(_: EventHandlerCallRef?, _: EventRef?, _: UnsafeMutableRawPointer?) -> OSStatus {
    Task { @MainActor in Hotkey.onPress?() }
    return noErr
}

/// The global key: Option+Space, or Control+Option+Command+Space when that cannot be registered.
@MainActor
enum Hotkey {
    static var onPress: (() -> Void)?
    /// The key that was really registered, in words, as the settings show it: the one place a key is named. nil when neither could be.
    static private(set) var registered: String?

    static func register() {
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), hotkeyPressed, 1, &pressed, nil, nil)
        let id = EventHotKeyID(signature: OSType(0x7475_7221), id: 1)
        var ref: EventHotKeyRef?
        if RegisterEventHotKey(UInt32(kVK_Space), UInt32(optionKey), id, GetApplicationEventTarget(), 0, &ref) == noErr {
            registered = "\u{200F}Option ורווח"
        } else if RegisterEventHotKey(UInt32(kVK_Space), UInt32(controlKey | optionKey | cmdKey), id, GetApplicationEventTarget(), 0, &ref) == noErr {
            registered = "\u{200F}Control, Option, Command ורווח"
        }
    }
}

/// A panel that takes the keyboard without bringing tur forward, so the app in use stays in front.
final class CapturePanel: NSPanel {
    var onEscape: (() -> Void)?
    override var canBecomeKey: Bool { true }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.keyCode == 53 { onEscape?() } else { super.sendEvent(event) }
    }
}

/// The one-line capture panel in the middle of the screen.
@MainActor
final class QuickCapture {
    private unowned let model: AppModel
    private var panel: CapturePanel?

    init(model: AppModel) { self.model = model }

    func toggle() {
        if panel != nil { return hide() }
        guard model.shield == nil, let screen = NSScreen.main ?? NSScreen.screens.first else { return }   // the shield has its own field
        let frame = WindowFit.fit(size: NSSize(width: 640, height: 68), in: screen.visibleFrame)
        let p = CapturePanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.appearance = NSAppearance(named: .aqua)
        p.contentView = NSHostingView(rootView: CaptureView(done: { [weak self] in self?.hide() }, resize: { [weak self] in self?.fit(height: $0) })
            .modifier(Accented()).environmentObject(model))
        p.onEscape = { [weak self] in self?.hide() }
        panel = p
        p.makeKeyAndOrderFront(nil)
    }

    func hide() {
        panel?.orderOut(nil)
        panel = nil
    }

    /// The panel follows the height of what is in it: a long text, the two buttons under it, what Turi proposes.
    /// Its top edge stays where it is, unless the panel would then leave the bottom of the screen.
    func fit(height: CGFloat) {
        DispatchQueue.main.async { [weak self] in
            guard let panel = self?.panel, height > 0, abs(panel.frame.height - height) > 0.5 else { return }
            var y = panel.frame.maxY - height
            if let screen = (panel.screen ?? NSScreen.main)?.visibleFrame { y = max(y, min(screen.minY + 16, screen.maxY - height)) }
            panel.setFrame(NSRect(x: panel.frame.minX, y: y, width: panel.frame.width, height: height), display: true)
        }
    }
}

/// The capture line. With the assistant on, a text of more than 120 characters gets a second button, "לפרק לפתקים",
/// and after it what Turi proposes: a tick on each ticket, and nothing is taken until "לשמור". Enter alone takes one ticket.
struct CaptureView: View {
    @EnvironmentObject var model: AppModel
    let done: () -> Void
    var resize: (CGFloat) -> Void = { _ in }
    @State var text = ""
    @State var taken: Int?               // the number the ticket got: for 0.9 seconds the line says so
    @State var notSaved = false          // this panel's last ticket could not be saved anywhere: the field keeps it and says so
    @State var proposals: [SplitProposal]?
    @State var busy = false              // Turi is splitting the text
    @State var said: String?             // nothing to propose, or why it could not
    @State var saved: Int?               // how many tickets of a split were taken: for 0.9 seconds the line says so
    private static let width: CGFloat = 640, board: CGFloat = 110

    var body: some View {
        let ready = model.assistantReady
        let long = ready && text.count > 120
        VStack(spacing: 0) {
            if let found = proposals, saved == nil { proposed(found) } else {
                line(wraps: ready, long: long)
                if long, taken == nil, saved == nil { foot }
            }
        }
        .foregroundStyle(Theme.ink)
        .frame(width: Self.width)
        .background(Theme.paper)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .background(GeometryReader { box in
            Color.clear.onAppear { resize(box.size.height) }.onChange(of: box.size.height) { _, height in resize(height) }
        })
        .frame(maxHeight: .infinity, alignment: .top)
        .environment(\.layoutDirection, .rightToLeft)
        .environment(\.colorScheme, .light)
    }

    /// The number the ticket will get is already lit on the board, and beside it the field.
    private func line(wraps: Bool, long: Bool) -> some View {
        let size: CGFloat = long ? 16 : 20
        let height = wraps ? min(RTLTextField.height(of: text, size: size, width: Self.width - Self.board - 40), 300) : nil
        return HStack(spacing: 0) {
            LampText(text: AppModel.padded(taken ?? model.nextNumber), size: 37)
                .frame(width: Self.board).frame(maxHeight: .infinity).background(Theme.board)
            if let saved {
                Text("\(saved) פתקים נשמרו").font(Theme.body(20, bold: true))
                    .padding(.horizontal, 20).frame(maxWidth: .infinity, alignment: .leading)
            } else if let taken {
                Text("נשמר כפתק \(AppModel.padded(taken))").font(Theme.body(20, bold: true))
                    .padding(.horizontal, 20).frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    RTLTextField(placeholder: "מה לשמור? רעיון, משימה, קישור", text: $text, size: size, autofocus: true, wraps: wraps, onSubmit: save)
                        .frame(height: height)
                    if notSaved { Text(AppModel.notSavedLine).font(Theme.body(13, bold: true)) }
                }
                .padding(.horizontal, 20).padding(.vertical, wraps ? 12 : 0)
            }
        }
        .frame(minHeight: 68)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Under a long text: split it, or keep it as the one ticket it is.
    private var foot: some View {
        HStack(spacing: 8) {
            if let said { Text(said).font(Theme.body(13)).foregroundStyle(Theme.ink2).lineLimit(1) }
            Spacer(minLength: 0)
            Button(busy ? "טורי מפרק…" : (model.assistantAtCap ? model.capLine : "לפרק לפתקים")) {
                busy = true
                said = nil
                Task {
                    do {
                        let found = try await model.proposeSplit(text)
                        if found.isEmpty { said = AppModel.nothingLine } else { proposals = found }
                    } catch {
                        said = model.line(for: error)
                    }
                    busy = false
                }
            }
            .buttonStyle(TurButton(small: true, quiet: true)).disabled(busy || model.assistantAtCap)
            Button("לשמור פתק אחד", action: save).buttonStyle(TurButton(filled: true, small: true))
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .overlay(alignment: .top) { Rectangle().fill(Theme.paperLine).frame(height: 1) }
    }

    /// What Turi made of the text: the text itself in two quiet lines, and under it a row for each ticket.
    private func proposed(_ found: [SplitProposal]) -> some View {
        let ticked = found.filter(\.on).count
        return VStack(alignment: .leading, spacing: 0) {
            Text(text).font(Theme.body(13.5)).lineSpacing(3).foregroundStyle(Theme.paperInk2).lineLimit(2)
                .padding(.horizontal, 20).padding(.vertical, 16).frame(maxWidth: .infinity, alignment: .leading)
            TuriPanel(title: "טורי מציע", small: found.count == 1 ? "פתק אחד" : "\(found.count) פתקים", turi: model.config.look.turi, radius: 0, side: 20) {
                ForEach(found.indices, id: \.self) { i in
                    // The list may be shorter by now (a split saved in part): a row that is gone is neither read nor written.
                    ProposalRow(on: Binding(get: { proposals.flatMap { $0.indices.contains(i) ? $0[i].on : nil } ?? false },
                                            set: { if proposals?.indices.contains(i) == true { proposals?[i].on = $0 } }), title: found[i].title) {
                        EmptyView()
                    } facts: {
                        if let lane = found[i].lane { MetaChip(text: lane.name, dot: lane.colorHex) } else {
                            MetaChip(text: model.config.capture.inboxList, icon: "tray")
                        }
                        if let due = found[i].due { MetaChip(text: DueWord.label(due), icon: "calendar") }
                    }
                }
                if notSaved { Text(AppModel.notSavedLine).font(Theme.body(13, bold: true)) }
                HStack(spacing: 8) {
                    Button(ticked == 0 ? "לשמור פתקים" : (ticked == 1 ? "לשמור פתק אחד" : "לשמור \(ticked) פתקים")) {
                        let numbers = model.capture(split: found)
                        notSaved = numbers.count < ticked
                        if notSaved {                                   // what was taken leaves the list; the rest stays, ticked
                            var left = numbers.count
                            proposals = found.filter { row in
                                guard row.on, left > 0 else { return true }
                                left -= 1
                                return false
                            }
                            return
                        }
                        if model.config.look.sounds { NSSound(named: "Pop")?.play() }
                        if numbers.count == 1 { taken = numbers[0] } else { saved = numbers.count }
                        proposals = nil
                        leave()
                    }
                    .buttonStyle(TurButton(filled: true, small: true)).disabled(ticked == 0).opacity(ticked == 0 ? 0.4 : 1)
                    Button("לא עכשיו") {
                        proposals = nil
                        notSaved = false
                    }
                    .buttonStyle(TurButton(small: true, quiet: true))
                }
                .padding(.top, 4)
            }
        }
    }

    private func save() {
        let captured = model.capture(text, source: .hotkey)
        notSaved = captured == .notSaved
        guard case .number(let number) = captured else { return }
        if model.config.look.sounds { NSSound(named: "Pop")?.play() }
        taken = number
        leave()
    }

    private func leave() {
        Task {
            try? await Task.sleep(for: .milliseconds(900))
            done()
        }
    }
}
