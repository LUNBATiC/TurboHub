import SwiftUI
import UIKit

struct TVAmbientBackground: View {
    var style: AmbientBackground.Style = .home
    var body: some View { Color(hex: 0x0B0B18).ignoresSafeArea() }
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
    func tvGlassCard(radius: CGFloat = 24, tint: Color = Color(hex: 0x181824), tintOpacity: Double = 0.72) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(tint.opacity(tintOpacity), in: shape)
            .background(.ultraThinMaterial, in: shape)
            .overlay(shape.strokeBorder(.white.opacity(0.12), lineWidth: 1))
    }
}

// Draw the outline before the transform, so the image and its edge grow together.
struct TVLift: ViewModifier {
    @Environment(\.isFocused) private var focused
    let radius: CGFloat
    let scale: CGFloat
    var width: CGFloat = 5
    func body(content: Content) -> some View {
        content
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                .stroke(Color.thAccent.opacity(focused ? 1 : 0), lineWidth: width))
            .shadow(color: .black.opacity(focused ? 0.45 : 0), radius: 24, y: 10)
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
        configuration.label.font(.system(size: 19, weight: .semibold)).foregroundStyle(.white)
            .padding(.horizontal, 22).frame(height: 54)
            .background(prominent ? Color.thAccent.opacity(0.34) : Color.white.opacity(0.1), in: Capsule())
            .modifier(TVLift(radius: 27, scale: 1.10))
    }
}

struct TVPillStyle: ButtonStyle {
    var selected = false
    var tab = false
    var scale: CGFloat = 1.08
    func makeBody(configuration: Configuration) -> some View {
        Pill(label: configuration.label, selected: selected, tab: tab, scale: scale)
    }
    private struct Pill: View {
        let label: ButtonStyleConfiguration.Label
        let selected: Bool
        let tab: Bool
        let scale: CGFloat
        @Environment(\.isFocused) private var focused
        var body: some View {
            let active = selected || focused
            label.foregroundStyle(active ? Color.black : Color.white)
                .font(.system(size: 20, weight: .semibold))
                .padding(.horizontal, 22)
                .frame(height: 48)
                .background(active ? Color.white : (tab ? Color.clear : Color.black.opacity(0.52)), in: Capsule())
                .shadow(color: .black.opacity(focused ? 0.42 : 0), radius: 20, y: 8)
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
        configuration.label.foregroundStyle(.white).background(.black.opacity(0.55), in: Circle())
            .modifier(TVLift(radius: 100, scale: scale))
    }
}

struct TVBareStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}

/// White "更多" pill used at the end of home row titles. Focus uses the shared accent outline.
struct TVMoreButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 19, weight: .bold))
            .foregroundStyle(Color.black)
            .padding(.horizontal, 20)
            .frame(height: 44)
            .background(Color.white, in: Capsule())
            .modifier(TVLift(radius: 22, scale: 1.08, width: 4))
    }
}

/// Capsule primary action: dark glass by default, solid white with dark contents while focused.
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
        .foregroundStyle(focused ? Color.black : Color.white)
        .padding(.horizontal, 28)
        .frame(width: 300, height: 64)
        .background(focused ? Color.white : Color.black.opacity(0.55), in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(focused ? 0 : 0.22), lineWidth: 1))
        .shadow(color: .black.opacity(focused ? 0.45 : 0), radius: 24, y: 10)
        .scaleEffect(focused ? 1.06 : 1)
        .animation(.easeOut(duration: 0.2), value: focused)
    }
}

struct TVLoadingPill: View {
    var body: some View {
        HStack(spacing: 10) {
            ProgressView().tint(.black)
            Text("正在加载")
                .font(.system(size: 21, weight: .bold))
        }
        .foregroundStyle(.black)
        .padding(.horizontal, 28)
        .frame(width: 300, height: 64)
        .background(Color.white, in: Capsule())
    }
}

/// Round 64pt operation icon. Focus turns the circle solid white and the glyph dark so nothing is hidden.
struct TVDetailIconLabel: View {
    let systemName: String
    var selected: Bool = false
    @Environment(\.isFocused) private var focused

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 25, weight: .semibold))
            .foregroundStyle(focused ? Color.black : Color.white)
            .frame(width: 64, height: 64)
            .background(focused ? Color.white : Color.black.opacity(0.52), in: Circle())
            .overlay(Circle().strokeBorder(Color.white.opacity(focused || selected ? 0 : 0.24), lineWidth: 1))
            .shadow(color: .black.opacity(focused ? 0.45 : 0), radius: 22, y: 9)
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
                .modifier(TVLift(radius: 16, scale: large ? 1.12 : 1.08))
            VStack(spacing: 4) {
                Text(hub.displayTitle(for: item, siteKey: siteKey)).font(.system(size: 20, weight: .semibold))
                Text(caption).font(.system(size: 16)).foregroundStyle(.white.opacity(0.68))
            }.foregroundStyle(.white).lineLimit(1).frame(height: 54, alignment: .top)
                .padding(.top, 12).offset(y: focused ? (large ? captionLift : 10) : 0)
                .animation(.easeOut(duration: 0.2), value: focused)
        }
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
        configuration.label.modifier(TVLift(radius: 18, scale: 1.05, width: 4))
    }
}


struct TVDetailSectionFocus: ViewModifier {
    @Environment(\.isFocused) private var focused
    func body(content: Content) -> some View {
        content
            .padding(.vertical, 12)
            .padding(.horizontal, 16)
            .background(RoundedRectangle(cornerRadius: 24).fill(focused ? Color.white.opacity(0.07) : Color.clear))
            .scaleEffect(focused ? 1.025 : 1)
            .animation(.easeOut(duration: 0.2), value: focused)
    }
}
