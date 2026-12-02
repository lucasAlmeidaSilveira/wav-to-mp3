import Foundation

// Leitores mínimos de contêiner para alimentar o OpusPacketSource.

private extension Array where Element == UInt8 {
    func u32be(_ p: Int) -> UInt32 { (UInt32(self[p]) << 24) | (UInt32(self[p + 1]) << 16) | (UInt32(self[p + 2]) << 8) | UInt32(self[p + 3]) }
    func u32le(_ p: Int) -> UInt32 { UInt32(self[p]) | (UInt32(self[p + 1]) << 8) | (UInt32(self[p + 2]) << 16) | (UInt32(self[p + 3]) << 24) }
    func i64le(_ p: Int) -> Int64 { Int64(bitPattern: UInt64(u32le(p)) | (UInt64(u32le(p + 4)) << 32)) }
}

// MARK: - Ogg

enum OggDemuxer {
    /// Pacotes do primeiro stream lógico de um arquivo Ogg e o último granule position válido.
    static func packets(_ b: [UInt8]) -> (packets: [[UInt8]], granule: Int64) {
        var packets: [[UInt8]] = []
        var partial: [UInt8] = []
        var serial: UInt32?
        var granule: Int64 = -1
        var p = 0
        while p + 27 <= b.count {
            guard b.u32be(p) == 0x4F67_6753 else { p += 1; continue } // "OggS" (ressincroniza se preciso)
            let segments = Int(b[p + 26])
            let pageSerial = b.u32le(p + 14)
            if serial == nil { serial = pageSerial }
            let mine = pageSerial == serial
            var q = p + 27 + segments
            guard q <= b.count else { break }
            for i in 0..<segments {
                let length = Int(b[p + 27 + i])
                guard q + length <= b.count else { break } // arquivo truncado: descarta o pacote incompleto
                if mine {
                    partial += b[q..<q + length]
                    if length < 255 { packets.append(partial); partial = [] } // segmento < 255 fecha o pacote
                }
                q += length
            }
            let pageGranule = b.i64le(p + 6)
            if mine && pageGranule >= 0 { granule = pageGranule }
            p = q
        }
        return (packets, granule)
    }

    static func openOpus(_ url: URL) throws -> PCMSource {
        let (packets, granule) = packets([UInt8](try Data(contentsOf: url)))
        guard packets.count > 2 else { throw ConversionError.noAudio }
        let head = try OpusHead(packets[0]) // [0] = OpusHead, [1] = OpusTags
        let exact = granule > Int64(head.preSkip) ? granule - Int64(head.preSkip) : nil
        return try OpusPacketSource(head: head, packets: Array(packets.dropFirst(2)), totalFrames: exact)
    }
}

// MARK: - WebM / Matroska

enum WebMDemuxer {
    private struct Track {
        var number = 0
        var type = 0
        var codec = ""
        var codecPrivate: [UInt8] = []
        var channels = 1
        var codecDelayNs: Int64 = 0
    }

    // IDs EBML que interessam (https://www.matroska.org/technical/elements.html).
    private static let segment: UInt32 = 0x1853_8067, cluster: UInt32 = 0x1F43_B675
    private static let tracks: UInt32 = 0x1654_AE6B, trackEntry: UInt32 = 0xAE, audio: UInt32 = 0xE1
    private static let blockGroup: UInt32 = 0xA0, block: UInt32 = 0xA1, simpleBlock: UInt32 = 0xA3
    private static let trackNumber: UInt32 = 0xD7, trackType: UInt32 = 0x83, codecID: UInt32 = 0x86
    private static let codecPrivate: UInt32 = 0x63A2, codecDelay: UInt32 = 0x56AA, channels: UInt32 = 0x9F
    /// Elementos "mestre" em que entramos. Não precisamos saber onde terminam, então
    /// o tamanho "desconhecido" que o MediaRecorder do navegador usa não atrapalha.
    private static let descend: Set<UInt32> = [segment, cluster, tracks, trackEntry, audio, blockGroup]

    static func openOpus(_ url: URL) throws -> PCMSource {
        let (track, packets) = try demux([UInt8](try Data(contentsOf: url)))
        guard track.codec == "A_OPUS" else {
            let name = track.codec.hasPrefix("A_") ? String(track.codec.dropFirst(2)) : track.codec
            throw ConversionError.unsupportedCodec("WebM com áudio \(name) não é suportado (só OPUS)")
        }
        let head = (try? OpusHead(track.codecPrivate))
            ?? OpusHead(channels: track.channels, preSkip: Int(track.codecDelayNs * 48000 / 1_000_000_000))
        return try OpusPacketSource(head: head, packets: packets, totalFrames: nil)
    }

