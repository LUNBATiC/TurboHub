import SwiftUI
import UIKit

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        let red = Double((hex >> 16) & 0xFF) / 255.0
        let green = Double((hex >> 8) & 0xFF) / 255.0
        let blue = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: red, green: green, blue: blue, opacity: alpha)
    }

    static let thAccent = Color(hex: 0xE9A23B)
    static let thAccentBright = Color(hex: 0xF4B85A)
    static let thAccentDeep = Color(hex: 0xC47A1E)
    /// Dark purple-red focus outline used across Apple TV cards and buttons.
    static let thFocus = Color(hex: 0x9E1B8B)
    static let thBackground = Color(hex: 0x0E0B12)
    static let thCard = Color(hex: 0x1A171F)
    static let thText = Color(hex: 0xF6F3F8)
    static let thSecondary = Color(hex: 0xA49CA9)
    static let thTertiary = Color(hex: 0x746C7C)
    static let thGreen = Color(hex: 0x3BC97A)
    static let thRed = Color(hex: 0xF06A6A)
    static let thBlue = Color(hex: 0x4D9EEA)
}

extension Font {
    static func thDisplay(_ size: CGFloat = 34) -> Font { .system(size: size, weight: .bold) }
    static func thTitle(_ size: CGFloat = 22) -> Font { .system(size: size, weight: .bold) }
    static func thHeadline(_ size: CGFloat = 17) -> Font { .system(size: size, weight: .semibold) }
    static func thBody(_ size: CGFloat = 15) -> Font { .system(size: size, weight: .regular) }
    static func thCaption(_ size: CGFloat = 13) -> Font { .system(size: size, weight: .regular) }
}

struct AmbientBackground: View {
    enum Style {
        case home
        case settings
        case detail
        case connect
        case plain
    }

    var style: Style = .home

    var body: some View {
        GeometryReader { proxy in
        ZStack {
                Color(hex: 0x0B0911)
                // A muted, multi-tone frosted-glass backdrop: plum, indigo and warm amber stay behind the content.
                MeshGradient(width: 3, height: 3, points: points, colors: colors)
                    .frame(width: proxy.size.width * 1.32, height: proxy.size.height * 1.32)
                    .blur(radius: 48)
                    .opacity(0.84)
                    .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
                RadialGradient(
                    colors: [Color.white.opacity(0.06), .clear],
                    center: .topLeading,
                    startRadius: 0,
                    endRadius: max(proxy.size.width, proxy.size.height) * 0.95
                )
                Color.black.opacity(style == .connect ? 0.26 : 0.22)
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
                Color(hex: 0x3B2446), Color(hex: 0x4A2B4F), Color(hex: 0x24162E),
                Color(hex: 0x3A2630), Color(hex: 0x5A333C), Color(hex: 0x2A1B35),
                Color(hex: 0x1A141F), Color(hex: 0x18121E), Color(hex: 0x100C16)
            ]
        case .settings:
            return [
                Color(hex: 0x3E322D), Color(hex: 0x28232A), Color(hex: 0x1D2838),
                Color(hex: 0x332925), Color(hex: 0x1C1A21), Color(hex: 0x202737),
                Color(hex: 0x1C181D), Color(hex: 0x17151A), Color(hex: 0x111015)
            ]
        case .detail:
            return [
                Color(hex: 0x1D2940), Color(hex: 0x222338), Color(hex: 0x151D30),
                Color(hex: 0x201B2C), Color(hex: 0x2A2030), Color(hex: 0x131B2C),
                Color(hex: 0x0D111C), Color(hex: 0x0D1019), Color(hex: 0x0B0D15)
            ]
        case .connect:
            return [
                Color(hex: 0x3B2622), Color(hex: 0x4A2E25), Color(hex: 0x1C1928),
                Color(hex: 0x2C2030), Color(hex: 0x2A1D24), Color(hex: 0x221D2F),
                Color(hex: 0x14111A), Color(hex: 0x121018), Color(hex: 0x0E0C13)
            ]
        case .plain:
            return [
                Color(hex: 0x18151F), Color(hex: 0x1F1A28), Color(hex: 0x15131D),
                Color(hex: 0x1A1722), Color(hex: 0x1D1824), Color(hex: 0x14131C),
                Color(hex: 0x101017), Color(hex: 0x101016), Color(hex: 0x0D0B12)
            ]
        }
    }
}

