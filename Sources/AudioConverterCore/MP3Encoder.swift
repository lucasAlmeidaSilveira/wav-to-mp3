import CLame
import Foundation

/// Encoder MP3 (CBR) em cima da libmp3lame. Recebe PCM float em ±1.0, um canal por ponteiro.
final class MP3Encoder {
    /// Taxas de amostragem que o MP3 aceita (MPEG 1, 2 e 2.5).
    static let validSampleRates = [8000, 11025, 12000, 16000, 22050, 24000, 32000, 44100, 48000]

    let channels: Int
    let inputSampleRate: Int
    let outputSampleRate: Int
    /// Bitrate que o LAME realmente usa (MPEG 2/2.5, abaixo de 32 kHz, vai até 160 kbps).
    let bitrate: Int

    private let lame: OpaquePointer
    private var buffer: [UInt8] = []

    /// - Parameters:
    ///   - channels: 1 (mono) ou 2 (estéreo).
    ///   - sampleRate: taxa do PCM de entrada. Se o MP3 não aceitar essa taxa,
    ///     o próprio LAME reamostra para 44,1 kHz.
    ///   - bitrate: em kbps (96…320).
    init(channels: Int, sampleRate: Int, bitrate: Int) throws {
        precondition(channels == 1 || channels == 2)
        guard let lame = lame_init() else { throw ConversionError.encoderFailed }
        self.lame = lame
        self.channels = channels
        self.inputSampleRate = sampleRate
        self.outputSampleRate = Self.validSampleRates.contains(sampleRate) ? sampleRate : 44100

        lame_set_num_channels(lame, Int32(channels))
        lame_set_in_samplerate(lame, Int32(sampleRate))
        // Fixa a taxa de saída: sem isso o LAME pode reduzir a taxa em bitrates baixos.
        lame_set_out_samplerate(lame, Int32(outputSampleRate))
        lame_set_VBR(lame, vbr_off)
        lame_set_brate(lame, Int32(bitrate))
        lame_set_mode(lame, channels == 1 ? MONO : JOINT_STEREO)
        lame_set_quality(lame, 2) // 0 = melhor/mais lento … 9 = pior/mais rápido; 2 é o "-h" do lame
        lame_set_bWriteVbrTag(lame, 1) // quadro LAME/Xing: duração exata nos players

        guard lame_init_params(lame) >= 0 else {
            lame_close(lame)
            throw ConversionError.unsupportedEncoderSettings(sampleRate: sampleRate, bitrate: bitrate)
        }
        self.bitrate = Int(lame_get_brate(lame))
    }

    deinit { lame_close(lame) }

    /// Codifica `frames` amostras por canal. Para mono, `right` é ignorado.
    func encode(left: UnsafePointer<Float>, right: UnsafePointer<Float>, frames: Int) throws -> Data {
        guard frames > 0 else { return Data() }
        // Pior caso documentado no lame.h: 1,25 × amostras + 7200 (corrigido pela reamostragem).
        let ratio = max(1.0, Double(outputSampleRate) / Double(inputSampleRate))
        let capacity = Int(1.25 * Double(frames) * ratio) + 7200
        if buffer.count < capacity { buffer = [UInt8](repeating: 0, count: capacity) }

        let written = buffer.withUnsafeMutableBufferPointer { out in
            lame_encode_buffer_ieee_float(lame, left, right, Int32(frames), out.baseAddress, Int32(out.count))
        }
        guard written >= 0 else { throw ConversionError.encoderFailed }
        return Data(buffer[0..<Int(written)])
    }

    /// Esvazia o buffer interno do LAME (últimos quadros). Chamar uma vez, no fim.
    func flush() -> Data {
        var out = [UInt8](repeating: 0, count: 7200)
        let written = out.withUnsafeMutableBufferPointer { lame_encode_flush(lame, $0.baseAddress, Int32($0.count)) }
        return written > 0 ? Data(out[0..<Int(written)]) : Data()
    }

    /// Quadro LAME/Xing final, para gravar por cima do primeiro quadro do arquivo. Chamar após `flush()`.
    func lameTagFrame() -> Data? {
        var out = [UInt8](repeating: 0, count: 2880)
        let size = out.withUnsafeMutableBufferPointer { lame_get_lametag_frame(lame, $0.baseAddress, $0.count) }
        return size > 0 && size <= out.count ? Data(out[0..<size]) : nil
    }
}
