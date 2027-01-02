import SwiftUI
import UIKit

// MARK: - Unified TV glass design

/// Single source of truth for the Apple TV "3D HD transparent glass" look. Every focusable control,
/// card, panel and module in the app uses this one surface so radius, tint, highlights and shadows stay
/// consistent across pages.
enum TVGlassStyle {
    static let radius: CGFloat = 24
}

/// Native Liquid Glass (`glassEffect`) with layered depth: a translucent dark tint for text contrast,
/// a top-lit specular sheen for thickness, a soft bottom inner shade, and a floating drop shadow.
/// Focus makes the glass brighter and more transparent with a stronger highlight and deeper shadow —
/// no colored outline is ever drawn.
struct TVGlassSurface<S: Shape>: View {
    let shape: S
    var forcedFocused: Bool? = nil
    var prominent: Bool = false
    @Environment(\.isFocused) private var environmentFocused

    private var focused: Bool { forcedFocused ?? environmentFocused }

    var body: some View {
        ZStack {
            shape
                .fill(.clear)
                .glassEffect(.regular, in: shape)

            shape
                .fill(
                    LinearGradient(
                        colors: [
                            Color(hex: 0x2A2338).opacity(focused ? 0.16 : 0.28),
                            Color(hex: 0x0A0712).opacity(focused ? 0.14 : 0.26)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            if prominent {
                shape
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.thAccent.opacity(focused ? 0.30 : 0.20),
                                Color.thAccent.opacity(0.06)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }

            // Top specular highlight — brighter while focused so the glass lifts off the page.
            shape
                .fill(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(focused ? 0.34 : 0.16),
                            Color.white.opacity(focused ? 0.08 : 0.03),
                            .clear
                        ],
                        startPoint: .top,
                        endPoint: .center
                    )
                )

            // Inner bottom shade gives the pane visible thickness.
            shape
                .fill(
                    LinearGradient(
                        colors: [.clear, Color.black.opacity(focused ? 0.26 : 0.18)],
                        startPoint: .center,
                        endPoint: .bottom
                    )
                )
        }
        .compositingGroup()
        .shadow(color: .black.opacity(focused ? 0.58 : 0.32), radius: focused ? 28 : 15, x: 0, y: focused ? 15 : 8)
        .shadow(color: .white.opacity(focused ? 0.10 : 0.03), radius: focused ? 12 : 6, x: 0, y: -2)
    }
}

// MARK: - Backgrounds

struct TVAmbientBackground: View {
    var style: AmbientBackground.Style = .home
    var body: some View { AmbientBackground(style: style) }
}

struct PosterAmbientBackground: View {
    let posterURL: String?
    var style: AmbientBackground.Style = .home
    var body: some View {
        TVAmbientBackground(style: style)
            .overlay {
                if let posterURL {
                    PosterImage(rawURL: posterURL).blur(radius: 48).opacity(0.13)
                }
            }.clipped().ignoresSafeArea()
    }
}

extension View {
    /// Applies the shared glass surface to any shape (cards, pills, circles, panels).
    func tvGlass<S: Shape>(_ shape: S, prominent: Bool = false, focused: Bool? = nil) -> some View {
        background(TVGlassSurface(shape: shape, forcedFocused: focused, prominent: prominent))
    }

    /// Shared glass card used by modules, panels and every focusable card in the TV app.
    func tvGlassCard(radius: CGFloat = 24, tint: Color = Color(hex: 0x181824), tintOpacity: Double = 0.72) -> some View {
        modifier(TVGlassCardBackground())
    }
}

private struct TVGlassCardBackground: ViewModifier {
    @Environment(\.isFocused) private var focused
    func body(content: Content) -> some View {
        content.background(
            TVGlassSurface(
                shape: RoundedRectangle(cornerRadius: TVGlassStyle.radius, style: .continuous),
                forcedFocused: focused
            )
        )
    }
}

// MARK: - Focus lift

/// Focus is communicated by glass brightness, highlight, deeper shadow and scale only — never a stroke.
struct TVLift: ViewModifier {
    @Environment(\.isFocused) private var focused
    let radius: CGFloat
    let scale: CGFloat
    var width: CGFloat = 5
    func body(content: Content) -> some View {
        content
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color.white.opacity(focused ? 0.22 : 0), .clear],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .allowsHitTesting(false)
            }
            .shadow(color: .black.opacity(focused ? 0.55 : 0.28), radius: focused ? 26 : 16, x: 0, y: focused ? 14 : 8)
            .scaleEffect(focused ? scale : 1)
            .animation(.easeOut(duration: 0.2), value: focused)
    }
}