// MARK: - Card & button styles

struct GlassCardModifier: ViewModifier {
    var radius: CGFloat = 24
    var tint: Color = Color(hex: 0x18151D)
    var tintOpacity: Double = 0.72
    var strokeOpacity: Double = 0.10

    func body(content: Content) -> some View {
        content
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .background(
                LinearGradient(
                    colors: [tint.opacity(tintOpacity), tint.opacity(tintOpacity * 0.72), Color(hex: 0x30243C).opacity(0.34)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: RoundedRectangle(cornerRadius: radius, style: .continuous)
            )
            .overlay(alignment: .top) {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [Color.white.opacity(0.24), Color.white.opacity(0.04)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
                    .padding(0.5)
                    .allowsHitTesting(false)
            }
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(Color.white.opacity(strokeOpacity), lineWidth: 0.8)
            )
            .shadow(color: .black.opacity(0.30), radius: 20, x: 0, y: 12)
    }
}

extension View {
    func glassCard(radius: CGFloat = 24, tint: Color = Color(hex: 0x18151D), tintOpacity: Double = 0.72) -> some View {
        modifier(GlassCardModifier(radius: radius, tint: tint, tintOpacity: tintOpacity))
    }

    func glassPill(selected: Bool = false) -> some View {
        self
            .background(
                Capsule(style: .continuous)
                    .fill(selected ? Color.thAccent.opacity(0.18) : Color.white.opacity(0.07))
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(selected ? Color.thAccent.opacity(0.95) : Color.white.opacity(0.12), lineWidth: selected ? 1.2 : 0.7)
            )
    }
}

struct GlassCircleButton: View {
    let systemName: String
    var size: CGFloat = 44
    var tint: Color = .thText
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: size * 0.36, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: size, height: size)
                .background(.ultraThinMaterial, in: Circle())
                .background(Color.white.opacity(0.05), in: Circle())
                .overlay(Circle().strokeBorder(Color.white.opacity(0.16), lineWidth: 0.8))
                .shadow(color: .black.opacity(0.22), radius: 8, x: 0, y: 4)
        }
        .buttonStyle(.plain)
    }
}

struct BackCircleButton: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        GlassCircleButton(systemName: "chevron.left", size: 44, action: { dismiss() })
            .accessibilityLabel("返回")
    }
}

struct PrimaryAmberButton: View {
    let title: String
    var systemImage: String?
    var isLoading: Bool = false
    var isEnabled: Bool = true
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                if isLoading {
                    ProgressView().tint(Color(hex: 0x1C1307)).scaleEffect(0.85)
                } else if let systemImage {
                    Image(systemName: systemImage).font(.system(size: 15, weight: .bold))
                }
                Text(title).font(.system(size: 17, weight: .bold))
            }
            .foregroundStyle(Color(hex: 0x1D1408))
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .background(
                LinearGradient(
                    colors: [Color(hex: 0xF3B75A), Color(hex: 0xE2952F)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: RoundedRectangle(cornerRadius: 18, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.24), lineWidth: 0.8)
            )
            .shadow(color: Color.thAccentDeep.opacity(0.35), radius: 16, x: 0, y: 8)
            .opacity(isEnabled ? 1 : 0.45)
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled || isLoading)
    }
}

struct GlassActionButton: View {
    let title: String
    var systemImage: String?
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let systemImage {
                    Image(systemName: systemImage).font(.system(size: 14, weight: .semibold))
                }
                Text(title).font(.system(size: 15, weight: .semibold))
            }
            .foregroundStyle(Color.thText)
            .frame(maxWidth: .infinity)
            .frame(height: 46)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 0.8))
        }
        .buttonStyle(.plain)
    }
}

