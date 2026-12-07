import AppKit
import CoreText
import SwiftUI
import TurCore

extension Color {
    /// "#RRGGBB".
    init(hex: String) {
        let v = UInt64(hex.dropFirst(), radix: 16) ?? 0
        self.init(.sRGB, red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}

/// The values of DESIGN.md.
enum Theme {
    static let ink = Color(hex: "#14171A")
    static let ink2 = Color(hex: "#48524E")
    static let paper = Color(hex: "#FFFCF1")
    static let paper2 = Color(hex: "#F4EFDD")              // a chosen row, a tag, what Turi proposes
    static let board = Color(hex: "#080B0A")               // the board of lamps behind the clock and the number
    static let shadow = Color(hex: "#08120D")
    static let paperLine = Color(hex: "#DCD4BB")
    static let paperInk2 = Color(hex: "#6B6551")
    static let lamp = Color(hex: "#FFD84A")
    static let wallFg = Color(hex: "#F3F8EA")
    static let wallFgDark = Color(hex: "#221A00")

    /// The fonts copied into the bundle by bundle.sh. A face that is missing falls back to the system font below.
    static func registerFonts() {
        for url in Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: nil) ?? [] {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }

    static func headline(_ size: CGFloat) -> Font {
        NSFont(name: "Karantina-Bold", size: size) == nil ? .system(size: size, weight: .bold) : .custom("Karantina-Bold", fixedSize: size)
    }

    static func body(_ size: CGFloat = 14, bold: Bool = false) -> Font {
        let name = bold ? "IBMPlexSansHebrew-SemiBold" : "IBMPlexSansHebrew-Regular"
        return NSFont(name: name, size: size) == nil ? .system(size: size, weight: bold ? .semibold : .regular) : .custom(name, fixedSize: size)
    }

    /// Weight 500: a row's title, a label, a quiet exit.
    static func medium(_ size: CGFloat = 14) -> Font {
        NSFont(name: "IBMPlexSansHebrew-Medium", size: size) == nil ? .system(size: size, weight: .medium) : .custom("IBMPlexSansHebrew-Medium", fixedSize: size)
    }

    /// Doto at weight 900 with full roundness: the clock and the queue number only.
    static func number(_ size: CGFloat) -> Font {
        guard let doto = NSFont(name: "Doto-Black", size: size) else { return .system(size: size, weight: .black, design: .monospaced) }
        let roundness = 1_380_929_092                  // the font's "ROND" axis
        let rounded = doto.fontDescriptor.addingAttributes([.variation: [roundness: 100]])
        return Font((NSFont(descriptor: rounded, size: size) ?? doto) as CTFont)
    }

    /// Text on a lane's colour: light, or dark on a swatch that cannot carry light text.
    static func onWall(_ hex: String) -> Color { isLight(hex) ? wallFgDark : wallFg }

    /// Secondary text on a lane's colour.
    static func onWall2(_ hex: String) -> Color { onWall(hex).opacity(0.72) }

    private static func isLight(_ hex: String) -> Bool {
        let v = UInt64(hex.dropFirst(), radix: 16) ?? 0
        func linear(_ shift: UInt64) -> Double {
            let c = Double((v >> shift) & 0xFF) / 255
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(16) + 0.7152 * linear(8) + 0.0722 * linear(0) > 0.3
    }
}

/// The colour of the screen's primary action and of a switch that is on: the lane in use (the running block's, or
/// the one picked on the start card). Never ink: black buttons were found depressing in use (D72).
private struct AccentKey: EnvironmentKey { static let defaultValue = Lane.swatches[0] }
extension EnvironmentValues {
    var accentHex: String {
        get { self[AccentKey.self] }
        set { self[AccentKey.self] = newValue }
    }
}

/// At the root of every screen, inside the model: hands the lane's colour down.
struct Accented: ViewModifier {
    @EnvironmentObject var model: AppModel
    func body(content: Content) -> some View { content.environment(\.accentHex, model.accentHex) }
}

/// The look of a button: 44 high (32 small), radius 10, border 1.6. Filled is the screen's one primary action, in the
/// lane's colour; quiet has a paper-coloured border.
struct ButtonLook: ViewModifier {
    var fg = Theme.ink
    var filled = false
    var small = false
    var quiet = false
    @Environment(\.accentHex) private var accent

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: small ? 8 : 10)
        let primary = filled && fg == Theme.ink              // on paper; a filled button on a lane's colour keeps its own
        content
            .font(Theme.body(small ? 13 : 15, bold: true))
            .lineLimit(1)
            .foregroundStyle(primary ? Theme.onWall(accent) : (filled ? Theme.ink : fg))
            .padding(.horizontal, small ? 12 : 16)
            .frame(minHeight: small ? 32 : 44)
            .background(primary ? Color(hex: accent) : (filled ? fg : .clear), in: shape)
            .overlay(shape.strokeBorder(quiet ? Theme.paperLine : (primary ? Color(hex: accent) : fg), lineWidth: 1.6))
            .contentShape(shape)
    }
}

struct TurButton: ButtonStyle {
    var fg = Theme.ink
    var filled = false
    var small = false
    var quiet = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .modifier(ButtonLook(fg: fg, filled: filled, small: small, quiet: quiet))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// A way out of the shield, on the lane's colour: quiet text with an icon. `main` is the usual way back, outlined.
struct ExitButton: ButtonStyle {
    let fg: Color
    var main = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10)
        configuration.label
            .labelStyle(IconFirst(tint: fg.opacity(0.72)))
            .font(main ? Theme.body(15, bold: true) : Theme.medium(15))
            .lineLimit(1)
            .foregroundStyle(fg)
            .padding(.horizontal, main ? 16 : 12)
            .frame(minHeight: 44)
            .overlay(shape.strokeBorder(fg, lineWidth: main ? 1.6 : 0))
            .contentShape(shape)
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// An icon and its word, 8 apart, the icon quieter than the word.
struct IconFirst: LabelStyle {
    var tint: Color? = nil
    var gap: CGFloat = 8

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: gap) {
            if let tint { configuration.icon.foregroundStyle(tint) } else { configuration.icon }
            configuration.title
        }
    }
}

