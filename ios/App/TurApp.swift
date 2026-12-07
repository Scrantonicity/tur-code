import SwiftUI
import TurCore

@main
struct TurApp: App {
    var body: some Scene {
        WindowGroup {
            Root()
                .environment(\.layoutDirection, .rightToLeft)
        }
    }
}

/// The screens under the tabs. Only the tabs whose screens exist are shown; "פתק" opens capture over them.
enum MainTab { case queue, settings }

/// What is on the screen: the first run while there are no lanes; otherwise capture, which is what opening tur
/// opens until a start screen exists (D85), over מחכים and the settings. With TUR_SNAPSHOT set, the named screen.
struct Root: View {
    @StateObject private var model = Root.model()
    @State private var inFirstRun = false
    @State private var capturing: Bool
    @State private var tab: MainTab
    @State private var path: [SettingsPart]
    @Environment(\.scenePhase) private var phase
    @State private var away = false                 // the app went to the background
    @State private var linked = Date.distantPast    // when a tur:// link last chose the screen

    private static let shot = Snapshot.name ?? ""

    init() {
        _capturing = State(initialValue: !Snapshot.on || Self.shot.hasPrefix("capture"))
        _tab = State(initialValue: Self.shot.hasPrefix("settings") ? .settings : .queue)
        _path = State(initialValue: Self.shot == "settings-lanes" ? [.lanes] : [])
    }

    /// The snapshots of the first run and of the empty queue start from a phone with nothing on it.
    private static func model() -> Model {
        let model = Model()
        if shot.hasPrefix("first") || shot == "queue-empty" {
            model.items = []
            model.openNotes = []
        }
        if shot.hasPrefix("first") { model.state = PhoneState() }
        return model
    }

    /// The step of the first run to show, or nil when it is over.
    private var firstStep: Int? {
        if Self.shot.hasPrefix("first-") { return Int(Self.shot.dropFirst(6)) ?? 1 }
        return !Snapshot.on && (model.config.lanes.isEmpty || inFirstRun) ? 1 : nil
    }

    var body: some View {
        Group {
            if Self.shot == "probe" {
                ProbeView()
            } else if let step = firstStep {
                // The lanes are saved at the end of the first step, so `inFirstRun` keeps the run going after it.
                FirstRun(step: step, picked: Snapshot.on ? Set(Snapshot.config.lanes.prefix(2).map(\.name)) : []) {
                    inFirstRun = false
                    capturing = false               // the first ticket is where it waits: in מחכים
                }
                .onAppear { inFirstRun = true }
            } else if capturing {
                CaptureScreen(close: { capturing = false }, printed: Self.shot == "capture-printed" ? Snapshot.printed : nil)
            } else {
                tabs
            }
        }
        .foregroundStyle(Theme.ink)
        .background(Theme.paper)
        .tint(Theme.ink)
        .preferredColorScheme(.light)
        .environment(\.accentHex, model.accentHex)
        .environmentObject(model)
        .onChange(of: phase, initial: true) { _, now in
            if now == .background { away = true }
            guard now == .active else { return }
            // A touch on the icon opens the field, also when tur was left on another screen (D85). A link that
            // opened tur has already chosen the screen.
            if away, firstStep == nil, Date().timeIntervalSince(linked) > 2 { capturing = true }
            away = false
            Task { await model.sync() }
        }
        .onOpenURL { link in
            guard link.scheme == "tur" else { return }
            linked = Date()
            switch link.host {
            case "capture": capturing = true
            case "queue":
                capturing = false
                tab = .queue
                path = []
            default: break
            }
        }
    }

    private var tabs: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                Group {
                    switch tab {
                    case .queue: QueueScreen(newTicket: { capturing = true })
                    case .settings: SettingsScreen()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                HStack(spacing: 0) {
                    tabItem("מחכים", "list.bullet", on: tab == .queue) { tab = .queue }
                    tabItem("פתק", "plus", on: false) { capturing = true }
                    tabItem("הגדרות", "slider.vertical.3", on: tab == .settings) { tab = .settings }
                }
                .padding(.horizontal, 8).padding(.top, 8)
                .overlay(alignment: .top) { Rectangle().fill(Theme.paperLine).frame(height: 1) }
            }
            .background(Theme.paper)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: SettingsPart.self) { _ in LanesScreen().background(Theme.paper) }
        }
    }

    private func tabItem(_ title: String, _ icon: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 20)).frame(height: 24)
                Text(title).font(on ? Theme.body(16, bold: true) : Theme.medium(16)).lineLimit(1)
            }
            .foregroundStyle(on ? Theme.ink : Theme.ink2)
            .frame(maxWidth: .infinity, minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