struct TVCardButtonStyle: ButtonStyle {
    var radius: CGFloat = 22
    var scale: CGFloat = 1.10
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(TVLift(radius: radius, scale: max(scale, 1.08), width: scale >= 1.10 ? 5 : 4))
    }
}

struct TVGlassButtonStyle: ButtonStyle {
    var prominent = false
    func makeBody(configuration: Configuration) -> some View {
        TVGlassButtonBody(label: configuration.label, prominent: prominent)
    }

    private struct TVGlassButtonBody: View {
        let label: ButtonStyleConfiguration.Label
        let prominent: Bool
        @Environment(\.isFocused) private var focused

        var body: some View {
            label
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.45), radius: 4, x: 0, y: 1)
                .padding(.horizontal, 22)
                .frame(height: 54)
                .background(
                    TVGlassSurface(
                        shape: Capsule(style: .continuous),
                        forcedFocused: focused,
                        prominent: prominent
                    )
                )
                .scaleEffect(focused ? 1.10 : 1)
                .animation(.easeOut(duration: 0.2), value: focused)
        }
    }
}

struct TVPillStyle: ButtonStyle {
    var selected = false
    var tab = false
    var scale: CGFloat = 1.08
    func makeBody(configuration: Configuration) -> some View {
        Pill(label: configuration.label, selected: selected, scale: scale)
    }
    private struct Pill: View {
        let label: ButtonStyleConfiguration.Label
        let selected: Bool
        let scale: CGFloat
        @Environment(\.isFocused) private var focused
        var body: some View {
            label
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.42), radius: 4, x: 0, y: 1)
                .font(.system(size: 20, weight: .semibold))
                .padding(.horizontal, 22)
                .frame(height: 48)
                .background(
                    TVGlassSurface(
                        shape: Capsule(style: .continuous),
                        forcedFocused: focused,
                        prominent: selected
                    )
                )
                .scaleEffect(focused ? scale : 1)
                .animation(.easeOut(duration: 0.2), value: focused)
        }
    }
}

struct TVGlassCircleButton: View {
    let systemName: String
    var size: CGFloat = 60
    var action: () -> Void
    var body: some View {
        Button(action: action) { TVGlassCircleLabel(systemName: systemName, size: size) }
            .buttonStyle(TVCircleButtonStyle())
    }
}

struct TVGlassCircleLabel: View {
    let systemName: String
    let size: CGFloat
    var body: some View {
        Image(systemName: systemName).font(.system(size: size * 0.38, weight: .semibold))
            .frame(width: size, height: size)
    }
}

struct TVCircleButtonStyle: ButtonStyle {
    var scale: CGFloat = 1.12
    func makeBody(configuration: Configuration) -> some View {
        TVCircleButtonBody(label: configuration.label, scale: scale)
    }

    private struct TVCircleButtonBody: View {
        let label: ButtonStyleConfiguration.Label
        let scale: CGFloat
        @Environment(\.isFocused) private var focused

        var body: some View {
            label
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.45), radius: 4, x: 0, y: 1)
                .background(
                    TVGlassSurface(
                        shape: Circle(),
                        forcedFocused: focused
                    )
                )
                .scaleEffect(focused ? scale : 1)
                .animation(.easeOut(duration: 0.2), value: focused)
        }
    }
}