/// AppKit's text field, set to write from the right. SwiftUI's own field keeps a left-to-right caret in a Hebrew layout.
struct RTLTextField: NSViewRepresentable {
    let placeholder: String
    @Binding var text: String
    var size: CGFloat = 14
    var bold = false
    var color = NSColor(Theme.ink)
    var autofocus = false
    var wraps = false                     // a long text goes on to the next line; the caller gives the field its height (`height(of:)`)
    var onSubmit: () -> Void = {}

    private static func font(_ size: CGFloat, bold: Bool = false) -> NSFont {
        NSFont(name: bold ? "IBMPlexSansHebrew-SemiBold" : "IBMPlexSansHebrew-Regular", size: size) ?? .systemFont(ofSize: size, weight: bold ? .semibold : .regular)
    }

    /// The height a wrapping field needs for this text at this width, measured by a cell set up like the field's own.
    @MainActor static func height(of text: String, size: CGFloat, width: CGFloat) -> CGFloat {
        let cell = NSTextFieldCell(textCell: text.isEmpty ? " " : text)
        cell.wraps = true
        cell.isScrollable = false
        cell.lineBreakMode = .byWordWrapping
        cell.font = font(size)
        return ceil(cell.cellSize(forBounds: NSRect(x: 0, y: 0, width: width, height: 10_000)).height) + 2
    }

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField()
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.alignment = .right
        field.baseWritingDirection = .rightToLeft
        field.usesSingleLineMode = !wraps
        field.lineBreakMode = wraps ? .byWordWrapping : .byTruncatingHead
        if wraps {
            field.cell?.wraps = true
            field.cell?.isScrollable = false
            field.maximumNumberOfLines = 0
        }
        field.font = Self.font(size, bold: bold)
        field.textColor = color
        field.placeholderString = placeholder
        field.delegate = context.coordinator
        if autofocus {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { field.window?.makeFirstResponder(field) }
        }
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.parent = self
        if field.stringValue != text { field.stringValue = text }
        if field.placeholderString != placeholder { field.placeholderString = placeholder }
        if field.font?.pointSize != size { field.font = Self.font(size, bold: bold) }
    }

    /// A wrapping field takes the size it is given: left to itself it stays one line high and shows only the first line.
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSTextField, context: Context) -> CGSize? {
        guard wraps, let width = proposal.width, let height = proposal.height else { return nil }
        return CGSize(width: width, height: height)
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: RTLTextField
        init(_ parent: RTLTextField) { self.parent = parent }

        func controlTextDidChange(_ note: Notification) {
            if let field = note.object as? NSTextField { parent.text = field.stringValue }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            guard selector == #selector(NSResponder.insertNewline(_:)) else { return false }
            parent.text = control.stringValue
            parent.onSubmit()
            return true
        }
    }
}

