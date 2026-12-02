import AVFoundation
import Foundation
import Testing
@testable import AudioConverterCore

/// Pasta temporária própria de cada teste.
private func makeTempDir() throws -> URL {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("AudioParaMP3Tests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

private func fixture(_ name: String) throws -> URL {
    try #require(Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures"))
}

/// Grava um WAV PCM 16 bits com senoides (440 Hz à esquerda, 660 Hz à direita).
private func writeSineWAV(_ url: URL, sampleRate: Double, channels: Int, seconds: Double) throws {
    let settings: [String: Any] = [
        AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: sampleRate, AVNumberOfChannelsKey: channels,
        AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
    ]
    let file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
    let frames = AVAudioFrameCount(sampleRate * seconds)
    let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frames))
    buffer.frameLength = frames
    for ch in 0..<channels {
        let freq = ch == 0 ? 440.0 : 660.0
        for i in 0..<Int(frames) { buffer.floatChannelData![ch][i] = Float(0.4 * sin(2 * .pi * freq * Double(i) / sampleRate)) }
    }
    try file.write(from: buffer)
}

/// Converte um WAV com o `afconvert` do macOS (gera os outros formatos de entrada).
private func afconvert(_ input: URL, to output: URL, file: String, data: String) throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/afconvert")
    process.arguments = ["-f", file, "-d", data, input.path, output.path]
    try process.run()
    process.waitUntilExit()
    #expect(process.terminationStatus == 0, "afconvert falhou para \(output.lastPathComponent)")
}

/// Abre o MP3 gerado com o Core Audio para conferir o resultado.
private func inspectMP3(_ url: URL) throws -> (rate: Double, channels: Int, seconds: Double) {
    let file = try AVAudioFile(forReading: url)
    #expect(AudioContainer.probe(url) == .mp3)
    return (file.fileFormat.sampleRate, Int(file.fileFormat.channelCount), Double(file.length) / file.fileFormat.sampleRate)
}

@Suite("Conversão")
struct ConversionTests {
    @Test("WAV estéreo 44,1 kHz → MP3 mantém taxa, canais e duração")
    func wavStereo() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let wav = dir.appendingPathComponent("tom.wav"), mp3 = dir.appendingPathComponent("tom.mp3")
        try writeSineWAV(wav, sampleRate: 44100, channels: 2, seconds: 2)

        var steps: [Double] = []
        let report = try MP3Converter.convert(input: wav, output: mp3, bitrate: 192) { steps.append($0) }

