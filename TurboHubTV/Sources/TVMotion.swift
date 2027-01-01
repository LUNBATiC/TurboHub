import SwiftUI

/// A poster tile for the 10-foot UI. Each poster is its own glass card; focus styling lives on the
/// surrounding `TVCardButtonStyle` so no default white focus plate is ever drawn over the artwork.
struct TVPosterCard: View {
    let item: MediaItem
    let siteKey: String
    var large: Bool = true

    @Environment(AppModel.self) private var app

    var body: some View {
        let hub = app.tvMetadata
        let poster = hub.posterURL(for: item, siteKey: siteKey)
        let title = hub.displayTitle(for: item, siteKey: siteKey)
        let year = hub.displayYear(for: item, siteKey: siteKey)
        let rating = hub.displayRating(for: item, siteKey: siteKey)
        let custom = hub.isCustomized(siteKey: siteKey, itemID: item.id)
        let matched = hub.hasMatch(siteKey: siteKey, itemID: item.id)
        let innerRadius: CGFloat = large ? 17 : 14
        let outerRadius: CGFloat = large ? 24 : 20
        return VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .bottomLeading) {
                Color.clear
                    .aspectRatio(0.70, contentMode: .fit)
                    .overlay(PosterImage(rawURL: poster))
                    .clipped()

                LinearGradient(
                    colors: [.clear, .black.opacity(0.10), .black.opacity(0.82)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .allowsHitTesting(false)

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        if let rating {
                            Text(String(format: "★ %.1f", rating))
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 8)
                                .frame(height: 26)
                                .background(.ultraThinMaterial, in: Capsule(style: .continuous))
                                .overlay(Capsule(style: .continuous).strokeBorder(Color.white.opacity(0.30), lineWidth: 0.8))
                        }
                        if custom {
                            TVGlassBadge(text: "自定义", color: .thAccent)
                        } else if matched {
                            TVGlassBadge(text: "TMDB", color: .thGreen)
                        }
                        Spacer(minLength: 0)
                    }
                    Spacer(minLength: 0)
                    Text(title)
                        .font(.system(size: large ? 20 : 17, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .truncationMode(.tail)
                        .shadow(color: .black.opacity(0.6), radius: 5, x: 0, y: 1)
                    Text([year, item.remarks].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.system(size: large ? 14 : 12.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.82))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .padding(.horizontal, large ? 13 : 10)
                .padding(.vertical, large ? 12 : 9)
            }
            .clipShape(RoundedRectangle(cornerRadius: innerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: innerRadius, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.7)
                    .allowsHitTesting(false)
            )
        }
        .padding(large ? 9 : 7)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: outerRadius, style: .continuous))
        .background(Color(hex: 0x15121E).opacity(0.42), in: RoundedRectangle(cornerRadius: outerRadius, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: outerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: outerRadius, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.22), Color.white.opacity(0.06)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.9
                )
                .allowsHitTesting(false)
        )
        .shadow(color: .black.opacity(0.28), radius: 12, x: 0, y: 7)
    }
}

private struct TVGlassBadge: View {
    let text: String
    var color: Color = .thAccent

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .background(color.opacity(0.20), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(color.opacity(0.72), lineWidth: 0.7)
            )
    }
}

// MARK: - Backgrounds