/// The box of a field: white, a hairline; `ring` is the lamp-coloured ring where the typing starts.
struct FieldBox: ViewModifier {
    var height: CGFloat = 44
    var radius: CGFloat = 10
    var ring = false

    func body(content: Content) -> some View {
        content
            .frame(minHeight: height)
            .background(Color.white, in: RoundedRectangle(cornerRadius: radius))
            .overlay {
                if ring {
                    RoundedRectangle(cornerRadius: radius + 3).strokeBorder(Theme.lamp, lineWidth: 3).padding(-3)
                } else {
                    RoundedRectangle(cornerRadius: radius).strokeBorder(Theme.paperLine, lineWidth: 1.6)
                }
            }
    }
}

/// One line to type in.
struct TurField: View {
    let placeholder: String
    @Binding var text: String
    var autofocus = false
    var size: CGFloat = 15
    var ring: Bool? = nil                 // nil: the ring follows `autofocus`
    var onSubmit: () -> Void = {}

    var body: some View {
        RTLTextField(placeholder: placeholder, text: $text, size: size, autofocus: autofocus, onSubmit: onSubmit)
            .padding(.horizontal, 12)
            .modifier(FieldBox(height: size > 15 ? 52 : 44, ring: ring ?? autofocus))
    }
}

/// A button that must stay pressed for `seconds`, with a ring that fills; letting go starts over. Zero seconds is a click.
/// A hold is a few seconds (D81), so the ring is all it shows: no count of the seconds left.
/// `onPaper`: a button on paper, quiet unless `outlined`. Otherwise a quiet exit on the lane's colour.
struct HoldButton: View {
    let title: String
    let seconds: Int
    var fg = Theme.ink
    var onPaper = false
    var outlined = false
    var preview = false                   // the developer tools: drawn as it is in the middle of a hold
    var onPressing: (Bool) -> Void = { _ in }
    let action: () -> Void
    @State private var filled = 0.0
    @State private var since: Date?

    var body: some View {
        let held = since != nil || preview
        let label = HStack(spacing: 8) {
            Circle().stroke(fg.opacity(0.65), lineWidth: 2)
                .overlay(Circle().trim(from: 0, to: preview ? 0.4 : filled).stroke(fg, lineWidth: 3).rotationEffect(.degrees(-90)))
                .frame(width: 16, height: 16)
            Text(title)
        }
        Group {
            if onPaper { label.frame(maxWidth: .infinity).modifier(ButtonLook(fg: fg, quiet: !outlined)) } else {
                label.font(Theme.medium(15)).lineLimit(1).foregroundStyle(fg).padding(.horizontal, 12).frame(minHeight: 44)
                    .background(fg.opacity(held ? 0.14 : 0), in: RoundedRectangle(cornerRadius: 10))
                    .contentShape(Rectangle())
            }
        }
        .onTapGesture { if seconds == 0 { action() } }
        .onLongPressGesture(minimumDuration: Double(max(seconds, 1)), maximumDistance: 60) {
            filled = 0
            since = nil
            onPressing(false)
            if seconds > 0 { action() }
        } onPressingChanged: { pressing in
            guard seconds > 0 else { return }
            since = pressing ? Date() : nil
            onPressing(pressing)
            withAnimation(pressing ? .linear(duration: Double(seconds)) : .easeOut(duration: 0.2)) { filled = pressing ? 1 : 0 }
        }
        .help(seconds > 0 ? "לוחצים ומחזיקים \(seconds) שניות" : "")
        .accessibilityElement()
        .accessibilityLabel(seconds > 0 ? "\(title), לוחצים ומחזיקים \(seconds) שניות" : title)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { action() }
    }
}

