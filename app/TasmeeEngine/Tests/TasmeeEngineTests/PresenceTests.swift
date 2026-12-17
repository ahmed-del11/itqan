import XCTest
@testable import TasmeeEngine

/// the "was this word said at all" score: negative on words read, clearly positive on a word cut out of the audio
final class PresenceTests: XCTestCase {
    func testPresenceSeparates() throws {
        let eng = try TasmeeEngine(resources: EngineTests.assets)
        let st = SkipTests()
        var read: [Double] = [], cut: [Double] = [], readW: [Double] = [], swapW: [Double] = [], swapP: [Double] = []
        let files = try FileManager.default.contentsOfDirectory(atPath: SkipTests.audio.path).sorted().filter { $0.hasSuffix(".wav") }
        for f in files {
            let s = Int(f.prefix(3))!, a = Int(f.dropFirst(3).prefix(3))!
            let x = try st.wav(s, a)
            let S = eng.db(.hafs).surah(s)!
            let ref = S.ref(S.ayahStart[a - 1], S.ayahStart[a])
            guard let h = eng.hear(x, riwaya: .hafs) else { continue }
            let b = Imam.boundaries(ref.ph, h.script.filter { $0 != 0x20 })
            for k in 0..<ref.words.count { let p = eng.presence(ref, h, b, k); read.append(p.present); readW.append(p.perLetter) }
            // cut each inner word out in turn (times from the clean check)
            let ws = st.run(eng, x, s, a).words
            for k in 1..<max(1, ws.count - 1) where k + 1 < ws.count {
                guard let t0 = ws[k].t0, let t1 = ws[k + 1].t0, t1 > t0 + 0.1 else { continue }
                let y = Array(x[0..<Int((t0 - 0.03) * 16000)]) + Array(x[Int((t1 - 0.03) * 16000)...])
                guard let h2 = eng.hear(y, riwaya: .hafs) else { continue }
                let b2 = Imam.boundaries(ref.ph, h2.script.filter { $0 != 0x20 })
                let p = eng.presence(ref, h2, b2, k).present
                cut.append(p)
                if p < 5 { print("LOWCUT \(s):\(a) «\(ref.words[k])» \(String(format: "%.1f", p))") }
            }
        }
        func q(_ v: [Double], _ p: Double) -> String { v.isEmpty ? "-" : String(format: "%.1f", v[min(v.count - 1, Int(Double(v.count) * p))]) }
        // another word in place of word k: take a word from another ayah
        let pool = files.prefix(40).map { (Int($0.prefix(3))!, Int($0.dropFirst(3).prefix(3))!) }
        for (i, (s, a)) in pool.enumerated() {
            let (s2, a2) = pool[(i + 7) % pool.count]
            let x = try st.wav(s, a), y = try st.wav(s2, a2)
            let ws = st.run(eng, x, s, a).words, vs = st.run(eng, y, s2, a2).words
            let S = eng.db(.hafs).surah(s)!
            let ref = S.ref(S.ayahStart[a - 1], S.ayahStart[a])
            for k in 1..<max(1, ws.count - 1) where k + 1 < ws.count && vs.count >= 3 {
                let k2 = min(1, vs.count - 2)
                guard let a0 = ws[k].t0, let a1 = ws[k + 1].t0, let b0 = vs[k2].t0, let b1 = vs[k2 + 1].t0, b1 > b0 + 0.1,
                      vs[k2].word != ws[k].word else { continue }
                let mix = Array(x[0..<Int((a0 - 0.03) * 16000)]) + Array(y[Int((b0 - 0.03) * 16000)..<Int((b1 - 0.03) * 16000)]) + Array(x[Int((a1 - 0.03) * 16000)...])
                guard let h = eng.hear(mix, riwaya: .hafs) else { continue }
                let b = Imam.boundaries(ref.ph, h.script.filter { $0 != 0x20 })
                let p = eng.presence(ref, h, b, k)
                swapW.append(p.perLetter); swapP.append(p.present)
                if p.present < -60 { print("LOWSWAP \(s):\(a) «\(ws[k].word)»←«\(vs[k2].word)» \(String(format: "%.1f", p.present))") }
            }
        }
        readW.sort(); swapW.sort(); swapP.sort()
        print("PERLETTER read n=\(readW.count) max=\(q(readW, 1)) p99=\(q(readW, 0.99)) p95=\(q(readW, 0.95)) median=\(q(readW, 0.5))")
        print("SWAP present max=\(q(swapP, 1)) min=\(q(swapP, 0)) p5=\(q(swapP, 0.05)) p95=\(q(swapP, 0.95))"); print("PERLETTER swap n=\(swapW.count) min=\(q(swapW, 0)) p5=\(q(swapW, 0.05)) median=\(q(swapW, 0.5)); swap present median=\(q(swapP, 0.5))")
        read.sort(); cut.sort()
        print("PRESENCE read n=\(read.count) max=\(q(read, 1)) p99=\(q(read, 0.99)) p95=\(q(read, 0.95)) median=\(q(read, 0.5))")
        print("PRESENCE cut  n=\(cut.count) min=\(q(cut, 0)) p5=\(q(cut, 0.05)) median=\(q(cut, 0.5))")
        print("PERLETTER read top: \(readW.suffix(8).map { String(format: "%.1f", $0) }) swap low: \(swapW.prefix(8).map { String(format: "%.1f", $0) })"); print("PRESENCE read top: \(read.suffix(6).map { String(format: "%.1f", $0) })")
    }
}
