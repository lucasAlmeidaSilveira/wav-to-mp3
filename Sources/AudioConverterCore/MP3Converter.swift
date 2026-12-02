import AVFoundation

/// O que saiu de uma conversão, para mostrar na lista.
public struct ConversionReport: Sendable, Equatable {
    public let duration: TimeInterval
    public let channels: Int      // no MP3: 1 ou 2
    public let sampleRate: Int    // do MP3
    public let bitrate: Int       // kbps realmente usados
    public let outputSize: Int64
}

public enum MP3Converter {
    public static let bitrates = [320, 256, 192, 128, 96]

    /// Extensões que o app oferece no seletor de arquivos e aceita ao soltar pastas.
    public static let inputExtensions: Set<String> = [
        "wav", "wave", "bwf", "mp3", "m4a", "m4b", "mp4", "aac", "adts", "ogg", "oga", "opus", "flac",
        "webm", "weba", "aif", "aiff", "aifc", "caf", "amr", "3gp", "3gpp", "ac3", "au", "snd",
    ]

    /// Converte um arquivo de áudio em MP3 CBR. Síncrono e pesado: chame fora da main thread.
    /// Respeita o cancelamento da Task atual. Grava num arquivo temporário oculto ao lado do
    /// destino e só o renomeia no fim, então nunca fica MP3 pela metade.
    ///
    /// - Parameters:
    ///   - output: destino final. Não pode existir.
    ///   - progress: fração de 0 a 1, chamada a cada bloco (~1,5 s de áudio).
    public static func convert(
        input: URL, output: URL, bitrate: Int,
        progress: (Double) -> Void = { _ in }
    ) throws -> ConversionReport {
        let source = try openSource(input)
        let channels = min(source.channelCount, 2)
        let encoder = try MP3Encoder(channels: channels, sampleRate: Int(source.sampleRate.rounded()), bitrate: bitrate)

        let temp = output.deletingLastPathComponent()
            .appendingPathComponent(".\(output.deletingPathExtension().lastPathComponent).\(UUID().uuidString.prefix(8)).part")
        guard FileManager.default.createFile(atPath: temp.path, contents: nil) else {
            throw CocoaError(.fileWriteNoPermission, userInfo: [NSFilePathErrorKey: output.deletingLastPathComponent().path])
        }
        var finished = false
        defer { if !finished { try? FileManager.default.removeItem(at: temp) } }

        let handle = try FileHandle(forWritingTo: temp)
        defer { try? handle.close() }

        var framesRead: Int64 = 0
        while let buffer = try source.nextBuffer() {
            try Task.checkCancellation()
            let left = buffer.floatChannelData![0]
            let right = channels > 1 ? buffer.floatChannelData![1] : left // >2 canais: usa os 2 primeiros
            try handle.write(contentsOf: encoder.encode(left: left, right: right, frames: Int(buffer.frameLength)))
            framesRead += Int64(buffer.frameLength)
            if source.estimatedFrames > 0 {
                progress(min(1, Double(framesRead) / Double(source.estimatedFrames)))
            }
        }
        guard framesRead > 0 else { throw ConversionError.noAudio }
        try Task.checkCancellation()

        try handle.write(contentsOf: encoder.flush())
        if let tag = encoder.lameTagFrame() { // reescreve o 1º quadro com a duração exata
            try handle.seek(toOffset: 0)
            try handle.write(contentsOf: tag)
        }
        let size = Int64(try handle.seekToEnd())
        try handle.close()

        try FileManager.default.moveItem(at: temp, to: output)
        finished = true
        progress(1)

        return ConversionReport(
            duration: Double(framesRead) / source.sampleRate,
            channels: channels,
            sampleRate: encoder.outputSampleRate,
            bitrate: encoder.bitrate,
            outputSize: size)
    }

    /// Core Audio primeiro; leitores próprios quando ele não dá conta.
    static func openSource(_ url: URL) throws -> PCMSource {
        let container = AudioContainer.probe(url)
        do {
            return try AudioFileSource(url: url)
        } catch {
            switch container {
            case .webm: return try WebMDemuxer.openOpus(url) // o Core Audio não abre WebM
            case .opus: return try OggDemuxer.openOpus(url)  // macOS sem suporte a Ogg
            case .wma: throw ConversionError.wma
            case nil: throw ConversionError.unrecognized
            case .some(let kind): throw ConversionError.unreadable(extension: kind.rawValue.uppercased())
            }
        }
    }
}