/// The clock or a queue number in lamps: Doto, with the colon as two lamps.
struct LampText: View {
    let text: String
    let size: CGFloat
    var dim = false                       // a clock that stands

    var body: some View {
        HStack(spacing: size * 0.1) {
            ForEach(Array(text.split(separator: ":", omittingEmptySubsequences: false).enumerated()), id: \.offset) { index, part in
                if index > 0 {
                    VStack(spacing: size * 0.2) { ForEach(0..<2, id: \.self) { _ in Circle().frame(width: size * 0.11, height: size * 0.11) } }
                }
                Text(part).font(Theme.number(size)).monospacedDigit().lineLimit(1).fixedSize()
            }
        }
        .foregroundStyle(Theme.lamp.opacity(dim ? 0.4 : 1))
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement()
        .accessibilityLabel(text)
    }
}

/// The board: black, with the clock or the number in lamps. The one place the lamp colour is used.
struct Board: View {
    let text: String
    var size: CGFloat = 68
    var radius: CGFloat = 12
    var pad: CGFloat = 12
    var dim = false

    var body: some View {
        LampText(text: text, size: size, dim: dim)
            .padding(.vertical, pad).padding(.horizontal, 20)
            .frame(maxWidth: .infinity)
            .background(Theme.board, in: RoundedRectangle(cornerRadius: radius))
    }
}

/// A ticket's number in a list: a small white stub, in a plain monospaced face. Doto is not readable below 28 points.
struct Stub: View {
    let number: Int?

    var body: some View {
        Text(number.map { String(format: "%03d", $0) } ?? "···")
            .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 6).padding(.vertical, 4)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.paperLine, lineWidth: 1))
            .environment(\.layoutDirection, .leftToRight)
            .accessibilityLabel(number.map { "מספר \($0)" } ?? "")
    }
}

/// The tick at the start of a row: round for "done", square for a choice.
struct Tick: View {
    var on = false
    var square = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: square ? 6 : 10, style: square ? .continuous : .circular)
        ZStack {
            if on {
                shape.fill(Theme.ink)
                Image(systemName: "checkmark").font(.system(size: 10, weight: .heavy)).foregroundStyle(Theme.paper)
            } else {
                shape.strokeBorder(Theme.paperInk2, lineWidth: 1.6)
            }
        }
        .frame(width: 20, height: 20)
        .contentShape(Rectangle())
    }
}

/// A small fact under a row's title: an icon or a lane's dot, and a word.
struct MetaChip: View {
    let text: String
    var icon: String? = nil
    var dot: String? = nil               // a lane's colour
    var strong = false

    var body: some View {
        HStack(spacing: 4) {
            if let dot { Circle().fill(Color(hex: dot)).frame(width: 8, height: 8) }
            if let icon { Image(systemName: icon).font(.system(size: 11)) }
            Text(text).lineLimit(1)
        }
        .font(strong ? Theme.medium(12.5) : Theme.body(12.5))
        .foregroundStyle(strong ? Theme.ink : Theme.paperInk2)
    }
}

/// The character, rendered from the mockups. Once per screen, and only where the state says something.
struct TuriView: View {
    let name: String            // "calm", "lift", "party", "split"
    let height: CGFloat
    @State private var leaning = false

    static func image(_ name: String) -> NSImage? {
        Bundle.main.url(forResource: "turi-" + name, withExtension: "png").flatMap(NSImage.init(contentsOf:))
    }

    var body: some View {
        if let image = Self.image(name) {
            Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fit).frame(height: height)
                .rotationEffect(.degrees(leaning ? -9 : 0), anchor: .bottom)
                .offset(y: leaning ? -3 : 0)
                .onHover { over in withAnimation(.spring(duration: 0.35, bounce: 0.6)) { leaning = over } }
                .accessibilityHidden(true)
        }
    }
}

