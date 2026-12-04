import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins

/// Pochette réduite et floutée une fois pour toutes, pour les fonds « couleur de l'album » :
/// une image toute prête coûte bien moins qu'un flou recalculé à chaque image affichée.
///
/// L'exposition est réglée ici, une fois par pochette, pour que le texte blanc et le rouge restent
/// lisibles : une pochette blanche est assombrie, une pochette très sombre légèrement relevée
/// pour garder sa couleur. Les couleurs sont un peu ravivées, comme dans Musique.
enum ArtworkBackdrop {
    private static let ciContext = CIContext()
    /// Luminance linéaire visée pour la zone la plus claire du fond : sous le rouge, le contraste reste ≥ 3:1.
    private static let targetPeak: Float = 0.045

    static func make(from image: NSImage) -> NSImage? {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let source = CIImage(cgImage: cg)
        let scale = 64 / max(source.extent.width, source.extent.height, 1)
        let small = source.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let blurred = small.clampedToExtent().applyingGaussianBlur(sigma: 6).cropped(to: small.extent)

        let vivid = CIFilter.colorControls()
        vivid.inputImage = blurred
        vivid.saturation = 1.35
        guard let saturated = vivid.outputImage else { return nil }

        let exposure = CIFilter.exposureAdjust()
        exposure.inputImage = saturated
        exposure.ev = ev(for: saturated)
        guard let output = exposure.outputImage,
              let out = ciContext.createCGImage(output, from: small.extent) else { return nil }
        return NSImage(cgImage: out, size: NSSize(width: out.width, height: out.height))
    }

    /// Correction d'exposition (en IL) qui ramène la zone la plus claire à la luminance visée.
    private static func ev(for image: CIImage) -> Float {
        let peak = CIFilter.areaMaximum()
        peak.inputImage = image
        peak.extent = image.extent
        guard let pixel = peak.outputImage else { return 0 }
        var rgba = [Float](repeating: 0, count: 4)
        // Sans espace colorimétrique : valeurs linéaires (espace de travail de Core Image).
        ciContext.render(pixel, toBitmap: &rgba, rowBytes: 16,
                         bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBAf, colorSpace: nil)
        let luminance = 0.2126 * rgba[0] + 0.7152 * rgba[1] + 0.0722 * rgba[2]
        guard luminance > 0.0005 else { return 0 }
        return min(max(log2(targetPeak / luminance), -5), 1.2)
    }
}
