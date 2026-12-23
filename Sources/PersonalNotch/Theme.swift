import SwiftUI

/// What the open panel is made of. The closed notch is always black, to match the
/// camera housing.
enum AppTheme: String, CaseIterable {
    case black
    /// The same panel in see-through glass, like Control Center.
    case glass

    var title: String {
        switch self {
        case .black: "Black"
        case .glass: "Liquid Glass"
        }
    }

    private static let key = "appearance.theme"

    static var saved: AppTheme {
        get { UserDefaults.standard.string(forKey: key).flatMap(AppTheme.init) ?? .black }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: key) }
    }
}

private struct ThemeKey: EnvironmentKey {
    static let defaultValue = AppTheme.black
}

extension EnvironmentValues {
    var theme: AppTheme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}

/// White at a given strength. Dimmed text is lifted on glass, where whatever
/// is behind the panel would otherwise wash it out.
struct Ink: ShapeStyle {
    let opacity: Double

    func resolve(in environment: EnvironmentValues) -> Color {
        .white.opacity(environment.theme == .glass ? 1 - (1 - opacity) * 0.5 : opacity)
    }
}

/// The system's primary / secondary / tertiary text levels, with the dimmer
/// ones lifted on glass for the same reason.
struct Tone: ShapeStyle {
    enum Level { case bright, dim, faint }
    let level: Level

    func resolve(in environment: EnvironmentValues) -> AnyShapeStyle {
        let isGlass = environment.theme == .glass
        return switch level {
        case .bright: AnyShapeStyle(.primary)
        case .dim: isGlass ? AnyShapeStyle(.white.opacity(0.85)) : AnyShapeStyle(.secondary)
        case .faint: isGlass ? AnyShapeStyle(.white.opacity(0.72)) : AnyShapeStyle(.tertiary)
        }
    }
}

extension ShapeStyle where Self == Tone {
    static var bright: Tone { Tone(level: .bright) }
    static var dim: Tone { Tone(level: .dim) }
    static var faint: Tone { Tone(level: .faint) }
}

extension ShapeStyle where Self == Ink {
    static func ink(_ opacity: Double) -> Ink { Ink(opacity: opacity) }
}

/// The open panel's material in the Liquid Glass theme: clear glass in the
/// notch shape, with a rim that catches the light.
struct GlassPanel: View {
    /// How much the glass is darkened so white text stays readable on a white page.
    private static let shade = 0.22

    var body: some View {
        let shape = NotchShape(topRadius: NotchShape.openRadii.top, bottomRadius: NotchShape.openRadii.bottom)
        Color.clear
            .glassEffect(.clear.tint(.black.opacity(Self.shade)), in: shape)
            .overlay {
                // Fades out towards the top, where the panel meets the screen's edge.
                shape.stroke(
                    LinearGradient(stops: [.init(color: .white.opacity(0), location: 0),
                                           .init(color: .white.opacity(0.22), location: 0.3),
                                           .init(color: .white.opacity(0.5), location: 1)],
                                   startPoint: .top, endPoint: .bottom),
                    lineWidth: 1.5
                )
                .clipShape(shape)
            }
    }
}

/// Grows a view out of the notch, and back into it.
struct GrowFromNotch: Transition {
    let notch: CGSize
    let panel: CGSize

    func body(content: Content, phase: TransitionPhase) -> some View {
        let size = phase.isIdentity ? panel : notch
        content
            .frame(width: size.width, height: size.height)
            // Holds it against the top edge of the screen while it shrinks.
            .frame(width: panel.width, height: panel.height, alignment: .top)
            .opacity(phase.isIdentity ? 1 : 0)
    }
}
