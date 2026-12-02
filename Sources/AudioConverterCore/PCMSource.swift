import AVFoundation

/// Fonte de PCM lida em blocos: float32 não intercalado, `channelCount` canais.
protocol PCMSource: AnyObject {
    var sampleRate: Double { get }
    var channelCount: Int { get }
    /// Total estimado de quadros, só para a barra de progresso (0 se desconhecido).
    var estimatedFrames: Int64 { get }
    /// Próximo bloco, ou `nil` no fim. O buffer pode ser reaproveitado na chamada seguinte.
    func nextBuffer() throws -> AVAudioPCMBuffer?
}

/// Qualquer formato que o Core Audio lê: WAV, AIFF, MP3, M4A/AAC, FLAC, CAF, AMR e,
/// no macOS 26, também OGG (Vorbis, Opus, FLAC). Mantém a taxa de amostragem original.
final class AudioFileSource: PCMSource {
    private let file: AVAudioFile
    private let buffer: AVAudioPCMBuffer

    var sampleRate: Double { file.processingFormat.sampleRate }
    var channelCount: Int { Int(file.processingFormat.channelCount) }
    var estimatedFrames: Int64 { max(0, file.length) }

    init(url: URL) throws {
        file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
        guard file.processingFormat.channelCount > 0, file.processingFormat.sampleRate > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 1152 * 64)
        else { throw ConversionError.noAudio }
        self.buffer = buffer
    }

    func nextBuffer() throws -> AVAudioPCMBuffer? {
        // Lê até o decoder não devolver mais nada: em formatos comprimidos `length` é
        // uma estimativa, e parar nele poderia cortar o fim do áudio.
        do {
            try file.read(into: buffer, frameCount: buffer.frameCapacity)
        } catch {
            if file.framePosition >= file.length { return nil } // já no fim: não é falha
            throw error
        }
        return buffer.frameLength > 0 ? buffer : nil
    }
}
