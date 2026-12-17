import Accelerate
import Foundation

/// Whisper log-mel spectrogram (same maths as faster-whisper / the prototype's numpy log_mel):
/// periodic Hann 400, hop 160, centre reflect padding, power spectrum, Slaney mel filters, last frame dropped,
/// log10 clamped at 1e-10 and at max − 8, then (x + 4) / 4.  The 400-point DFT is a matrix product (400 is not a
/// power of two), which is exact and fast on Apple's AMX units.
public final class MelFrontEnd {
    public static let sr = 16000, nFFT = 400, hop = 160, nMels = 80, nFreq = 201
    let window: [Float]
    let cosM: [Float]   // [400 × 201]
    let sinM: [Float]
    let filters: [Float] // [80 × 201]

    public init() {
        let N = Self.nFFT, F = Self.nFreq
        window = (0..<N).map { 0.5 - 0.5 * cos(2 * Float.pi * Float($0) / Float(N)) }
        var c = [Float](repeating: 0, count: N * F), s = c
        for n in 0..<N {
            for k in 0..<F {
                let a = 2 * Double.pi * Double(k) * Double(n) / Double(N)
                c[n * F + k] = Float(cos(a)); s[n * F + k] = Float(-sin(a))
            }
        }
        cosM = c; sinM = s
        filters = Self.melFilters()
    }

    static func melFilters() -> [Float] {
        let F = nFreq, M = nMels
        let fft = (0..<F).map { Double($0) * Double(sr) / Double(nFFT) }
        var mels = (0..<(M + 2)).map { 45.245640471924965 * Double($0) / Double(M + 1) }
        let fsp = 200.0 / 3, minLogHz = 1000.0, minLogMel = 1000.0 / fsp, logstep = log(6.4) / 27.0
        var freqs = mels.map { fsp * $0 }
        for i in 0..<mels.count where mels[i] >= minLogMel {
            freqs[i] = minLogHz * exp(logstep * (mels[i] - minLogMel))
        }
        mels.removeAll()
        var w = [Float](repeating: 0, count: M * F)
        for m in 0..<M {
            let enorm = 2.0 / (freqs[m + 2] - freqs[m])
            for k in 0..<F {
                let lower = -(freqs[m] - fft[k]) / (freqs[m + 1] - freqs[m])
                let upper = (freqs[m + 2] - fft[k]) / (freqs[m + 2] - freqs[m + 1])
                w[m * F + k] = Float(max(0, min(lower, upper)) * enorm)
            }
        }
        return w
    }

    /// audio (16 kHz mono float) → log-mel [80 × T] row-major (mel-major), T = frames − 1
    public func logMel(_ audio: [Float]) -> (mel: [Float], frames: Int) {
        let N = Self.nFFT, H = Self.hop, F = Self.nFreq, M = Self.nMels, pad = N / 2
        guard audio.count > pad + 1 else { return ([], 0) }
        var x = [Float](repeating: 0, count: audio.count + 2 * pad)
        for i in 0..<audio.count { x[pad + i] = audio[i] }
        for i in 0..<pad {  // reflect (numpy "reflect": the edge sample is not repeated)
            x[pad - 1 - i] = audio[i + 1]
            x[pad + audio.count + i] = audio[audio.count - 2 - i]
        }
        let n = 1 + (x.count - N) / H
        var frames = [Float](repeating: 0, count: n * N)
        x.withUnsafeBufferPointer { xp in
            frames.withUnsafeMutableBufferPointer { fp in
                for t in 0..<n {
                    vDSP_vmul(xp.baseAddress! + t * H, 1, window, 1, fp.baseAddress! + t * N, 1, vDSP_Length(N))
                }
            }
        }
        var re = [Float](repeating: 0, count: n * F), im = re
        cblas_sgemm(CblasRowMajor, CblasNoTrans, CblasNoTrans, Int32(n), Int32(F), Int32(N), 1, frames, Int32(N), cosM, Int32(F), 0, &re, Int32(F))
        cblas_sgemm(CblasRowMajor, CblasNoTrans, CblasNoTrans, Int32(n), Int32(F), Int32(N), 1, frames, Int32(N), sinM, Int32(F), 0, &im, Int32(F))
        var power = [Float](repeating: 0, count: n * F)
        vDSP_vsq(re, 1, &re, 1, vDSP_Length(n * F))
        vDSP_vsq(im, 1, &im, 1, vDSP_Length(n * F))
        vDSP_vadd(re, 1, im, 1, &power, 1, vDSP_Length(n * F))
        let T = n - 1  // drop the last frame
        var mel = [Float](repeating: 0, count: M * T)
        // mel[80 × T] = filters[80 × 201] · power[T × 201]^T
        cblas_sgemm(CblasRowMajor, CblasNoTrans, CblasTrans, Int32(M), Int32(T), Int32(F), 1, filters, Int32(F), power, Int32(F), 0, &mel, Int32(T))
        var lo: Float = 1e-10
        vDSP_vthr(mel, 1, &lo, &mel, 1, vDSP_Length(mel.count))
        var cnt = Int32(mel.count)
        vvlog10f(&mel, mel, &cnt)
        var mx: Float = 0
        vDSP_maxv(mel, 1, &mx, vDSP_Length(mel.count))
        var floor = mx - 8
        vDSP_vthr(mel, 1, &floor, &mel, 1, vDSP_Length(mel.count))
        var four: Float = 4, quarter: Float = 0.25
        vDSP_vsadd(mel, 1, &four, &mel, 1, vDSP_Length(mel.count))
        vDSP_vsmul(mel, 1, &quarter, &mel, 1, vDSP_Length(mel.count))
        return (mel, T)
    }
}