/// A small label over a group, with an optional quiet fact at its far end.
struct SectionLabel: View {
    let text: String
    var trailing: String? = nil
    init(_ text: String, trailing: String? = nil) {
        self.text = text
        self.trailing = trailing
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(text)
            if let trailing {
                Spacer(minLength: 0)
                Text(trailing).lineLimit(1)
            }
        }
        .font(Theme.medium(12.5)).foregroundStyle(Theme.paperInk2)
    }
}

/// One of a few choices (a length, a hold, a count): a hairline box; the chosen one is on darker paper with an ink line.
/// `fit`: as wide as its word, where the choices sit at the end of a settings row.
struct Chip: ButtonStyle {
    var on = false
    var fit = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8)
        configuration.label
            .font(on ? Theme.body(13, bold: true) : Theme.medium(13))
            .lineLimit(1)
            .padding(.horizontal, fit ? 12 : 6)
            .frame(maxWidth: fit ? nil : .infinity, minHeight: 36)
            .foregroundStyle(on ? Theme.ink : Theme.ink2)
            .background(on ? Theme.paper2 : .clear, in: shape)
            .overlay(shape.strokeBorder(on ? Theme.ink : Theme.paperLine, lineWidth: on ? 1.6 : 1))
            .contentShape(shape)
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// A filter over a list, or a part of the settings: plain text; the chosen one sits on darker paper.
struct FilterChip: ButtonStyle {
    var on = false
    var height: CGFloat = 28

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(IconFirst(gap: 6))
            .font(on ? Theme.body(13, bold: true) : Theme.medium(13))
            .lineLimit(1)
            .padding(.horizontal, 10)
            .frame(minHeight: height)
            .foregroundStyle(on ? Theme.ink : Theme.ink2)
            .background(on ? Theme.paper2 : .clear, in: RoundedRectangle(cornerRadius: 8))
            .contentShape(RoundedRectangle(cornerRadius: 8))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// The lanes, each in its own box with a dot in its colour. The chosen lane is on darker paper with an ink line:
/// a selection is never a black slab, and the lane's colour stays on the shield and the menu bar.
struct LaneTabs: View {
    let lanes: [Lane]
    let selected: String
    var perRow = 3
    let pick: (Lane) -> Void

    var body: some View {
        let rows = stride(from: 0, to: lanes.count, by: perRow).map { Array(lanes[$0..<min($0 + perRow, lanes.count)]) }
        VStack(spacing: 8) {
            ForEach(rows, id: \.first?.id) { row in HStack(spacing: 8) { ForEach(row) { lane in tab(lane) } } }
        }
    }

    private func tab(_ lane: Lane) -> some View {
        Group {
                let on = lane.id == selected
                let shape = RoundedRectangle(cornerRadius: 10)
                Button { pick(lane) } label: {
                    HStack(spacing: 8) {
                        Circle().fill(Color(hex: lane.colorHex)).frame(width: 8, height: 8)
                        Text(lane.name).lineLimit(1)
                    }
                    .font(on ? Theme.body(14, bold: true) : Theme.medium(14))
                    .padding(.horizontal, 6)
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .foregroundStyle(on ? Theme.ink : Theme.ink2)
                    .background(on ? Theme.paper2 : .clear, in: shape)
                    .overlay(shape.strokeBorder(on ? Theme.ink : Theme.paperLine, lineWidth: on ? 1.6 : 1))
                    .contentShape(shape)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
        }
    }
}

/// The week as a wall: a column per day, a brick for every ten minutes. Nothing on it ever comes off.
struct WeekWall: View {
    let bricks: [Int]
    let today: Int
    var hollow: [Int] = []                               // per day: the bricks of blocks that had a leak, drawn as outlines
    private static let days = ["א", "ב", "ג", "ד", "ה", "ו", "ש"]
    var firstWeekday = Calendar.current.firstWeekday     // 1 is Sunday: the first column is the Mac's first day of the week

