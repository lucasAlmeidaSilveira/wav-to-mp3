import AudioConverterCore
import Foundation

/// Textos da interface (números no formato brasileiro: "4,8 MB", "44,1 kHz").
@MainActor
enum Format {
    private static let locale = Locale(identifier: "pt_BR")

    static func bitrateLabel(_ kbps: Int) -> String {
        let name = [320: "máxima", 256: "alta", 192: "ótima", 128: "padrão", 96: "leve"][kbps]
        return name.map { "\(kbps) kbps · \($0)" } ?? "\(kbps) kbps"
    }

    static func bytes(_ count: Int64) -> String {
        guard count > 0 else { return "" }
        return count.formatted(.byteCount(style: .file).locale(locale))
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    static func kilohertz(_ rate: Int) -> String {
        (Double(rate) / 1000).formatted(.number.precision(.fractionLength(0...2)).locale(locale)) + " kHz"
    }

    /// "3:21 · estéreo · 44,1 kHz · WAV 35 MB → MP3 4,8 MB (−86%)"
    static func summary(_ report: ConversionReport, item: ConversionItem) -> String {
        var parts = [duration(report.duration), report.channels > 1 ? "estéreo" : "mono", kilohertz(report.sampleRate)]
        var sizes = "MP3 \(bytes(report.outputSize))"
        if item.sourceSize > 0 {
            // Formatos já comprimidos (OPUS, AAC…) costumam ficar maiores em MP3.
            let change = (Double(report.outputSize) / Double(item.sourceSize) - 1) * 100
            let delta = change <= 0 ? "−\(Int((-change).rounded()))%" : "+\(Int(change.rounded()))%"
            let kind = item.sourceKind.isEmpty ? "" : item.sourceKind + " "
            sizes = "\(kind)\(bytes(item.sourceSize)) → \(sizes) (\(delta))"
        }
        parts.append(sizes)
        if item.savedToFallback { parts.append("salvo em Downloads") }
        return parts.joined(separator: " · ")
    }
}
