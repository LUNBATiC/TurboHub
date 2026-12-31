import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit

/// Renders QR codes locally on the Apple TV: pairing links and cloud-drive login images.
enum TVQRCodeRenderer {
    static func image(from string: String, side: CGFloat = 900) -> UIImage? {
        guard !string.isEmpty else { return nil }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let extent = output.extent
        let scale = max(1, side / max(extent.width, extent.height))
        let scaled = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let context = CIContext(options: [.useSoftwareRenderer: false])
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }

    static func image(fromDataURL raw: String?) -> UIImage? {
        guard let raw, !raw.isEmpty else { return nil }
        let base64: String
        if let comma = raw.firstIndex(of: ",") {
            base64 = String(raw[raw.index(after: comma)...])
        } else {
            base64 = raw
        }
        guard let data = Data(base64Encoded: base64, options: [.ignoreUnknownCharacters]) else { return nil }
        return UIImage(data: data)
    }
}

struct TVQRCodeView: View {
    let image: UIImage?
    var side: CGFloat = 320

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Color.white)
            if let image {
                Image(uiImage: image)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .padding(side * 0.055)
            } else {
                Image(systemName: "qrcode")
                    .font(.system(size: side * 0.46, weight: .regular))
                    .foregroundStyle(Color.black.opacity(0.8))
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: .black.opacity(0.35), radius: 24, x: 0, y: 12)
    }
}

struct TVQRCodeStringView: View {
    let string: String
    var side: CGFloat = 320

    var body: some View {
        TVQRCodeView(image: TVQRCodeRenderer.image(from: string, side: max(600, side * 2)), side: side)
    }
}
