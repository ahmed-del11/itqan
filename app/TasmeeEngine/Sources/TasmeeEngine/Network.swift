import Accelerate
import Foundation

/// The tajweed-v2 network: Whisper-base encoder (2 convs + 6 pre-LN transformer layers, d = 512, 8 heads) + the
/// phoneme CTC head (43 = blank + 42 symbols) + the riwaya embedding. Re-implemented on Accelerate (BLAS on AMX);
/// spec = app/tools/ref_encoder.py, checked against ONNX fp32. Weights: fp16 blob + JSON index, computed in fp32.
public final class TajweedNet {
    public static let d = 512, heads = 8, hd = 64, ff = 2048, layers = 6, vocab = 43
    var W: [String: [Float]] = [:]

    public init(weights: URL, index: URL) throws {
        let blob = try Data(contentsOf: weights, options: .alwaysMapped)
        let idx = try JSONSerialization.jsonObject(with: Data(contentsOf: index)) as! [String: [String: Any]]
        for (k, v) in idx {
            let off = v["offset"] as! Int
            let shape = v["shape"] as! [Int]
            let n = shape.reduce(1, *)
            var out = [Float](repeating: 0, count: n)
            blob.withUnsafeBytes { raw in
                var src = vImage_Buffer(data: UnsafeMutableRawPointer(mutating: raw.baseAddress! + off), height: 1, width: vImagePixelCount(n), rowBytes: n * 2)
                out.withUnsafeMutableBytes { dst in
                    var d = vImage_Buffer(data: dst.baseAddress!, height: 1, width: vImagePixelCount(n), rowBytes: n * 4)
                    vImageConvert_Planar16FtoPlanarF(&src, &d, 0)
                }
            }
            W[k] = out
        }
    }

    @inline(__always) func w(_ k: String) -> [Float] { W[k]! }

    /// C[m×n] = A[m×k] · B[n×k]^T (+ bias[n])
    static func linear(_ A: UnsafePointer<Float>, _ m: Int, _ k: Int, _ B: [Float], _ n: Int, _ bias: [Float]?, _ C: UnsafeMutablePointer<Float>) {
        if let bias {
            for r in 0..<m { (C + r * n).update(from: bias, count: n) }
            cblas_sgemm(CblasRowMajor, CblasNoTrans, CblasTrans, Int32(m), Int32(n), Int32(k), 1, A, Int32(k), B, Int32(k), 1, C, Int32(n))
        } else {
            cblas_sgemm(CblasRowMajor, CblasNoTrans, CblasTrans, Int32(m), Int32(n), Int32(k), 1, A, Int32(k), B, Int32(k), 0, C, Int32(n))
        }
    }

    static func gelu(_ x: UnsafeMutablePointer<Float>, _ n: Int) {  // exact (erf) GELU
        let r = Float(1.0 / 2.0.squareRoot())
        for i in 0..<n { let v = x[i]; x[i] = 0.5 * v * (1 + erff(v * r)) }
    }

    static func layerNorm(_ x: UnsafePointer<Float>, _ T: Int, _ g: [Float], _ b: [Float], _ out: UnsafeMutablePointer<Float>) {
        let D = d
        for t in 0..<T {
            let row = x + t * D, o = out + t * D
            var mean: Float = 0, sq: Float = 0
            vDSP_meanv(row, 1, &mean, vDSP_Length(D))
            var neg = -mean
            vDSP_vsadd(row, 1, &neg, o, 1, vDSP_Length(D))
            vDSP_measqv(o, 1, &sq, vDSP_Length(D))
            var inv = 1 / (sq + 1e-5).squareRoot()
            vDSP_vsmul(o, 1, &inv, o, 1, vDSP_Length(D))
            vDSP_vmul(o, 1, g, 1, o, 1, vDSP_Length(D))
            vDSP_vadd(o, 1, b, 1, o, 1, vDSP_Length(D))
        }
    }