struct TVBareStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}

/// Glass "更多" pill used at the end of home row titles.
struct TVMoreButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        TVMoreButtonBody(label: configuration.label)
    }

    private struct TVMoreButtonBody: View {
        let label: ButtonStyleConfiguration.Label
        @Environment(\.isFocused) private var focused

        var body: some View {
            label
                .font(.system(size: 19, weight: .bold))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.42), radius: 4, x: 0, y: 1)
                .padding(.horizontal, 20)
                .frame(height: 44)
                .background(
                    TVGlassSurface(
                        shape: Capsule(style: .continuous),
                        forcedFocused: focused
                    )
                )
                .scaleEffect(focused ? 1.08 : 1)
                .animation(.easeOut(duration: 0.2), value: focused)
        }
    }
}

/// Capsule primary action rendered as raised glass; focus brightens the glass instead of filling it white.
struct TVPrimaryActionLabel: View {
    let title: String
    var systemImage: String = "play.fill"
    @Environment(\.isFocused) private var focused

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: 21, weight: .bold))
            Text(title)
                .font(.system(size: 21, weight: .bold))
                .lineLimit(1)
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.45), radius: 4, x: 0, y: 1)
        .padding(.horizontal, 28)
        .frame(width: 300, height: 64)
        .background(
            TVGlassSurface(
                shape: Capsule(style: .continuous),
                forcedFocused: focused,
                prominent: true
            )
        )
        .scaleEffect(focused ? 1.06 : 1)
        .animation(.easeOut(duration: 0.2), value: focused)
    }
}

struct TVLoadingPill: View {
    var body: some View {
        HStack(spacing: 10) {
            ProgressView().tint(.white)
            Text("正在加载")
                .font(.system(size: 21, weight: .bold))
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.42), radius: 4, x: 0, y: 1)
        .padding(.horizontal, 28)
        .frame(width: 300, height: 64)
        .background(TVGlassSurface(shape: Capsule(style: .continuous)))
    }
}

/// Round 64pt operation icon rendered in glass. Focus lifts and brightens the pane; no outline is drawn.
struct TVDetailIconLabel: View {
    let systemName: String
    var selected: Bool = false
    @Environment(\.isFocused) private var focused

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 25, weight: .semibold))
            .foregroundStyle(selected ? Color.thAccentBright : Color.white)
            .shadow(color: .black.opacity(0.45), radius: 4, x: 0, y: 1)
            .frame(width: 64, height: 64)
            .background(
                TVGlassSurface(
                    shape: Circle(),
                    forcedFocused: focused,
                    prominent: selected
                )
            )
            .scaleEffect(focused ? 1.08 : 1)
            .animation(.easeOut(duration: 0.2), value: focused)
    }
}

struct TVPosterCard: View {
    let item: MediaItem
    let siteKey: String
    var large = true
    var source: String? = nil
    var captionLift: CGFloat = 24
    @Environment(AppModel.self) private var app
    @Environment(\.isFocused) private var focused
    var body: some View {
        let hub = app.tvMetadata
        let year = hub.displayYear(for: item, siteKey: siteKey)
        let size = MediaFileClassifier.sizeLabel(from: item.remarks ?? "")
        let caption = [source, size ?? year ?? item.remarks].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        VStack(spacing: 0) {
            Color(hex: 0x191925).aspectRatio(2.0 / 3.0, contentMode: .fit)
                .overlay(PosterImage(rawURL: hub.posterURL(for: item, siteKey: siteKey)))
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            VStack(spacing: 4) {
                Text(hub.displayTitle(for: item, siteKey: siteKey))
                    .font(.system(size: 20, weight: .semibold))
                    .shadow(color: .black.opacity(0.45), radius: 3, x: 0, y: 1)
                Text(caption)
                    .font(.system(size: 16))
                    .foregroundStyle(.white.opacity(0.72))
                    .shadow(color: .black.opacity(0.4), radius: 3, x: 0, y: 1)
            }.foregroundStyle(.white).lineLimit(1).frame(height: 54, alignment: .top)
                .padding(.top, 12)
        }
        .padding(8)
        .background(
            TVGlassSurface(
                shape: RoundedRectangle(cornerRadius: TVGlassStyle.radius, style: .continuous),
                forcedFocused: focused
            )
        )
        .scaleEffect(focused ? (large ? 1.06 : 1.04) : 1)
        .animation(.easeOut(duration: 0.2), value: focused)
    }
}