/// Bright, translucent glass backdrop for tvOS. Unlike the phone layout this keeps more colour visible so
/// frosted glass panels read as transparent layers rather than a single dark slab.
struct TVAmbientBackground: View {
    var style: AmbientBackground.Style = .home

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color(hex: 0x0B0911)
                MeshGradient(width: 3, height: 3, points: points, colors: colors)
                    .frame(width: proxy.size.width * 1.36, height: proxy.size.height * 1.36)
                    .blur(radius: 54)
                    .opacity(0.94)
                    .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
                RadialGradient(
                    colors: [Color.white.opacity(0.12), .clear],
                    center: .topLeading,
                    startRadius: 0,
                    endRadius: max(proxy.size.width, proxy.size.height) * 0.85
                )
                RadialGradient(
                    colors: [Color(hex: 0x5C7BFF).opacity(0.10), .clear],
                    center: .bottomTrailing,
                    startRadius: 0,
                    endRadius: max(proxy.size.width, proxy.size.height) * 0.7
                )
                Color.black.opacity(style == .connect ? 0.14 : 0.10)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    private var points: [SIMD2<Float>] {
        switch style {
        case .home:
            return [
                SIMD2<Float>(0.0, 0.0), SIMD2<Float>(0.55, 0.02), SIMD2<Float>(1.0, 0.0),
                SIMD2<Float>(0.0, 0.42), SIMD2<Float>(0.48, 0.48), SIMD2<Float>(1.0, 0.38),
                SIMD2<Float>(0.0, 1.0), SIMD2<Float>(0.42, 0.96), SIMD2<Float>(1.0, 1.0)
            ]
        case .settings:
            return [
                SIMD2<Float>(0.0, 0.0), SIMD2<Float>(0.42, 0.06), SIMD2<Float>(1.0, 0.04),
                SIMD2<Float>(0.04, 0.38), SIMD2<Float>(0.55, 0.44), SIMD2<Float>(1.0, 0.40),
                SIMD2<Float>(0.0, 1.0), SIMD2<Float>(0.48, 0.94), SIMD2<Float>(1.0, 0.92)
            ]
        case .detail:
            return [
                SIMD2<Float>(0.0, 0.0), SIMD2<Float>(0.50, 0.04), SIMD2<Float>(1.0, 0.0),
                SIMD2<Float>(0.0, 0.46), SIMD2<Float>(0.52, 0.52), SIMD2<Float>(1.0, 0.44),
                SIMD2<Float>(0.0, 1.0), SIMD2<Float>(0.45, 0.95), SIMD2<Float>(1.0, 1.0)
            ]
        case .connect, .plain:
            return [
                SIMD2<Float>(0.0, 0.0), SIMD2<Float>(0.56, 0.0), SIMD2<Float>(1.0, 0.0),
                SIMD2<Float>(0.0, 0.50), SIMD2<Float>(0.50, 0.50), SIMD2<Float>(1.0, 0.50),
                SIMD2<Float>(0.0, 1.0), SIMD2<Float>(0.50, 1.0), SIMD2<Float>(1.0, 1.0)
            ]
        }
    }

    private var colors: [Color] {
        switch style {
        case .home:
            return [
                Color(hex: 0x4A2B68), Color(hex: 0x5E3670), Color(hex: 0x2E1F4A),
                Color(hex: 0x52334C), Color(hex: 0x6B3E58), Color(hex: 0x3A2B55),
                Color(hex: 0x231B36), Color(hex: 0x1C1730), Color(hex: 0x120F1E)
            ]
        case .settings:
            return [
                Color(hex: 0x4E3A33), Color(hex: 0x353247), Color(hex: 0x293A57),
                Color(hex: 0x42342E), Color(hex: 0x2A2938), Color(hex: 0x2D3A58),
                Color(hex: 0x231F2C), Color(hex: 0x1D1B27), Color(hex: 0x13121A)
            ]
        case .detail:
            return [
                Color(hex: 0x243758), Color(hex: 0x2E3154), Color(hex: 0x1C2A49),
                Color(hex: 0x2E2848), Color(hex: 0x3C2E4E), Color(hex: 0x1E2D4C),
                Color(hex: 0x151B2C), Color(hex: 0x121726), Color(hex: 0x0D101C)
            ]
        case .connect:
            return [
                Color(hex: 0x543329), Color(hex: 0x693F32), Color(hex: 0x2B2A49),
                Color(hex: 0x402E4B), Color(hex: 0x3F2B34), Color(hex: 0x342E4B),
                Color(hex: 0x1E1927), Color(hex: 0x1A1623), Color(hex: 0x12101A)
            ]
        case .plain:
            return [
                Color(hex: 0x272238), Color(hex: 0x302A46), Color(hex: 0x211F33),
                Color(hex: 0x2A2438), Color(hex: 0x2F2740), Color(hex: 0x211F31),
                Color(hex: 0x171523), Color(hex: 0x15131F), Color(hex: 0x100E18)
            ]
        }
    }
}

/// Luminous blurred-poster backdrop that borrows the colours of the poster the remote is on.
struct PosterAmbientBackground: View {
    let posterURL: String?
    var style: AmbientBackground.Style = .home

