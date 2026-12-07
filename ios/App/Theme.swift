import CoreText
import ImageIO
import SwiftUI
import TurCore

extension Color {
    /// "#RRGGBB".
    init(hex: String) {
        let v = UInt64(hex.dropFirst(), radix: 16) ?? 0
        self.init(.sRGB, red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}

/// The values of DESIGN.md, as the Mac holds them in `app/Sources/Tur/Theme.swift`, at a phone's sizes:
/// text of 16 points or more, a target of 44 or more (`docs/mockups/iphone.css`).
enum Theme {
    static let ink = Color(hex: "#14171A")
    static let ink2 = Color(hex: "#48524E")
    static let paper = Color(hex: "#FFFCF1")
    static let paper2 = Color(hex: "#F4EFDD")              // a chosen תחום or length
    static let board = Color(hex: "#080B0A")               // the board of lamps behind the number
    static let shadow = Color(hex: "#08120D")
    static let paperLine = Color(hex: "#DCD4BB")
    static let paperInk2 = Color(hex: "#6B6551")
    static let lamp = Color(hex: "#FFD84A")
    static let wallFg = Color(hex: "#F3F8EA")
    static let wallFgDark = Color(hex: "#221A00")

    /// The one curve of DESIGN.md, Motion.
    static func curve(_ seconds: Double) -> Animation { .timingCurve(0.16, 1, 0.3, 1, duration: seconds) }

    // The faces come from the bundle (UIAppFonts). One that is missing falls back to the system's.
    private static func face(_ name: String, _ size: CGFloat, _ weight: Font.Weight, relativeTo style: Font.TextStyle = .body) -> Font {
        UIFont(name: name, size: size) == nil ? .system(size: size, weight: weight) : .custom(name, size: size, relativeTo: style)
    }

    /// Karantina 700: the one headline of a screen.
    static func headline(_ size: CGFloat) -> Font { face("Karantina-Bold", size, .bold, relativeTo: .largeTitle) }

    static func body(_ size: CGFloat = 17, bold: Bool = false) -> Font {
        face(bold ? "IBMPlexSansHebrew-SemiBold" : "IBMPlexSansHebrew-Regular", size, bold ? .semibold : .regular)
    }

    /// Weight 500: a row's title, a chip.
    static func medium(_ size: CGFloat = 17) -> Font { face("IBMPlexSansHebrew-Medium", size, .medium) }

    /// Doto at weight 900 with full roundness: the queue number only. It keeps its size at every text size.
    static func number(_ size: CGFloat) -> Font {
        guard UIFont(name: "Doto-Black", size: size) != nil else { return .system(size: size, weight: .black, design: .monospaced) }
        let roundness = 1_380_929_092                  // the font's "ROND" axis
        let round = CTFontDescriptorCreateWithAttributes([kCTFontVariationAttribute: [roundness: 100]] as CFDictionary)
        return Font(CTFontCreateCopyWithAttributes(CTFontCreateWithName("Doto-Black" as CFString, size, nil), size, nil, round))
    }

    /// Text on a lane's colour: light, or dark on a swatch that cannot carry light text.
    static func onWall(_ hex: String) -> Color {
        let v = UInt64(hex.dropFirst(), radix: 16) ?? 0
        func linear(_ shift: UInt64) -> Double {
            let c = Double((v >> shift) & 0xFF) / 255
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(16) + 0.7152 * linear(8) + 0.0722 * linear(0) > 0.3 ? wallFgDark : wallFg
    }
}

/// The colour of the screen's primary action: the lane in use, or the first swatch where there is no lane yet.
/// Never ink: black buttons were found depressing in use (D72).
private struct AccentKey: EnvironmentKey { static let defaultValue = Lane.swatches[0] }
extension EnvironmentValues {
    var accentHex: String {
        get { self[AccentKey.self] }
        set { self[AccentKey.self] = newValue }
    }
}

/// A button: 56 high, radius 10, border 1.6. Filled is the screen's one primary action, in the lane's colour;
/// otherwise quiet, with a paper-coloured border.
struct TurButton: ButtonStyle {
    var filled = false
    @Environment(\.accentHex) private var accent
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10)
        configuration.label
            .font(Theme.body(17, bold: true))
            .multilineTextAlignment(.center)
            .foregroundStyle(filled ? Theme.onWall(accent) : Theme.ink)
            .padding(.horizontal, 20).padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(filled ? Color(hex: accent) : .clear, in: shape)
            .overlay(shape.strokeBorder(filled ? Color(hex: accent) : Theme.paperLine, lineWidth: 1.6))
            .contentShape(shape)
            .opacity(configuration.isPressed ? 0.7 : (enabled ? 1 : 0.4))
    }
}

/// A תחום or one of a few choices: a hairline box. Chosen is darker paper with an ink line, never the lane's colour.
/// `small`: 44 high, in a row under a ticket or at a setting.
struct ChipLook: ButtonStyle {
    var on = false
    var small = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10)
        configuration.label
            .font(on ? Theme.body(small ? 16 : 17, bold: true) : Theme.medium(small ? 16 : 17))
            .lineLimit(1)
            .foregroundStyle(on || small ? Theme.ink : Theme.ink2)
            .padding(.horizontal, small ? 12 : 16)
            .frame(minHeight: small ? 44 : 48)
            .background(on ? Theme.paper2 : .clear, in: shape)
            .overlay(shape.strokeBorder(on ? Theme.ink : Theme.paperLine, lineWidth: on ? 1.6 : 1))
            .contentShape(shape)
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// A lane's colour beside its name.
struct Dot: View {
    let hex: String
    var body: some View { Circle().fill(Color(hex: hex)).frame(width: 8, height: 8).accessibilityHidden(true) }
}

/// A lane as a chip's label: its dot, when it has a colour, and its name.
struct LaneLabel: View {
    let name: String
    var hex: String?