    /// mel [80 × T] (T even, ≤ 3000) → log-probabilities [T/2 × 43]
    public func logProbs(mel: [Float], T: Int, riwaya: Int) -> [Float] {
        let D = Self.d, T2 = T / 2
        // conv1: [T × 240] im2col, kernel 3, pad 1
        var cols = [Float](repeating: 0, count: T * 80 * 3)
        for c in 0..<80 {
            for t in 0..<T {
                for k in 0..<3 {
                    let s = t + k - 1
                    if s >= 0 && s < T { cols[t * 240 + c * 3 + k] = mel[c * T + s] }
                }
            }
        }
        var x1 = [Float](repeating: 0, count: T * D)
        cols.withUnsafeBufferPointer { a in x1.withUnsafeMutableBufferPointer { c in
            Self.linear(a.baseAddress!, T, 240, w("enc.conv1.weight"), D, w("enc.conv1.bias"), c.baseAddress!)
            Self.gelu(c.baseAddress!, T * D)
        } }
        // conv2: stride 2, [T2 × 1536]
        var cols2 = [Float](repeating: 0, count: T2 * D * 3)
        for t in 0..<T2 {
            for k in 0..<3 {
                let s = 2 * t + k - 1
                guard s >= 0 && s < T else { continue }
                for c in 0..<D { cols2[t * D * 3 + c * 3 + k] = x1[s * D + c] }
            }
        }
        var x = [Float](repeating: 0, count: T2 * D)
        cols2.withUnsafeBufferPointer { a in x.withUnsafeMutableBufferPointer { c in
            Self.linear(a.baseAddress!, T2, D * 3, w("enc.conv2.weight"), D, w("enc.conv2.bias"), c.baseAddress!)
            Self.gelu(c.baseAddress!, T2 * D)
        } }
        let pos = w("enc.embed_positions.weight"), riw = w("riwaya.weight")
        for t in 0..<T2 { for c in 0..<D { x[t * D + c] += pos[t * D + c] + riw[riwaya * D + c] } }

        var h = [Float](repeating: 0, count: T2 * D), q = h, k = h, v = h, a = h, o = h
        var f = [Float](repeating: 0, count: T2 * Self.ff)
        var s = [Float](repeating: 0, count: T2 * T2)
        for l in 0..<Self.layers {
            let p = "enc.layers.\(l)."
            x.withUnsafeBufferPointer { xp in h.withUnsafeMutableBufferPointer { hp in
                Self.layerNorm(xp.baseAddress!, T2, w(p + "self_attn_layer_norm.weight"), w(p + "self_attn_layer_norm.bias"), hp.baseAddress!)
            } }
            h.withUnsafeBufferPointer { hp in
                q.withUnsafeMutableBufferPointer { Self.linear(hp.baseAddress!, T2, D, w(p + "self_attn.q_proj.weight"), D, w(p + "self_attn.q_proj.bias"), $0.baseAddress!) }
                k.withUnsafeMutableBufferPointer { Self.linear(hp.baseAddress!, T2, D, w(p + "self_attn.k_proj.weight"), D, nil, $0.baseAddress!) }
                v.withUnsafeMutableBufferPointer { Self.linear(hp.baseAddress!, T2, D, w(p + "self_attn.v_proj.weight"), D, w(p + "self_attn.v_proj.bias"), $0.baseAddress!) }
            }
            var scale: Float = 0.125  // 64^-0.5
            vDSP_vsmul(q, 1, &scale, &q, 1, vDSP_Length(q.count))
            for hh in 0..<Self.heads {
                q.withUnsafeBufferPointer { qp in k.withUnsafeBufferPointer { kp in s.withUnsafeMutableBufferPointer { sp in
                    cblas_sgemm(CblasRowMajor, CblasNoTrans, CblasTrans, Int32(T2), Int32(T2), Int32(Self.hd), 1,
                                qp.baseAddress! + hh * Self.hd, Int32(D), kp.baseAddress! + hh * Self.hd, Int32(D), 0, sp.baseAddress!, Int32(T2))
                    for r in 0..<T2 {  // softmax per row
                        let row = sp.baseAddress! + r * T2
                        var mx: Float = 0
                        vDSP_maxv(row, 1, &mx, vDSP_Length(T2))
                        var neg = -mx
                        vDSP_vsadd(row, 1, &neg, row, 1, vDSP_Length(T2))
                        var n32 = Int32(T2)
                        vvexpf(row, row, &n32)
                        var sum: Float = 0
                        vDSP_sve(row, 1, &sum, vDSP_Length(T2))
                        var inv = 1 / sum
                        vDSP_vsmul(row, 1, &inv, row, 1, vDSP_Length(T2))
                    }
                } } }
                s.withUnsafeBufferPointer { sp in v.withUnsafeBufferPointer { vp in a.withUnsafeMutableBufferPointer { ap in
                    cblas_sgemm(CblasRowMajor, CblasNoTrans, CblasNoTrans, Int32(T2), Int32(Self.hd), Int32(T2), 1,
                                sp.baseAddress!, Int32(T2), vp.baseAddress! + hh * Self.hd, Int32(D), 0, ap.baseAddress! + hh * Self.hd, Int32(D))
                } } }
            }
            a.withUnsafeBufferPointer { ap in o.withUnsafeMutableBufferPointer {
                Self.linear(ap.baseAddress!, T2, D, w(p + "self_attn.out_proj.weight"), D, w(p + "self_attn.out_proj.bias"), $0.baseAddress!)
            } }
            vDSP_vadd(x, 1, o, 1, &x, 1, vDSP_Length(x.count))
            x.withUnsafeBufferPointer { xp in h.withUnsafeMutableBufferPointer { hp in
                Self.layerNorm(xp.baseAddress!, T2, w(p + "final_layer_norm.weight"), w(p + "final_layer_norm.bias"), hp.baseAddress!)
            } }
            h.withUnsafeBufferPointer { hp in f.withUnsafeMutableBufferPointer {
                Self.linear(hp.baseAddress!, T2, D, w(p + "fc1.weight"), Self.ff, w(p + "fc1.bias"), $0.baseAddress!)
                Self.gelu($0.baseAddress!, T2 * Self.ff)
            } }
            f.withUnsafeBufferPointer { fp in o.withUnsafeMutableBufferPointer {
                Self.linear(fp.baseAddress!, T2, Self.ff, w(p + "fc2.weight"), D, w(p + "fc2.bias"), $0.baseAddress!)
            } }
            vDSP_vadd(x, 1, o, 1, &x, 1, vDSP_Length(x.count))
        }
        x.withUnsafeBufferPointer { xp in h.withUnsafeMutableBufferPointer { hp in
            Self.layerNorm(xp.baseAddress!, T2, w("enc.layer_norm.weight"), w("enc.layer_norm.bias"), hp.baseAddress!)
        } }
        let V = Self.vocab
        var z = [Float](repeating: 0, count: T2 * V)
        h.withUnsafeBufferPointer { hp in z.withUnsafeMutableBufferPointer {
            Self.linear(hp.baseAddress!, T2, D, w("heads.phonemes.weight"), V, w("heads.phonemes.bias"), $0.baseAddress!)
        } }
        for t in 0..<T2 {  // log-softmax
            var mx = -Float.infinity
            for j in 0..<V { mx = max(mx, z[t * V + j]) }
            var sum: Float = 0
            for j in 0..<V { sum += exp(z[t * V + j] - mx) }
            let lse = mx + log(sum)
            for j in 0..<V { z[t * V + j] -= lse }
        }
        return z
    }
}