    var body: some View {
        ZStack {
            TVAmbientBackground(style: style)
            if let posterURL, let url = ImageURL.resolve(posterURL, origin: nil) {
                AsyncImage(url: url, transaction: Transaction(animation: .easeInOut(duration: 0.55))) { phase in
                    if case .success(let image) = phase {
                        image.resizable()
                            .scaledToFill()
                            .scaleEffect(1.14)
                            .blur(radius: 40)
                            .saturation(1.35)
                            .opacity(0.64)
                    }
                }
                .id(posterURL)
                .transition(.opacity)
            }
            LinearGradient(
                colors: [
                    Color(hex: 0x0B0911).opacity(0.18),
                    Color(hex: 0x0B0911).opacity(0.36),
                    Color(hex: 0x0B0911).opacity(0.58)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            Color.black.opacity(0.04)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .animation(.easeInOut(duration: 0.55), value: posterURL)
    }
}

// MARK: - Transparent glass surfaces

struct TVGlassCardModifier: ViewModifier {
    var radius: CGFloat = 24
    var tint: Color = Color(hex: 0x18151D)
    var tintOpacity: Double = 0.72
    var strokeOpacity: Double = 0.10

    func body(content: Content) -> some View {
        content
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .background(
                LinearGradient(
                    colors: [
                        Color.white.opacity(0.12),
                        Color.white.opacity(0.035),
                        tint.opacity(min(max(tintOpacity, 0), 1) * 0.18)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: RoundedRectangle(cornerRadius: radius, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color.white.opacity(0.10), .clear],
                            startPoint: .top,
                            endPoint: .center
                        )
                    )
                    .allowsHitTesting(false)
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.40), Color.white.opacity(0.08)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.0
                    )
                    .allowsHitTesting(false)
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(Color.white.opacity(strokeOpacity), lineWidth: 0.7)
                    .allowsHitTesting(false)
            )
            .shadow(color: .black.opacity(0.20), radius: 20, x: 0, y: 10)
            .shadow(color: .white.opacity(0.04), radius: 2, x: 0, y: -1)
    }
}

extension View {
    func tvGlassCard(radius: CGFloat = 24, tint: Color = Color(hex: 0x18151D), tintOpacity: Double = 0.72) -> some View {
        modifier(TVGlassCardModifier(radius: radius, tint: tint, tintOpacity: tintOpacity))
    }
}

// MARK: - Focus & buttons

/// Focus lift without any opaque white system highlight: only a translucent glass ring, depth shadow and spring scale.
struct TVFocusLift: ViewModifier {
    var radius: CGFloat = 20
    var scale: CGFloat = 1.045
    @Environment(\.isFocused) private var isFocused

    func body(content: Content) -> some View {
        content
            .scaleEffect(isFocused ? scale : 1)
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(isFocused ? 0.95 : 0),
                                Color.white.opacity(isFocused ? 0.35 : 0)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: isFocused ? 2 : 0
                    )
                    .allowsHitTesting(false)
            )
            .shadow(color: isFocused ? Color.white.opacity(0.20) : .clear, radius: isFocused ? 18 : 0, x: 0, y: 8)
            .shadow(color: isFocused ? Color.thAccent.opacity(0.12) : .clear, radius: isFocused ? 14 : 0)
            .animation(.interactiveSpring(response: 0.30, dampingFraction: 0.82), value: isFocused)
            .focusEffectDisabled()
    }
}

/// White-text transparent glass capsule button for the whole TV UI.
struct TVGlassButtonStyle: ButtonStyle {
    var prominent: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        TVGlassButtonLabel(configuration: configuration, prominent: prominent)
    }
}

private struct TVGlassButtonLabel: View {
    let configuration: ButtonStyleConfiguration
    let prominent: Bool
    @Environment(\.isFocused) private var isFocused

    var body: some View {
        configuration.label
            .font(.system(size: 19, weight: .semibold))
            .foregroundStyle(Color.white)
            .padding(.horizontal, 22)
            .frame(height: 54)
            .background(.ultraThinMaterial, in: Capsule(style: .continuous))
            .background(
                LinearGradient(
                    colors: [
                        Color.white.opacity(isFocused ? 0.18 : 0.06),
                        Color.white.opacity(0.02),
                        (prominent ? Color.thAccent : Color.white).opacity(isFocused ? 0.16 : (prominent ? 0.08 : 0.015))
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: Capsule(style: .continuous)
            )
            .overlay(
                Capsule(style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color.white.opacity(isFocused ? 0.16 : 0.05), .clear],
                            startPoint: .top,
                            endPoint: .center
                        )
                    )
                    .allowsHitTesting(false)
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(isFocused ? 0.95 : 0.24),
                                Color.white.opacity(isFocused ? 0.36 : 0.06)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: isFocused ? 2 : 0.8
                    )
                    .allowsHitTesting(false)
            )
            .shadow(color: .black.opacity(0.18), radius: 8, x: 0, y: 4)
            .shadow(color: isFocused ? Color.white.opacity(0.18) : .clear, radius: isFocused ? 18 : 0, x: 0, y: 8)
            .scaleEffect(isFocused ? 1.06 : (configuration.isPressed ? 0.97 : 1))
            .opacity(configuration.isPressed ? 0.86 : 1)
            .animation(.interactiveSpring(response: 0.26, dampingFraction: 0.80), value: isFocused)
            .focusEffectDisabled()
    }
}

struct TVGlassCircleButton: View {
    let systemName: String
    var size: CGFloat = 60
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            TVGlassCircleLabel(systemName: systemName, size: size)
        }
        .buttonStyle(TVCircleButtonStyle())
        .focusEffectDisabled()
    }
}