    var body: some View {
        HStack(alignment: .bottom, spacing: 6) {
            ForEach(Array(bricks.enumerated()), id: \.offset) { index, count in
                VStack(spacing: 2) {
                    if count > 9 { Text("+\(count - 9)").font(Theme.body(9, bold: true)).foregroundStyle(Theme.paperInk2) }
                    let outlined = min(hollow.indices.contains(index) ? hollow[index] : 0, min(count, 9))
                    ForEach(0..<min(count, 9), id: \.self) { brick in
                        if brick < outlined {
                            RoundedRectangle(cornerRadius: 2).strokeBorder(Theme.ink, lineWidth: 1.4).frame(height: 8)
                        } else {
                            RoundedRectangle(cornerRadius: 2).fill(Theme.ink).frame(height: 8)
                        }
                    }
                    Text(Self.days[(index + firstWeekday - 1) % 7])
                        .font(index == today ? Theme.body(11, bold: true) : Theme.body(11))
                        .foregroundStyle(index == today ? Theme.ink : Theme.paperInk2)
                        .padding(.top, 2)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("הקיר של השבוע")
    }
}

/// The paper edge of the ticket: a row of bites along the top and the bottom.
struct Perforated: Shape {
    var bite: CGFloat = 5

    func path(in rect: CGRect) -> Path {
        var path = Path(rect)
        let step = bite * 2.7
        var x = rect.minX + (rect.width.truncatingRemainder(dividingBy: step)) / 2 + step / 2
        while x < rect.maxX {
            for y in [rect.minY, rect.maxY] { path.addEllipse(in: CGRect(x: x - bite, y: y - bite, width: bite * 2, height: bite * 2)) }
            x += step
        }
        return path
    }
}

/// The ticket: the one object with a paper edge. Whose it is and when, the number in lamps' type, the text, where it waits.
struct TicketCard: View {
    let number: Int
    let text: String
    let footer: String
    var header = "טור"
    var at = Date()
    var tuck: CGFloat = 0                 // how much of its top is under the board it comes out of
    private static let days = ["א׳", "ב׳", "ג׳", "ד׳", "ה׳", "ו׳", "ש׳"]

    var body: some View {
        let parts = Calendar.current.dateComponents([.weekday, .day, .month], from: at)
        VStack(spacing: 0) {
            HStack { Text(header); Spacer(); Text(at, format: .dateTime.hour().minute()) }
                .padding(.bottom, 4)
            Text(String(format: "%03d", number)).font(Theme.number(84)).foregroundStyle(Theme.ink)
                .environment(\.layoutDirection, .leftToRight).padding(.top, 6).padding(.bottom, 2)
            Rectangle().fill(Theme.paperLine).frame(height: 1)
            Text(text).font(Theme.medium(18)).foregroundStyle(Theme.ink).lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 12)
            Rectangle().fill(Theme.paperLine).frame(height: 1)
            HStack { Text(footer); Spacer(); Text(verbatim: Self.days[((parts.weekday ?? 1) - 1) % 7] + " \(parts.day ?? 0).\(parts.month ?? 0)") }
                .padding(.top, 8)
        }
        .font(Theme.body(11.5, bold: true)).foregroundStyle(Theme.paperInk2)
        .padding(.horizontal, 20).padding(.top, 20 + tuck).padding(.bottom, 24)
        .frame(width: 300)
        .background(Theme.paper)
        .clipShape(Perforated(), style: FillStyle(eoFill: true))
        .shadow(color: Theme.shadow.opacity(0.32), radius: 18, y: 18)
        .rotationEffect(.degrees(3))             // in a right-to-left layout the turn is mirrored
        .accessibilityElement(children: .combine)
    }
}

/// Bricks of ten minutes: the ones laid, the one filling, and the ones still to come as outlines. A brick that was laid stays.
struct Bricks: View {
    let done: Int
    var hollow = 0                        // of the ones laid, how many belong to a block that had a leak: outlines, never removed
    var part: Double? = nil               // how far the next brick has filled; nil draws none
    var empty = 0
    let color: Color
    var width: CGFloat = 24
    var height: CGFloat = 10
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 3)
        HStack(spacing: width > 30 ? 6 : 4) {
            ForEach(0..<min(done, 12), id: \.self) { brick in
                Group {
                    if brick < hollow { shape.strokeBorder(color, lineWidth: 2) } else { shape.fill(color) }
                }
                .frame(width: width, height: height)
                    .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity), removal: .identity))
            }
            if let part {
                shape.strokeBorder(color.opacity(0.5), lineWidth: 1.2)
                    .background(alignment: .leading) { Rectangle().fill(color).frame(width: width * part) }
                    .clipShape(shape)
                    .frame(width: width, height: height)
            }
            ForEach(0..<max(0, min(empty, 12 - done)), id: \.self) { _ in
                shape.strokeBorder(color.opacity(0.5), lineWidth: 1.2).frame(width: width, height: height)
            }
        }
        .animation(still ? nil : .spring(duration: 0.4, bounce: 0.5), value: done)
        .accessibilityElement()
        .accessibilityLabel(done == 0 ? "עוד אין לבנים" : (hollow > 0 ? "\(done) לבנים, מהן \(min(hollow, done)) חלולות" : "\(done) לבנים"))
    }
}

