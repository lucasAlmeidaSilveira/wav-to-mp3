import AVFoundation

/// Cabeçalho "OpusHead" (RFC 7845 §5.1): vem no 1º pacote do Ogg e no CodecPrivate do WebM.
struct OpusHead {
    let channels: Int
    /// Amostras (a 48 kHz) que o decoder produz antes do áudio de verdade e devem ser descartadas.
    let preSkip: Int
    let mappingFamily: Int

    init(_ b: [UInt8]) throws {
        guard b.count >= 19, b.starts(with: Array("OpusHead".utf8)) else {
            throw ConversionError.unsupportedCodec("cabeçalho OPUS inválido")
        }
        channels = Int(b[9])
        preSkip = Int(b[10]) | (Int(b[11]) << 8)
        mappingFamily = Int(b[18])
    }

    init(channels: Int, preSkip: Int) {
        self.channels = channels
        self.preSkip = preSkip
        self.mappingFamily = 0
    }

    /// Duração de um pacote Opus em amostras a 48 kHz, lida do byte TOC (RFC 6716 §3.1).
    static func samples(in packet: [UInt8]) -> Int {
        guard let toc = packet.first else { return 0 }
        let config = Int(toc >> 3), code = Int(toc & 3)
        let frame = config < 12 ? [480, 960, 1920, 2880][config & 3]
            : config < 16 ? [480, 960][config & 1]
            : [120, 240, 480, 960][config & 3]
        let count = code == 0 ? 1 : code == 3 ? (packet.count > 1 ? Int(packet[1] & 0x3F) : 0) : 2
        return frame * count
    }
}

/// Decodifica pacotes Opus já separados do contêiner (Ogg ou WebM) com o decoder Opus do
/// Core Audio. Equivale ao "plano B" com WebCodecs da versão web: cobre o WebM, que o
/// Core Audio não abre, e o .opus em versões do macOS que não leem Ogg.
// @unchecked: o bloco de entrada do AVAudioConverter é chamado de forma síncrona, dentro de
// convert(to:error:withInputFrom:), na mesma thread; nada é compartilhado entre threads.
final class OpusPacketSource: PCMSource, @unchecked Sendable {
    /// O decoder Opus do Core Audio já engole as primeiras 120 amostras (2,5 ms, o atraso do
    /// decoder). Medido com um clique numa posição conhecida: ver o teste "alinhamento".
    static let decoderDelay = 120

    let sampleRate: Double = 48000
    let channelCount: Int
    let estimatedFrames: Int64

    private let packets: [[UInt8]]
    private var nextPacket = 0
    private let inputFormat: AVAudioFormat
    private let converter: AVAudioConverter
    private let output: AVAudioPCMBuffer
    private var framesToSkip: Int
    private var framesLeft: Int64

    /// - Parameter totalFrames: duração exata, se o contêiner informar (granule do Ogg);
    ///   corta o enchimento do último pacote.
    init(head: OpusHead, packets: [[UInt8]], totalFrames: Int64?) throws {
        guard head.mappingFamily == 0, (1...2).contains(head.channels) else {
            throw ConversionError.unsupportedCodec("OPUS com mais de 2 canais não é suportado")
        }
        let packets = packets.filter { !$0.isEmpty }
        guard let first = packets.first else { throw ConversionError.noAudio }

        var description = AudioStreamBasicDescription(
            mSampleRate: 48000, mFormatID: kAudioFormatOpus, mFormatFlags: 0, mBytesPerPacket: 0,
            mFramesPerPacket: UInt32(OpusHead.samples(in: first)), mBytesPerFrame: 0,
            mChannelsPerFrame: UInt32(head.channels), mBitsPerChannel: 0, mReserved: 0)
        guard let inputFormat = AVAudioFormat(streamDescription: &description),
              let outputFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48000,
                                               channels: AVAudioChannelCount(head.channels), interleaved: false),
              let converter = AVAudioConverter(from: inputFormat, to: outputFormat),
              let output = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: 48000)
        else { throw ConversionError.unsupportedCodec("este Mac não tem decoder OPUS") }

        let decodable = Int64(packets.reduce(0) { $0 + OpusHead.samples(in: $1) } - head.preSkip)
        self.packets = packets
        self.inputFormat = inputFormat
        self.converter = converter
        self.output = output
        self.channelCount = head.channels
        self.framesToSkip = max(0, head.preSkip - Self.decoderDelay)
        self.framesLeft = max(0, min(totalFrames ?? decodable, decodable))
        self.estimatedFrames = framesLeft
        guard framesLeft > 0 else { throw ConversionError.noAudio }
    }

    func nextBuffer() throws -> AVAudioPCMBuffer? {
        while framesLeft > 0 {
            output.frameLength = 0
            var error: NSError?
            let status = converter.convert(to: output, error: &error) { [self] _, inputStatus in
                guard nextPacket < packets.count else {
                    inputStatus.pointee = .endOfStream
                    return nil
                }
                let packet = packets[nextPacket]
                nextPacket += 1
                let buffer = AVAudioCompressedBuffer(format: inputFormat, packetCapacity: 1, maximumPacketSize: packet.count)
                packet.withUnsafeBytes { buffer.data.copyMemory(from: $0.baseAddress!, byteCount: packet.count) }
                buffer.packetDescriptions?.pointee = AudioStreamPacketDescription(
                    mStartOffset: 0, mVariableFramesInPacket: 0, mDataByteSize: UInt32(packet.count))
                buffer.packetCount = 1
                buffer.byteLength = UInt32(packet.count)
                inputStatus.pointee = .haveData
                return buffer
            }
            if status == .error { throw error ?? ConversionError.unsupportedCodec("falha ao decodificar OPUS") }

            var frames = Int(output.frameLength)
            if frames == 0 { return nil }

            if framesToSkip > 0 { // descarta o pre-skip do começo
                let n = min(framesToSkip, frames)
                for ch in 0..<channelCount {
                    let data = output.floatChannelData![ch]
                    memmove(data, data + n, (frames - n) * MemoryLayout<Float>.size)
                }
                frames -= n
                framesToSkip -= n
            }
            frames = Int(min(Int64(frames), framesLeft))
            framesLeft -= Int64(frames)
            output.frameLength = AVAudioFrameCount(frames)
            if frames > 0 { return output }
            if status == .endOfStream { return nil }
        }
        return nil
    }
}