struct ScreenTitle: View {
    let title: String
    var subtitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.thDisplay(34))
                .foregroundStyle(Color.thText)
            if let subtitle {
                Text(subtitle)
                    .font(.thBody(14))
                    .foregroundStyle(Color.thSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct SectionCaption: View {
    let title: String
    var trailing: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Color.thSecondary)
            Spacer()
            if let trailing {
                Text(trailing)
                    .font(.thCaption(13))
                    .foregroundStyle(Color.thTertiary)
            }
        }
        .padding(.horizontal, 4)
    }
}

struct InfoBadge: View {
    let text: String
    var color: Color = .thAccent

    var body: some View {
        Text(text)
            .font(.system(size: 10.5, weight: .bold))
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(color.opacity(0.72), lineWidth: 0.7))
    }
}

struct SpinnerLabel: View {
    let text: String

    var body: some View {
        HStack(spacing: 10) {
            ProgressView().tint(Color.thAccent).scaleEffect(0.95)
            Text(text)
                .font(.thBody(15))
                .foregroundStyle(Color.thText.opacity(0.92))
        }
    }
}

struct ErrorNoticeCard: View {
    let title: String
    let message: String
    var detail: String?
    var primaryTitle: String = "重试"
    var primaryAction: (() -> Void)?
    var secondaryTitle: String?
    var secondaryAction: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 9) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(Color.thAccent)
                Text(title)
                    .font(.thHeadline(17))
                    .foregroundStyle(Color.thText)
            }
            Text(message)
                .font(.thBody(14))
                .foregroundStyle(Color.thSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if let detail, !detail.isEmpty {
                Text(detail)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Color.thTertiary)
                    .lineLimit(6)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.black.opacity(0.22), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            HStack(spacing: 10) {
                if let primaryAction {
                    Button(action: primaryAction) {
                        Text(primaryTitle)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Color(hex: 0x1D1408))
                            .padding(.horizontal, 18)
                            .frame(height: 42)
                            .background(Color.thAccent, in: Capsule(style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                if let secondaryTitle, let secondaryAction {
                    Button(action: secondaryAction) {
                        Text(secondaryTitle)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Color.thText)
                            .padding(.horizontal, 16)
                            .frame(height: 42)
                            .background(Color.white.opacity(0.08), in: Capsule(style: .continuous))
                            .overlay(Capsule(style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 0.8))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: 22)
    }
}

// MARK: - Launch poster

/// Full-screen random library poster shown while the app connects on launch.
struct LaunchPosterSplashView: View {
    let posterURL: String?
    let origin: String?
    var showsProgress: Bool = true

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color(hex: 0x0B0911)
                if ImageURL.resolve(posterURL, origin: origin) != nil {
                    #if os(tvOS)
                    TVLaunchSplashArtwork(posterURL: posterURL, origin: origin)
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .clipped()
                    #else
                    PosterImage(rawURL: posterURL)
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .clipped()
                    #endif
                }
                LinearGradient(
                    colors: [
                        Color.black.opacity(0.18),
                        Color.clear,
                        Color.black.opacity(0.34)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .allowsHitTesting(false)
                if showsProgress {
                    VStack {
                        Spacer()
                        ProgressView()
                            .tint(.white)
                            .scaleEffect(1.1)
                            .padding(.bottom, 42)
                    }
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .environment(\.posterOrigin, origin)
        }
        .background(Color(hex: 0x0B0911))
        .ignoresSafeArea()
    }
}

#if os(tvOS)
/// Landscape splash artwork for the TV screen: the sharp image keeps its whole frame, with a blurred
/// full-bleed copy of the same artwork behind it filling the widescreen canvas.
private struct TVLaunchSplashArtwork: View {
    let posterURL: String?
    let origin: String?
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Color(hex: 0x0B0911)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .blur(radius: 32)
                    .scaleEffect(1.06)
                    .opacity(0.74)
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: "\(posterURL ?? "")|\(origin ?? "")") {
            guard let url = ImageURL.resolve(posterURL, origin: origin),
                  let (data, _) = try? await URLSession.shared.data(from: url),
                  let loaded = UIImage(data: data), !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.35)) {
                image = loaded
            }
        }
    }
}
#endif