/// Lays its children in rows and starts a new row when one is full: chips, tags, the facts under a title.
struct Flow: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 8

    private func rows(_ subviews: Subviews, width: CGFloat) -> [(y: CGFloat, height: CGFloat, sizes: [CGSize])] {
        var rows: [(y: CGFloat, height: CGFloat, sizes: [CGSize])] = []
        var x: CGFloat = 0
        for size in subviews.map({ $0.sizeThatFits(.unspecified) }) {
            if rows.isEmpty || x + size.width > width {
                rows.append((y: rows.last.map { $0.y + $0.height + lineSpacing } ?? 0, height: 0, sizes: []))
                x = 0
            }
            rows[rows.count - 1].sizes.append(size)
            rows[rows.count - 1].height = max(rows[rows.count - 1].height, size.height)
            x += size.width + spacing
        }
        return rows
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let laid = rows(subviews, width: proposal.width ?? .infinity)
        let widest = laid.map { $0.sizes.reduce(-spacing) { $0 + $1.width + spacing } }.max() ?? 0
        return CGSize(width: min(widest, proposal.width ?? widest), height: laid.last.map { $0.y + $0.height } ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var index = 0
        for row in rows(subviews, width: bounds.width) {
            var x = bounds.minX
            for size in row.sizes {
                subviews[index].place(at: CGPoint(x: x, y: bounds.minY + row.y + (row.height - size.height) / 2), proposal: ProposedViewSize(size))
                x += size.width + spacing
                index += 1
            }
        }
    }
}

/// A small action on a row: a hairline box with a word, shown where the pointer is.
struct ActLook: ViewModifier {
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8)
        content
            .labelStyle(IconFirst(gap: 4))
            .font(Theme.medium(12.5))
            .lineLimit(1)
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 8)
            .frame(minHeight: 28)
            .background(Theme.paper, in: shape)
            .overlay(shape.strokeBorder(Theme.paperLine, lineWidth: 1))
            .contentShape(shape)
    }
}

struct ActButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(ActLook()).opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// One setting: its name, one line about it, and one control at the far end.
struct SettingRow<Control: View>: View {
    let title: String
    var note: String? = nil
    @ViewBuilder var control: Control

    var body: some View {
        HStack(alignment: .center, spacing: 24) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Theme.medium(15))
                if let note { Text(note).font(Theme.body(13)).foregroundStyle(Theme.paperInk2).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 0)
            control
        }
        .padding(.vertical, 10)
    }
}

/// A setting that is on or off. The switch is ink: there is no second accent on paper.
struct SwitchRow: View {
    let title: String
    var note: String? = nil
    @Binding var isOn: Bool

    var body: some View {
        SettingRow(title: title, note: note) {
            Toggle(title, isOn: $isOn).labelsHidden().toggleStyle(TurSwitch())
        }
    }
}

