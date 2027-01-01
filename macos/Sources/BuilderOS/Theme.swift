import BuilderCore
import SwiftUI

/// Graphite glass with ore colours for the departments. The chrome stays quiet: on the whole
/// screen only live work glows.
enum Theme {
    static let bg = Color(hex: 0x17181B)
    static let sidebar = Color(hex: 0x131417)
    static let card = Color(hex: 0x191A1E)
    static let cardRaised = Color(hex: 0x202228)
    static let line = Color.white.opacity(0.07)
    static let lineStrong = Color.white.opacity(0.13)
    static let text = Color(hex: 0xE8EAEE)
    static let muted = Color(hex: 0xA3A9B5)
    static let faint = Color(hex: 0x7E8592)
    static let accent = Color(hex: 0x8DB4FF)
    static let green = Color(hex: 0x4ADE80)
    static let amber = Color(hex: 0xF5B942)
    static let red = Color(hex: 0xF0645A)
    static let radius: CGFloat = 20
    /// Lines between blocks on the map.
    static let link = Color(hex: 0x434853)

    static func department(_ id: String?) -> Color {
        switch id {
        case "engineering": Color(hex: 0x62D0C6)
        case "learning": Color(hex: 0xB091E8)
        case "career": Color(hex: 0x62C274)
        case "production": Color(hex: 0xDD8A5B)
        case "hobbies": Color(hex: 0xE9BD4F)
        case "operations": Color(hex: 0xC4BDB2)
        case "personal": Color(hex: 0xEBA3BD)
        case nil, "": faint
        // Any other name gets one of these, always the same one.
        case let id?: Color(hex: [0xB091E8, 0x62C274, 0xDD8A5B, 0xE9BD4F, 0xEBA3BD, 0x7FA8F0][Int((PixelFace.hash(id) >> 8) % 6)])
        }
    }
}

extension TaskStatus {
    var color: Color {
        switch self { case .todo: Theme.muted; case .doing: Theme.accent; case .blocked: Theme.red; case .done: Theme.green }
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: opacity)
    }
}

struct Card<Content: View>: View {
    var padding: CGFloat = 20
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glass(radius: Theme.radius)
    }
}

extension View {
    /// The panel surface: a faint vertical gradient, with the bottom edge catching the light.
    func glass(radius: CGFloat, fill: Color = Theme.card) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background {
            shape.fill(fill)
            shape.fill(LinearGradient(colors: [.clear, .white.opacity(0.035)], startPoint: .center, endPoint: .bottom))
        }
        .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.07), .white.opacity(0.09), .white.opacity(0.30)],
                                                   startPoint: .top, endPoint: .bottom)))
        .shadow(color: .black.opacity(0.28), radius: 10, y: 5)
    }
}

/// Real glass, for things that float over content. Solid when the Mac asks for less transparency.
private struct Floating: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var solid
    let radius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background {
                if solid { shape.fill(Theme.cardRaised) } else {
                    shape.fill(.ultraThinMaterial)
                    shape.fill(Theme.cardRaised.opacity(0.55))
                }
            }
            .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.10), .white.opacity(0.24)], startPoint: .top, endPoint: .bottom)))
            .shadow(color: .black.opacity(0.35), radius: 16, y: 8)
    }
}

extension View {
    func floating(radius: CGFloat = 14) -> some View { modifier(Floating(radius: radius)) }
}

/// The bar at the top: content scrolls under it.
struct GlassBar: View {
    @Environment(\.accessibilityReduceTransparency) private var solid
    var body: some View {
        if solid { Theme.bg } else { Rectangle().fill(.ultraThinMaterial).overlay(Theme.bg.opacity(0.6)) }
    }
}

/// The app's backdrop: graphite, a shade lighter at the top so the glass has an edge to catch.
struct Backdrop: View {
    var body: some View {
        LinearGradient(colors: [Color(hex: 0x1F2126), Theme.bg], startPoint: .top, endPoint: .center)
    }
}

/// Answers on press, not on release.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.97 : 1).animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

/// A row that can be clicked says so under the pointer.
private struct RowHover: ViewModifier {
    @State private var over = false
    func body(content: Content) -> some View {
        content
            .background(Color.white.opacity(over ? 0.05 : 0), in: RoundedRectangle(cornerRadius: 8).inset(by: -1))
            .padding(.horizontal, -8)
            .onHover { over = $0 }
    }
}

extension View {
    func clickableRow() -> some View { padding(.horizontal, 8).contentShape(Rectangle()).modifier(RowHover()) }
}

struct CardHeader: View {
    let title: String
    var subtitle: String? = nil
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.text)
            Spacer()
            if let subtitle { Text(subtitle).font(.system(size: 12)).foregroundStyle(Theme.faint) }
        }
        .padding(.bottom, 12)
    }
}

struct Pill: View {
    let text: String
    var color: Color = Theme.muted
    var filled = false
    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .lineLimit(1)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .foregroundStyle(color)
            .background(color.opacity(filled ? 0.16 : 0.09), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}

struct Dot: View {
    let color: Color
    var size: CGFloat = 8
    var body: some View { Circle().fill(color).frame(width: size, height: size) }
}

struct PageTitle: View {
    let title: String
    var subtitle: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 30, weight: .light)).tracking(-0.3).foregroundStyle(Theme.text)
            if let subtitle { Text(subtitle).font(.system(size: 13)).foregroundStyle(Theme.muted) }
        }
    }
}

struct EmptyLine: View {
    let text: String
    var body: some View { Text(text).font(.system(size: 13)).foregroundStyle(Theme.faint).padding(.vertical, 6) }
}

struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 14).frame(height: 32)
            .foregroundStyle(Theme.sidebar)
            .background(Theme.text.opacity(configuration.isPressed ? 0.85 : 1), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.97 : 1).animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

struct GhostButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .padding(.horizontal, 12).frame(height: 32)
            .foregroundStyle(Theme.text)
            .background(Theme.cardRaised.opacity(configuration.isPressed ? 0.6 : 1), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Theme.lineStrong))
            .scaleEffect(configuration.isPressed ? 0.97 : 1).animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}