struct TVGlassCircleLabel: View {
    let systemName: String
    let size: CGFloat

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size * 0.36, weight: .semibold))
            .foregroundStyle(Color.white)
            .frame(width: size, height: size)
            .background(.ultraThinMaterial, in: Circle())
            .background(Color.white.opacity(0.05), in: Circle())
            .overlay(
                Circle().strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.28), Color.white.opacity(0.07)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.8
                )
                .allowsHitTesting(false)
            )
            .shadow(color: .black.opacity(0.20), radius: 8, x: 0, y: 5)
    }
}

struct TVCircleButtonStyle: ButtonStyle {
    var scale: CGFloat = 1.06

    func makeBody(configuration: Configuration) -> some View {
        TVCircleButtonBody(configuration: configuration, scale: scale)
    }
}

private struct TVCircleButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let scale: CGFloat
    @Environment(\.isFocused) private var isFocused

    var body: some View {
        configuration.label
            .scaleEffect(isFocused ? scale : (configuration.isPressed ? 0.97 : 1))
            .overlay(
                Circle()
                    .strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(isFocused ? 0.95 : 0), Color.white.opacity(isFocused ? 0.35 : 0)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: isFocused ? 2.5 : 0
                    )
                    .allowsHitTesting(false)
            )
            .shadow(color: isFocused ? Color.white.opacity(0.20) : .clear, radius: isFocused ? 16 : 0, x: 0, y: 8)
            .shadow(color: isFocused ? Color.thAccent.opacity(0.12) : .clear, radius: isFocused ? 12 : 0)
            .animation(.interactiveSpring(response: 0.28, dampingFraction: 0.82), value: isFocused)
            .focusEffectDisabled()
    }
}

extension View {
    func tvFocusLift(radius: CGFloat = 20, scale: CGFloat = 1.045) -> some View {
        modifier(TVFocusLift(radius: radius, scale: scale))
    }
}

/// Card button focus style for custom glass tiles/cards. The focus ring, scale and shadow belong to the
/// button's own style so they animate reliably without the system's opaque white focus plate.
struct TVCardButtonStyle: ButtonStyle {
    var radius: CGFloat = 22
    var scale: CGFloat = 1.04

    func makeBody(configuration: Configuration) -> some View {
        TVCardButtonBody(configuration: configuration, radius: radius, scale: scale)
    }
}

private struct TVCardButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let radius: CGFloat
    let scale: CGFloat
    @Environment(\.isFocused) private var isFocused

    var body: some View {
        configuration.label
            .scaleEffect(isFocused ? scale : (configuration.isPressed ? 0.98 : 1))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(isFocused ? 0.95 : 0),
                                Color.white.opacity(isFocused ? 0.35 : 0)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: isFocused ? 2.5 : 0
                    )
                    .allowsHitTesting(false)
            )
            .shadow(color: .black.opacity(0.25), radius: 10, x: 0, y: 6)
            .shadow(color: isFocused ? Color.white.opacity(0.18) : .clear, radius: isFocused ? 18 : 0, x: 0, y: 8)
            .shadow(color: isFocused ? Color.thAccent.opacity(0.10) : .clear, radius: isFocused ? 12 : 0)
            .animation(.interactiveSpring(response: 0.30, dampingFraction: 0.82), value: isFocused)
            .focusEffectDisabled()
    }
}

// MARK: - Ambient helpers

/// Reads the focused poster itself so focus changes only repaint the background, not the whole grid.
struct TVHomeAmbientBackground: View {
    @Environment(AppModel.self) private var app

    private var poster: String? {
        if let focused = app.tvMetadata.focusedPosterURL, !focused.isEmpty { return focused }
        guard let session = app.session, let siteKey = session.selectedSite?.key else { return nil }
        if let first = session.items.first {
            return app.tvMetadata.posterURL(for: first, siteKey: siteKey)
        }
        if let first = session.home?.items.first {
            return app.tvMetadata.posterURL(for: first, siteKey: siteKey)
        }
        return nil
    }

    var body: some View {
        PosterAmbientBackground(posterURL: poster, style: .home)
    }
}

struct TVWallAmbientBackground: View {
    @Environment(AppModel.self) private var app

    private var poster: String? {
        if let focused = app.tvMetadata.focusedPosterURL, !focused.isEmpty { return focused }
        guard let first = app.tvMetadata.wallEntries.values.max(by: { $0.lastSeenAt < $1.lastSeenAt }) else { return nil }
        return app.tvMetadata.posterURL(for: first.item, siteKey: first.siteKey)
    }

    var body: some View {
        PosterAmbientBackground(posterURL: poster, style: .home)
    }
}
