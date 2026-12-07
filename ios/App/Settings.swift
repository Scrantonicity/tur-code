import SwiftUI
import TurCore

/// A part of the settings that opens as its own screen.
enum SettingsPart: Hashable { case lanes }

/// The settings' first level: one row for each part that exists, and the state of the system.
struct SettingsScreen: View {
    @EnvironmentObject private var model: Model
    @State private var probing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("הגדרות").font(Theme.headline(56)).padding(.top, 8).padding(.bottom, 16)
            NavigationLink(value: SettingsPart.lanes) {
                row("תחומים", icon: "list.bullet") {
                    HStack(spacing: 6) { ForEach(model.config.lanes) { Dot(hex: $0.colorHex) } }
                }
            }
            Button { probing = true } label: { row("מצב המערכת", icon: "info.circle") { EmptyView() } }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 20)
        .sheet(isPresented: $probing) { ProbeView() }
    }

    private func row<Fact: View>(_ title: String, icon: String, @ViewBuilder fact: () -> Fact) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 17)).foregroundStyle(Theme.paperInk2).frame(width: 20)
            Text(title).font(Theme.medium(17))
            Spacer(minLength: 12)
            fact()
            Image(systemName: "chevron.forward").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.paperInk2)
        }
        .frame(minHeight: 56)
        .contentShape(Rectangle())
    }
}

/// The lanes: add, name, colour, the usual block length, and the Reminders list each one's tickets go to.
/// The words and the rules of a name are the Mac's (`LaneSettings` in `app/Sources/Tur/Windows.swift`).
struct LanesScreen: View {
    @EnvironmentObject private var model: Model
    @State private var laneID = ""
    @State private var typed: (id: String, text: String)?      // a lane's name as it is being typed, until it is taken
    @State private var before: Lane?                            // the lane as it was when the typing began
    @State private var follows: Set<String> = []                // lanes never named: the list takes the name typed here
    @FocusState private var naming: Bool

    private func save() {
        model.saveConfig()
        guard typed == nil else { return }          // a name half typed is not a list yet
        follows = []
        Task { await model.setUpLists() }           // a new lane needs its list
    }

    /// The name's field. What is typed stays in the field; the lane takes it only while it can be its name (not
    /// empty, not another lane's), and otherwise keeps the name it had. A lane that was never named, with nothing
    /// waiting in its list, gives the list its name too.
    private func name(of lane: Lane) -> Binding<String> {
        Binding(get: { typed?.id == lane.id ? typed?.text ?? "" : lane.name }, set: { name in
            guard name != (typed?.id == lane.id ? typed?.text : lane.name) else { return }
            if lane.unnamed, !model.items.contains(where: { $0.list == lane.list }) { follows.insert(lane.id) }
            if typed?.id != lane.id { before = lane }
            typed = (lane.id, name)
            model.config.rename(lane: lane.id, to: name, listToo: follows.contains(lane.id))
        })
    }

    /// The name is taken: on the keyboard's key, when the field is left, and before anything else changes.
    private func commit() {
        guard let id = typed?.id, let wanted = typed?.text.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
        // What was typed is taken whole or not at all. Emptied, or another lane's name: the lane is as it was before
        // the typing, name and list, and never the last prefix that happened to be allowed on the way.
        if !model.config.rename(lane: id, to: wanted, listToo: follows.contains(id)),
           let was = before, was.id == id, let at = model.config.lanes.firstIndex(where: { $0.id == id }) {
            model.config.lanes[at].name = was.name
            model.config.lanes[at].list = was.list
        }
        typed = nil
        before = nil
        save()
    }