struct TVHeroArtwork: View {
    let url: String?
    let fallback: String?
    @Environment(\.posterOrigin) private var origin
    @State private var displayed: Image?
    @State private var displayedKey: String?
    var body: some View {
        ZStack {
            Color(hex: 0x111121)
            if let displayed {
                TVHeroImagePair(image: displayed)
                    .id(displayedKey)
                    .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
            } else {
                AsyncImage(url: ImageURL.resolve(fallback, origin: origin), transaction: Transaction(animation: .easeOut(duration: 0.25))) { phase in
                    if let image = phase.image {
                        TVHeroImagePair(image: image)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .overlay(LinearGradient(colors: [.clear, .black.opacity(0.20), Color(hex: 0x0B0B18).opacity(0.92)], startPoint: .top, endPoint: .bottom))
        .overlay(LinearGradient(colors: [.black.opacity(0.58), .clear], startPoint: .leading, endPoint: .center))
        .animation(.easeInOut(duration: 0.68), value: displayedKey)
        .task(id: "\(url ?? "")|\(fallback ?? "")|\(origin ?? "")") {
            for raw in [url, fallback] {
                guard let resolved = ImageURL.resolve(raw, origin: origin),
                      let (data, _) = try? await URLSession.shared.data(from: resolved),
                      let image = UIImage(data: data), !Task.isCancelled else { continue }
                let key = raw ?? resolved.absoluteString
                withAnimation(.easeInOut(duration: 0.68)) {
                    displayed = Image(uiImage: image)
                    displayedKey = key
                }
                return
            }
            if !Task.isCancelled {
                withAnimation(.easeOut(duration: 0.25)) {
                    displayed = nil
                    displayedKey = nil
                }
            }
        }
    }
}

/// Shows the complete image without cropping, with a blurred fill of the same artwork behind it so the
/// hero region stays edge-to-edge.
private struct TVHeroImagePair: View {
    let image: Image
    var body: some View {
        ZStack {
            image.resizable().scaledToFill()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .blur(radius: 30)
                .scaleEffect(1.06)
                .opacity(0.70)
            image.resizable().scaledToFit()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct TVHeroTitle: View {
    let title: String
    let logo: String?
    var body: some View {
        AsyncImage(url: ImageURL.resolve(logo)) { phase in
            if let image = phase.image { image.resizable().scaledToFit() }
            else { Text(title).font(.system(size: 68, weight: .heavy)).lineLimit(1).minimumScaleFactor(0.45) }
        }.frame(maxWidth: .infinity, alignment: .leading).frame(height: 120, alignment: .bottomLeading)
            .foregroundStyle(.white).shadow(color: .black.opacity(0.65), radius: 10)
    }
}

struct TVResourceStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(TVLift(radius: TVGlassStyle.radius, scale: 1.05, width: 4))
    }
}

struct TVDetailSectionFocus: ViewModifier {
    @Environment(\.isFocused) private var focused
    func body(content: Content) -> some View {
        content
            .padding(.vertical, 12)
            .padding(.horizontal, 16)
            .background(
                TVGlassSurface(
                    shape: RoundedRectangle(cornerRadius: TVGlassStyle.radius, style: .continuous),
                    forcedFocused: focused
                )
                    .opacity(focused ? 1 : 0)
            )
            .scaleEffect(focused ? 1.025 : 1)
            .animation(.easeOut(duration: 0.2), value: focused)
    }
}