        #expect(report.sampleRate == 44100 && report.channels == 2 && report.bitrate == 192)
        #expect(abs(report.duration - 2) < 0.001)
        #expect(steps.last == 1 && steps == steps.sorted(), "progresso deve crescer até 1")
        let out = try inspectMP3(mp3)
        #expect(out.rate == 44100 && out.channels == 2)
        #expect(abs(out.seconds - 2) < 0.03, "duração do MP3: \(out.seconds)")
        // CBR 192 kbps × 2 s ≈ 48 KB
        #expect((44_000...54_000).contains(report.outputSize), "tamanho: \(report.outputSize)")
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.hasSuffix(".part") }
        #expect(leftovers.isEmpty, "não pode sobrar arquivo temporário")
    }

    @Test("Formatos do Core Audio", arguments: [
        ("aiff", "AIFF", "BEI16"), ("flac", "flac", "flac"), ("m4a", "m4af", "aac"), ("caf", "caff", "alac"),
    ])
    func coreAudioFormats(ext: String, fileType: String, dataFormat: String) throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let wav = dir.appendingPathComponent("tom.wav")
        try writeSineWAV(wav, sampleRate: 44100, channels: 2, seconds: 1.5)
        let input = dir.appendingPathComponent("tom.\(ext)")
        try afconvert(wav, to: input, file: fileType, data: dataFormat)

        let mp3 = dir.appendingPathComponent("saida.mp3")
        let report = try MP3Converter.convert(input: input, output: mp3, bitrate: 128)
        #expect(report.sampleRate == 44100 && report.channels == 2)
        #expect(abs(report.duration - 1.5) < 0.06, "\(ext): \(report.duration) s")
        #expect(abs(try inspectMP3(mp3).seconds - 1.5) < 0.08)
    }

    @Test("Mono 22,05 kHz continua mono 22,05 kHz")
    func mono22k() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let wav = dir.appendingPathComponent("voz.wav"), mp3 = dir.appendingPathComponent("voz.mp3")
        try writeSineWAV(wav, sampleRate: 22050, channels: 1, seconds: 1)
        let report = try MP3Converter.convert(input: wav, output: mp3, bitrate: 96)
        #expect(report.sampleRate == 22050 && report.channels == 1 && report.bitrate == 96)
        let out = try inspectMP3(mp3)
        #expect(out.rate == 22050 && out.channels == 1)
    }

    @Test("96 kHz não existe em MP3: reamostra para 44,1 kHz")
    func resample96k() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let wav = dir.appendingPathComponent("hires.wav"), mp3 = dir.appendingPathComponent("hires.mp3")
        try writeSineWAV(wav, sampleRate: 96000, channels: 2, seconds: 1)
        let report = try MP3Converter.convert(input: wav, output: mp3, bitrate: 320)
        #expect(report.sampleRate == 44100)
        let out = try inspectMP3(mp3)
        #expect(out.rate == 44100 && abs(out.seconds - 1) < 0.03)
    }

    @Test("Bitrate acima do limite do MPEG-2 (taxas baixas) é ajustado, não falha")
    func lowRateHighBitrate() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let wav = dir.appendingPathComponent("tel.wav"), mp3 = dir.appendingPathComponent("tel.mp3")
        try writeSineWAV(wav, sampleRate: 8000, channels: 1, seconds: 1)
        let report = try MP3Converter.convert(input: wav, output: mp3, bitrate: 320)
        #expect(report.sampleRate == 8000)
        #expect(report.bitrate <= 160, "bitrate usado: \(report.bitrate)")
        #expect(try inspectMP3(mp3).rate == 8000)
    }

    @Test("WebM (gravação do Chrome): Core Audio não abre, entra o leitor próprio")
    func webm() throws {
        let input = try fixture("stereo.webm")
        #expect(AudioContainer.probe(input) == .webm)
        #expect(throws: (any Error).self) { try AudioFileSource(url: input) }

        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let mp3 = dir.appendingPathComponent("gravacao.mp3")
        let report = try MP3Converter.convert(input: input, output: mp3, bitrate: 128)
        #expect(report.sampleRate == 48000 && report.channels == 2)
        #expect(abs(report.duration - 1.86) < 0.05, "duração: \(report.duration)")
        let out = try inspectMP3(mp3)
        #expect(out.rate == 48000 && out.channels == 2)
    }

    @Test("OPUS do WhatsApp (Ogg): leitor próprio dá o mesmo resultado do Core Audio")
    func oggOpusFallbackMatchesCoreAudio() throws {
        let input = try fixture("voice.opus")
        #expect(AudioContainer.probe(input) == .opus)

        func readAll(_ source: PCMSource) throws -> [Float] {
            var samples: [Float] = []
            while let buffer = try source.nextBuffer() {
                samples += UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength))
            }
            return samples
        }
        let native = try readAll(AudioFileSource(url: input))
        let ours = try readAll(OggDemuxer.openOpus(input))

        // 118080 amostras − 312 de pre-skip − 240 de enchimento (granule) = 117528
        #expect(native.count == 117_528)
        #expect(ours.count == native.count)
        let maxDiff = zip(native, ours).map { abs($0 - $1) }.max() ?? 1
        #expect(maxDiff < 0.01, "diferença máxima entre os decoders: \(maxDiff)")

        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let report = try MP3Converter.convert(input: input, output: dir.appendingPathComponent("voz.mp3"), bitrate: 96)
        #expect(report.channels == 1 && report.sampleRate == 48000)
    }

    @Test("Alinhamento do decoder OPUS próprio: clique na amostra 24000 continua na 24000")
    func opusAlignment() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        // WAV mono 48 kHz, silêncio com um clique de 1 ms começando na amostra 24000.
        let wav = dir.appendingPathComponent("clique.wav")
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 1,
                                       AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false]
        do {
            let file = try AVAudioFile(forWriting: wav, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
            let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 96000))
            buffer.frameLength = 96000
            for i in 0..<96000 { buffer.floatChannelData![0][i] = (24000..<24048).contains(i) ? 0.6 : 0 }
            try file.write(from: buffer)
        }
        // O encoder Opus da Apple grava o priming exato no CAF: é a referência.
        let caf = dir.appendingPathComponent("clique.caf")
        try afconvert(wav, to: caf, file: "caff", data: "opus")

        var fileID: AudioFileID?
        try #require(AudioFileOpenURL(caf as CFURL, .readPermission, 0, &fileID) == noErr)
        defer { AudioFileClose(fileID!) }
        var packetCount: UInt64 = 0, size = UInt32(MemoryLayout<UInt64>.size)
        AudioFileGetProperty(fileID!, kAudioFilePropertyAudioDataPacketCount, &size, &packetCount)
        var table = AudioFilePacketTableInfo()
        size = UInt32(MemoryLayout<AudioFilePacketTableInfo>.size)
        AudioFileGetProperty(fileID!, kAudioFilePropertyPacketTableInfo, &size, &table)
        let packets: [[UInt8]] = (0..<Int64(packetCount)).map { index in
            var bytes = UInt32(4096), count = UInt32(1)
            var description = AudioStreamPacketDescription()
            var data = [UInt8](repeating: 0, count: 4096)
            AudioFileReadPacketData(fileID!, false, &bytes, &description, index, &count, &data)
            return Array(data[0..<Int(description.mDataByteSize)])
        }

        let source = try OpusPacketSource(head: OpusHead(channels: 1, preSkip: Int(table.mPrimingFrames)),
                                          packets: packets, totalFrames: table.mNumberValidFrames)
        var samples: [Float] = []
        while let buffer = try source.nextBuffer() {
            samples += UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength))
        }
        let onset = try #require(samples.firstIndex { abs($0) > 0.2 })
        #expect(abs(onset - 24000) <= 2, "clique na amostra \(onset)")
        #expect(samples.count == 96000)
    }
}

