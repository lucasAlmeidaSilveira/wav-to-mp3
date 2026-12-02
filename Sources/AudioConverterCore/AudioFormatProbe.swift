import Foundation

/// Formato do arquivo, identificado pelos "magic bytes" do cabeçalho (não pela extensão).
public enum AudioContainer: String, Sendable {
    case wav, aiff, flac, opus, ogg, webm, m4a, caf, amr, wma, aac, mp3

    /// Lê o começo do arquivo e identifica o contêiner. `nil` se não reconhecer.
    static func probe(_ url: URL) -> AudioContainer? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard var head = try? handle.read(upToCount: 4096), head.count >= 12 else { return nil }

        // Tag ID3v2 (comum em MP3, às vezes em FLAC/AAC): pula e lê o que vem depois.
        if head.starts(with: Array("ID3".utf8)) {
            let b = [UInt8](head.prefix(10))
            let tagSize = (Int(b[6]) << 21) | (Int(b[7]) << 14) | (Int(b[8]) << 7) | Int(b[9])
            let skip = UInt64(10 + tagSize + (b[5] & 0x10 != 0 ? 10 : 0))
            guard (try? handle.seek(toOffset: skip)) != nil,
                  let after = try? handle.read(upToCount: 4096), after.count >= 12 else { return nil }
            head = after
        }
        return probe(bytes: [UInt8](head))
    }

    static func probe(bytes b: [UInt8]) -> AudioContainer? {
        func ascii(_ offset: Int, _ length: Int) -> String {
            guard offset >= 0, offset + length <= b.count else { return "" }
            return String(decoding: b[offset..<offset + length], as: UTF8.self)
        }
        let id = ascii(0, 4)

        if id == "RIFF" && ascii(8, 4) == "WAVE" { return .wav }
        if id == "RF64" || id == "BW64" { return .wav }
        if id == "FORM" && (ascii(8, 4) == "AIFF" || ascii(8, 4) == "AIFC") { return .aiff }
        if id == "fLaC" { return .flac }
        if id == "OggS" {
            guard b.count > 27 else { return .ogg }
            let first = 27 + Int(b[26]) // início do primeiro pacote
            if ascii(first, 8) == "OpusHead" { return .opus }
            return .ogg
        }
        if b.starts(with: [0x1A, 0x45, 0xDF, 0xA3]) { return .webm } // EBML (WebM/Matroska)
        if ascii(4, 4) == "ftyp" { return .m4a }
        if id == "caff" { return .caf }
        if id == "#!AM" { return .amr }
        if b.starts(with: [0x30, 0x26, 0xB2, 0x75]) { return .wma } // ASF
        if b[0] == 0xFF && (b[1] & 0xF6) == 0xF0 { return .aac } // ADTS
        if b[0] == 0xFF && (b[1] & 0xE0) == 0xE0 { return .mp3 } // frame MPEG de áudio
        return nil
    }
}

/// Erros com mensagem pronta para mostrar ao usuário.
public enum ConversionError: LocalizedError, Equatable {
    case unreadable(extension: String)
    case unrecognized
    case wma
    case unsupportedCodec(String)
    case noAudio
    case encoderFailed
    case unsupportedEncoderSettings(sampleRate: Int, bitrate: Int)

    public var errorDescription: String? {
        switch self {
        case .unreadable(let ext):
            return ext.isEmpty ? "o macOS não conseguiu ler este arquivo" : "o macOS não conseguiu ler este \(ext)"
        case .unrecognized: return "arquivo inválido ou formato de áudio não reconhecido"
        case .wma: return "WMA (Windows Media) não é suportado pelo macOS"
        case .unsupportedCodec(let what): return what
        case .noAudio: return "o arquivo não tem áudio"
        case .encoderFailed: return "falha no encoder MP3"
        case .unsupportedEncoderSettings(let rate, let kbps):
            return "o MP3 não aceita \(kbps) kbps a \(Double(rate) / 1000) kHz"
        }
    }
}