/// The switch: the lane's colour when on, paper's line when off. It looks the same in a window that is not in front.
struct TurSwitch: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View { Knob(isOn: configuration.$isOn) }

    private struct Knob: View {
        @Binding var isOn: Bool
        @Environment(\.accentHex) private var accent

        var body: some View {
            Button { isOn.toggle() } label: {
                Capsule().fill(isOn ? Color(hex: accent) : Theme.paperLine).frame(width: 38, height: 22)
                    .overlay(alignment: isOn ? .trailing : .leading) { Circle().fill(.white).frame(width: 18, height: 18).padding(2) }
                    .animation(.snappy(duration: 0.15), value: isOn)
            }
            .buttonStyle(.plain)
            .accessibilityValue(isOn ? "פועל" : "כבוי")
            .accessibilityAddTraits(.isToggle)
        }
    }
}

/// A few values to choose one from, at the end of a settings row or across a card.
struct Choices<Value: Hashable>: View {
    let values: [Value]
    let current: Value
    var fit = true
    let label: (Value) -> String
    let set: (Value) -> Void

    var body: some View {
        HStack(spacing: 4) {
            ForEach(values, id: \.self) { value in
                Button(label(value)) { set(value) }.buttonStyle(Chip(on: value == current, fit: fit))
                    .accessibilityAddTraits(value == current ? .isSelected : [])
            }
        }
        .fixedSize(horizontal: fit, vertical: false)
    }
}

/// What Turi says or proposes: darker paper, the character small beside its name, and under it lines or rows.
/// `clear` puts "לסגור את התשובה" at the far end of the head.
struct TuriPanel<Content: View>: View {
    let title: String
    var small: String? = nil
    var turi = true
    var radius: CGFloat = 12
    var side: CGFloat = 16
    var clear: (() -> Void)? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if turi { TuriView(name: "calm", height: 32) }
                Text(title).font(Theme.body(13, bold: true))
                if let small { Text(small).font(Theme.body(12.5)).foregroundStyle(Theme.paperInk2) }
                Spacer(minLength: 0)
                if let clear {
                    Button(action: clear) { Label("לסגור את התשובה", systemImage: "xmark").labelStyle(IconFirst(gap: 6)) }
                        .buttonStyle(.plain).font(Theme.medium(13)).foregroundStyle(Theme.ink2)
                }
            }
            .frame(minHeight: 32)
            content
        }
        .padding(.vertical, 16).padding(.horizontal, side)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.paper2, in: RoundedRectangle(cornerRadius: radius))
    }
}

/// A row Turi proposes: a square tick that starts on, and beside it what would be done. Nothing is done until the
/// panel's own button is pressed.
struct ProposalRow<Lead: View, Facts: View>: View {
    @Binding var on: Bool
    let title: String
    var was: String? = nil                // the title as it is now, when a clearer one is proposed
    @ViewBuilder var lead: Lead
    @ViewBuilder var facts: Facts

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Button { on.toggle() } label: { Tick(on: on, square: true) }.buttonStyle(.plain)
                .accessibilityLabel(title).accessibilityAddTraits(on ? .isSelected : [])
            lead
            VStack(alignment: .leading, spacing: 4) {
                if let was { Text(was).font(Theme.body(14.5)).strikethrough().foregroundStyle(Theme.paperInk2).lineLimit(1) }
                Text(title).font(Theme.medium(14.5)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                Flow(spacing: 12, lineSpacing: 4) { facts }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 8)
    }
}

/// What one of tur's own things is, said once, where it is first met. It is not shown again after it was seen.
struct Explain: View {
    let text: String
    var on: Color? = nil                  // the text colour on a lane's colour; nil on paper

    init(_ text: String, on: Color? = nil) {
        self.text = text
        self.on = on
    }

    var body: some View {
        Text(text).font(Theme.body(13.5)).lineSpacing(2)
            .foregroundStyle(on ?? Theme.ink)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 12).padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background((on ?? Theme.ink).opacity(on == nil ? 0 : 0.14), in: RoundedRectangle(cornerRadius: 10))
            .background(on == nil ? Theme.paper2 : .clear, in: RoundedRectangle(cornerRadius: 10))
    }
}
