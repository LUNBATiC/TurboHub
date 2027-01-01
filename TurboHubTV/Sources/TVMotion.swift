import SwiftUI

/// A focus-reactive poster tile for the 10-foot UI.
///
/// The site lists often have no poster at all, so the artwork comes from `TVMetadataHub` (custom poster → TMDB →
/// site). Moving the Siri Remote onto the tile lifts it, tilts it slightly and lights the amber edge.
struct TVPosterCard: View {
    let item: MediaItem
    let siteKey: String
    var large: Bool = true

    @Environment(AppModel.self) private var app
    @Environment(\.isFocused) private var isFocused

    var body: some View {
        let hub = app.tvMetadata
        let poster = hub.posterURL(for: item, siteKey: siteKey)
        let title = hub.displayTitle(for: item, siteKey: siteKey)
        let year = hub.displayYear(for: item, siteKey: siteKey)
        let rating = hub.displayRating(for: item, siteKey: siteKey)
        let custom = hub.isCustomized(siteKey: siteKey, itemID: item.id)
        let matched = hub.hasMatch(siteKey: siteKey, itemID: item.id)
        return ZStack(alignment: .bottomLeading) {
            Color.clear
                .aspectRatio(0.70, contentMode: .fit)
                .overlay(PosterImage(rawURL: poster))
                .clipped()

            LinearGradient(
                colors: [.clear, .black.opacity(0.16), .black.opacity(0.86)],
                startPoint: .top,
                endPoint: .bottom
            )
            .allowsHitTesting(false)

            if isFocused {
                LinearGradient(
                    colors: [Color.white.opacity(0.18), .clear, Color.thAccent.opacity(0.10)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .blendMode(.plusLighter)
                .allowsHitTesting(false)
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    if let rating {
                        Text(String(format: "★ %.1f", rating))
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(Color(hex: 0x1D1408))
                            .padding(.horizontal, 8)
                            .frame(height: 24)
                            .background(Color.thAccent, in: Capsule(style: .continuous))
                    }
                    if custom {
                        InfoBadge(text: "自定义", color: .thAccent)
                    } else if matched {
                        InfoBadge(text: "TMDB", color: .thGreen)
                    }
                    Spacer(minLength: 0)
                }
                Spacer(minLength: 0)
                Text(title)
                    .font(.system(size: large ? 20 : 17, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .shadow(color: .black.opacity(0.6), radius: 5, x: 0, y: 1)
                Text([year, item.remarks].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.system(size: large ? 14 : 12.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.78))
                    .lineLimit(1)
            }
            .padding(.horizontal, large ? 14 : 11)
            .padding(.vertical, large ? 13 : 10)
        }
        .background(Color(hex: 0x1C1724))
        .clipShape(RoundedRectangle(cornerRadius: large ? 22 : 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: large ? 22 : 18, style: .continuous)
                .strokeBorder(Color.white.opacity(isFocused ? 0.9 : 0), lineWidth: 2.2)
        )
        .shadow(color: .black.opacity(0.30), radius: 12, x: 0, y: 8)
        .shadow(color: isFocused ? Color.white.opacity(0.30) : .clear, radius: isFocused ? 24 : 0, x: 0, y: 14)
        .scaleEffect(isFocused ? 1.075 : 1)
        .animation(.interactiveSpring(response: 0.30, dampingFraction: 0.82), value: isFocused)
        .onChange(of: isFocused) { _, focused in
            if focused {
                app.tvMetadata.focusPoster(poster)
            } else if app.tvMetadata.focusedPosterURL == poster {
                app.tvMetadata.focusPoster(nil)
            }
        }
        .onDisappear {
            if app.tvMetadata.focusedPosterURL == poster {
                app.tvMetadata.focusPoster(nil)
            }
        }
    }
}

/// Frosted dark-glass backdrop that borrows the colours of the poster the remote is on.
struct PosterAmbientBackground: View {
    let posterURL: String?
    var style: AmbientBackground.Style = .home

    var body: some View {
        ZStack {
            AmbientBackground(style: style)
            if let posterURL, let url = ImageURL.resolve(posterURL, origin: nil) {
                AsyncImage(url: url, transaction: Transaction(animation: .easeInOut(duration: 0.55))) { phase in
                    if case .success(let image) = phase {
                        image.resizable()
                            .scaledToFill()
                            .scaleEffect(1.1)
                            .blur(radius: 44)
                            .saturation(1.30)
                            .opacity(0.58)
                    }
                }
                .id(posterURL)
                .transition(.opacity)
            }
            LinearGradient(
                colors: [
                    Color(hex: 0x0B0911).opacity(0.50),
                    Color(hex: 0x0B0911).opacity(0.70),
                    Color(hex: 0x0B0911).opacity(0.88)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            Color.black.opacity(0.12)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .animation(.easeInOut(duration: 0.55), value: posterURL)
    }
}

/// Adds the same lift to non-poster focus targets such as episode cards and wall tiles.
struct TVFocusLift: ViewModifier {
    var radius: CGFloat = 20
    var scale: CGFloat = 1.045
    @Environment(\.isFocused) private var isFocused

    func body(content: Content) -> some View {
        content
            .scaleEffect(isFocused ? scale : 1)
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(Color.white.opacity(isFocused ? 0.85 : 0), lineWidth: isFocused ? 2 : 0)
                    .allowsHitTesting(false)
            )
            .shadow(color: isFocused ? Color.white.opacity(0.28) : .clear, radius: isFocused ? 20 : 0, x: 0, y: 10)
            .brightness(isFocused ? 0.04 : 0)
            .animation(.interactiveSpring(response: 0.30, dampingFraction: 0.82), value: isFocused)
    }
}

/// White-text glass button for the whole TV UI. The border and bright glass finish only appear on remote focus.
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
            .padding(.horizontal, 20)
            .frame(height: 52)
            .background(.ultraThinMaterial, in: Capsule(style: .continuous))
            .background(
                LinearGradient(
                    colors: [
                        Color(hex: 0x2A2233).opacity(isFocused ? 0.62 : 0.48),
                        Color(hex: 0x15111C).opacity(isFocused ? 0.56 : 0.46)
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
                            colors: [Color.white.opacity(isFocused ? 0.14 : 0.03), .clear],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(isFocused ? 0.92 : 0), Color.white.opacity(isFocused ? 0.42 : 0)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: isFocused ? 2 : 0
                    )
            )
            .shadow(color: isFocused ? Color.white.opacity(0.26) : .clear, radius: isFocused ? 22 : 0, x: 0, y: 9)
            .scaleEffect(isFocused ? 1.065 : (configuration.isPressed ? 0.97 : 1))
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.interactiveSpring(response: 0.26, dampingFraction: 0.80), value: isFocused)
    }
}

extension View {
    func tvFocusLift(radius: CGFloat = 20, scale: CGFloat = 1.045) -> some View {
        modifier(TVFocusLift(radius: radius, scale: scale))
    }
}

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