@Suite("Erros e cancelamento")
struct ErrorTests {
    @Test("Arquivo que não é áudio")
    func notAudio() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let fake = dir.appendingPathComponent("nota.mp3")
        try Data("isto não é um mp3, só texto qualquer".utf8).write(to: fake)
        #expect(throws: ConversionError.unrecognized) {
            try MP3Converter.convert(input: fake, output: dir.appendingPathComponent("x.mp3"), bitrate: 128)
        }
        #expect(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("x.mp3").path))
    }

    @Test("WMA tem mensagem própria")
    func wma() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let fake = dir.appendingPathComponent("musica.wma")
        try Data([0x30, 0x26, 0xB2, 0x75, 0x8E, 0x66, 0xCF, 0x11, 0xA6, 0xD9, 0x00, 0xAA, 0x00, 0x62, 0xCE, 0x6C] + [UInt8](repeating: 0, count: 64)).write(to: fake)
        #expect(throws: ConversionError.wma) {
            try MP3Converter.convert(input: fake, output: dir.appendingPathComponent("x.mp3"), bitrate: 128)
        }
    }

    @Test("Cancelar interrompe e não deixa arquivo para trás")
    func cancellation() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let wav = dir.appendingPathComponent("longo.wav"), mp3 = dir.appendingPathComponent("longo.mp3")
        try writeSineWAV(wav, sampleRate: 44100, channels: 2, seconds: 60)

        let task = Task.detached {
            try MP3Converter.convert(input: wav, output: mp3, bitrate: 320) { fraction in
                if fraction > 0.1 { withUnsafeCurrentTask { $0?.cancel() } }
            }
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        let files = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        #expect(files == ["longo.wav"], "sobrou: \(files)")
    }
}

@Suite("Identificação do formato")
struct ProbeTests {
    @Test("Magic bytes")
    func magicBytes() {
        func bytes(_ s: String, pad: Int = 32) -> [UInt8] { Array(s.utf8) + [UInt8](repeating: 0, count: pad) }
        #expect(AudioContainer.probe(bytes: bytes("RIFF\0\0\0\0WAVE")) == .wav)
        #expect(AudioContainer.probe(bytes: bytes("FORM\0\0\0\0AIFC")) == .aiff)
        #expect(AudioContainer.probe(bytes: bytes("fLaC")) == .flac)
        #expect(AudioContainer.probe(bytes: bytes("\0\0\0\u{20}ftypM4A ")) == .m4a)
        #expect(AudioContainer.probe(bytes: bytes("caff")) == .caf)
        #expect(AudioContainer.probe(bytes: [0xFF, 0xFB, 0x90, 0x64] + [UInt8](repeating: 0, count: 16)) == .mp3)
        #expect(AudioContainer.probe(bytes: [0xFF, 0xF1, 0x50, 0x80] + [UInt8](repeating: 0, count: 16)) == .aac)
        #expect(AudioContainer.probe(bytes: bytes("texto qualquer")) == nil)
    }
}