    /// Primeira trilha de áudio e os pacotes dela, em ordem.
    private static func demux(_ b: [UInt8]) throws -> (Track, [[UInt8]]) {
        var trackList: [Track] = []
        var packets: [[UInt8]] = []
        var p = 0

        while p < b.count {
            guard let id = readID(b, &p), let size = readSize(b, &p) else { break }
            if descend.contains(id) || size == nil {
                if id == trackEntry { trackList.append(Track()) }
                continue // entra no elemento: os filhos vêm logo em seguida
            }
            let length = Int(size!)
            guard length >= 0, p + length <= b.count else { break } // truncado
            let body = b[p..<p + length]
            p += length

            switch id {
            case trackNumber, trackType, channels, codecDelay:
                guard !trackList.isEmpty else { break }
                let value = body.reduce(Int64(0)) { ($0 << 8) | Int64($1) }
                switch id {
                case trackNumber: trackList[trackList.count - 1].number = Int(value)
                case trackType: trackList[trackList.count - 1].type = Int(value)
                case channels: trackList[trackList.count - 1].channels = Int(value)
                default: trackList[trackList.count - 1].codecDelayNs = value
                }
            case codecID:
                if !trackList.isEmpty { trackList[trackList.count - 1].codec = String(decoding: body.filter { $0 != 0 }, as: UTF8.self) }
            case codecPrivate:
                if !trackList.isEmpty { trackList[trackList.count - 1].codecPrivate = Array(body) }
            case simpleBlock, block:
                // As trilhas vêm antes dos clusters: guarda só os blocos da trilha de áudio.
                var q = 0
                guard let audio = trackList.first(where: { $0.type == 2 }),
                      let number = readSize(Array(body.prefix(8)), &q), number == Int64(audio.number),
                      let frames = parseBlock(Array(body)) else { break }
                packets += frames
            default:
                break
            }
        }

        guard let track = trackList.first(where: { $0.type == 2 }) else { throw ConversionError.noAudio }
        guard !packets.isEmpty else { throw ConversionError.noAudio }
        return (track, packets)
    }

    /// Quadros de um bloco Matroska (nº da trilha, timecode, flags e um ou mais quadros, com "lacing").
    private static func parseBlock(_ b: [UInt8]) -> [[UInt8]]? {
        var p = 0
        guard let trackSize = readSize(b, &p), trackSize != nil, p + 3 <= b.count else { return nil }
        let flags = b[p + 2]
        p += 3
        let lacing = (flags >> 1) & 3
        if lacing == 0 { return [Array(b[p...])] }

        guard p < b.count else { return nil }
        let count = Int(b[p]) + 1
        p += 1
        var sizes: [Int] = []
        switch lacing {
        case 1: // Xiph
            for _ in 0..<count - 1 {
                var size = 0
                while p < b.count { let v = Int(b[p]); p += 1; size += v; if v < 255 { break } }
                sizes.append(size)
            }
        case 3: // EBML: 1º tamanho absoluto, os demais como diferença com sinal
            guard let firstSize = readSize(b, &p), let first = firstSize else { return nil }
            sizes.append(Int(first))
            for _ in 0..<max(0, count - 2) {
                let start = p
                guard let rawSize = readSize(b, &p), let raw = rawSize else { return nil }
                let bias = (Int64(1) << (7 * (p - start) - 1)) - 1
                sizes.append(sizes.last! + Int(raw - bias))
            }
        default: // 2 = tamanho fixo
            let each = (b.count - p) / count
            sizes = Array(repeating: each, count: count - 1)
        }
        let last = b.count - p - sizes.reduce(0, +)
        guard last >= 0, sizes.allSatisfy({ $0 >= 0 }) else { return nil }
        sizes.append(last)
        var frames: [[UInt8]] = []
        for size in sizes {
            frames.append(Array(b[p..<p + size]))
            p += size
        }
        return frames
    }

    /// ID EBML: inteiro de tamanho variável que mantém o bit marcador.
    private static func readID(_ b: [UInt8], _ p: inout Int) -> UInt32? {
        guard p < b.count, b[p] != 0 else { return nil }
        let length = b[p].leadingZeroBitCount + 1
        guard length <= 4, p + length <= b.count else { return nil }
        var value: UInt32 = 0
        for i in 0..<length { value = (value << 8) | UInt32(b[p + i]) }
        p += length
        return value
    }

    /// Tamanho EBML (sem o bit marcador). `.some(nil)` = tamanho desconhecido; `nil` = erro.
    private static func readSize(_ b: [UInt8], _ p: inout Int) -> Int64?? {
        guard p < b.count, b[p] != 0 else { return nil }
        let length = b[p].leadingZeroBitCount + 1
        guard p + length <= b.count else { return nil }
        var value = Int64(b[p]) & ((1 << (8 - length)) - 1)
        var allOnes = value == (1 << (8 - length)) - 1
        for i in 1..<length {
            value = (value << 8) | Int64(b[p + i])
            allOnes = allOnes && b[p + i] == 0xFF
        }
        p += length
        return .some(allOnes ? nil : value)
    }
}