    var body: some View {
        let lanes = model.config.lanes
        let index = lanes.firstIndex { $0.id == laneID } ?? 0
        Page {
            Text("תחומים").font(Theme.headline(56))
            Text("תחום הוא דבר אחד שעובדים עליו, למשל לימודים או עבודה. אפשר עד שישה תחומים.")
                .font(Theme.body(17)).lineSpacing(4).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12).padding(.bottom, model.configReadOnly ? 12 : 24)
            if model.configReadOnly {
                // The settings file is a newer tur's, or could not be read: nothing typed here would be saved.
                Text("ההגדרות נשמרו בגרסה חדשה יותר של טור. כאן אפשר רק לראות אותן, עד שמעדכנים")
                    .font(Theme.body(16, bold: true)).fixedSize(horizontal: false, vertical: true).padding(.bottom, 24)
            }
            Flow {
                ForEach(Array(lanes.enumerated()), id: \.element.id) { at, lane in
                    Button {
                        commit()
                        laneID = lane.id
                    } label: { LaneLabel(name: lane.name, hex: lane.colorHex) }
                        .buttonStyle(ChipLook(on: at == index))
                        .accessibilityAddTraits(at == index ? .isSelected : [])
                }
                if lanes.count < Lane.swatches.count {
                    Button {
                        commit()
                        let used = Set(model.config.lanes.map(\.colorHex))
                        // Until it is named its Reminders list is not made (`setUpLists`), and takes the name it gets.
                        let lane = Lane(id: UUID().uuidString, name: model.config.freeLaneName(from: model.config.lanes.count + 1),
                                        colorHex: Lane.swatches.first { !used.contains($0) } ?? Lane.swatches[0])
                        model.config.lanes.append(lane)
                        laneID = lane.id
                        save()
                    } label: { HStack(spacing: 8) { Image(systemName: "plus"); Text("להוסיף תחום") } }
                        .buttonStyle(ChipLook())
                }
            }
            if lanes.indices.contains(index) { rows(lanes[index], at: index) }
        }
        .disabled(model.configReadOnly)
        .onChange(of: naming) { _, now in if !now { commit() } }
        .onDisappear(perform: commit)
    }

    @ViewBuilder
    private func rows(_ lane: Lane, at index: Int) -> some View {
        setting("שם התחום") {
            TextField("שם התחום", text: name(of: lane)).focused($naming).submitLabel(.done).modifier(FieldBox())
        }
        setting("צבע") {
            HStack(spacing: 0) {
                ForEach(Array(Lane.swatches.enumerated()), id: \.element) { at, hex in
                    let on = lane.colorHex == hex
                    Button {
                        model.config.lanes[index].colorHex = hex
                        save()
                    } label: {
                        RoundedRectangle(cornerRadius: 8).fill(Color(hex: hex)).frame(width: 28, height: 28)
                            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.ink, lineWidth: on ? 1.6 : 0).padding(-4))
                            .frame(width: 48, height: 48).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("צבע \(at + 1)")
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(.leading, -6)                  // the chosen swatch's line meets the edge of the text
        }
        setting("האורך הרגיל של בלוק") {
            Flow {
                ForEach(Lane.lengths + [Lane.stopwatch], id: \.self) { minutes in
                    Button(minutes == Lane.stopwatch ? "סטופר" : "\(minutes) דק׳") {
                        model.config.lanes[index].blockMinutes = minutes
                        save()
                    }
                    .buttonStyle(ChipLook(on: lane.blockMinutes == minutes, small: true))
                    .accessibilityAddTraits(lane.blockMinutes == minutes ? .isSelected : [])
                }
            }
        }
        setting("הרשימה של התחום ב-Reminders") {
            Text(lane.list).font(Theme.medium(17))
            Text("לשם הולכים הפתקים של התחום").font(Theme.body(16)).foregroundStyle(Theme.paperInk2)
        }
        if model.state.block == nil, model.config.lanes.count > 1 {
            Button {
                typed = nil
                laneID = ""
                model.config.lanes.removeAll { $0.id == lane.id }
                save()
            } label: {
                HStack(spacing: 8) { Image(systemName: "trash"); Text("להסיר את התחום. הרשימה ב-Reminders נשארת") }
                    .font(Theme.medium(16)).foregroundStyle(Theme.ink2).frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).padding(.top, 24)
        }
    }

    /// A setting on a phone: its name, and under it its one control.
    private func setting<Control: View>(_ title: String, @ViewBuilder control: () -> Control) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(Theme.body(16, bold: true)).foregroundStyle(Theme.paperInk2)
            control()
        }
        .padding(.top, 24)
    }
}