    var body: some View {
        HStack(spacing: 8) {
            if let hex { Dot(hex: hex) }
            Text(name)
        }
    }
}

/// The box of a field: white, 56 high, a hairline; `ring` is the lamp-coloured ring where the typing starts.
struct FieldBox: ViewModifier {
    var ring = false
    var height: CGFloat = 56

    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .font(Theme.body(17))
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 16).padding(.vertical, 12)
            .frame(minHeight: height)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 10))
            .overlay {
                if ring {
                    RoundedRectangle(cornerRadius: 13).strokeBorder(Theme.lamp, lineWidth: 3).padding(-3)
                } else {
                    RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.paperLine, lineWidth: 1.6)
                }
            }
    }
}

/// The board: black, with the queue number in lamps. The one place the lamp colour is used.
struct Board: View {
    let number: Int

    var body: some View {
        Text(String(format: "%03d", number))
            .font(Theme.number(80)).monospacedDigit().lineLimit(1).fixedSize()
            .foregroundStyle(Theme.lamp)
            .environment(\.layoutDirection, .leftToRight)
            .padding(.top, 16).padding(.bottom, 12).padding(.horizontal, 20)
            .frame(maxWidth: .infinity)
            .background(Theme.board, in: RoundedRectangle(cornerRadius: 12))
            .accessibilityElement()
            .accessibilityLabel("מספר \(number)")
    }
}

/// A ticket's number in a row: a small white stub, in a plain monospaced face. Doto is not readable below 28 points.
struct Stub: View {
    let number: Int?

    var body: some View {
        Text(number.map { String(format: "%03d", $0) } ?? "···")
            .font(.system(size: 16, weight: .semibold, design: .monospaced))
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 6).padding(.vertical, 4)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.paperLine, lineWidth: 1))
            .environment(\.layoutDirection, .leftToRight)
            .accessibilityLabel(number.map { "מספר \($0)" } ?? "")
    }
}

/// The character, from the bundle's `turi-<name>.png`. Once per screen, and only where the state says something.
struct TuriView: View {
    let name: String            // "calm", "lift", "party", "split"
    let height: CGFloat

    var body: some View {
        // Read from the file itself: the drawings are loose files in the bundle, shared with the Mac, and a named
        // image is looked for in the asset catalogue, where they are not (the first build drew nothing here).
        if let url = Bundle.main.url(forResource: "turi-" + name, withExtension: "png"),
           let source = CGImageSourceCreateWithURL(url as CFURL, nil),
           let image = CGImageSourceCreateImageAtIndex(source, 0, nil) {
            Image(decorative: image, scale: 1).resizable().interpolation(.high).aspectRatio(contentMode: .fit).frame(height: height)
        }
    }
}

/// A paper screen: what it asks at the top, its action where the thumb is, and paper between them. It scrolls when
/// the content is taller than the room above the keyboard, or at a larger text size.
struct Page<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        GeometryReader { room in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) { content }
                    .padding(.horizontal, 20).padding(.bottom, 16)
                    .frame(maxWidth: .infinity, minHeight: room.size.height, alignment: .topLeading)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

/// Lays its children in rows and starts a new row when one is full: the chips.
struct Flow: Layout {
    var spacing: CGFloat = 8

    private func rows(_ subviews: Subviews, width: CGFloat) -> [(y: CGFloat, height: CGFloat, sizes: [CGSize])] {
        var rows: [(y: CGFloat, height: CGFloat, sizes: [CGSize])] = []
        var x: CGFloat = 0
        for var size in subviews.map({ $0.sizeThatFits(.unspecified) }) {
            size.width = min(size.width, width)         // a long name is cut by its chip, not by the screen's edge
            if rows.isEmpty || x + size.width > width {
                rows.append((y: rows.last.map { $0.y + $0.height + spacing } ?? 0, height: 0, sizes: []))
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
