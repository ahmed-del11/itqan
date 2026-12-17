import XCTest
@testable import TasmeeEngine

final class LearnerPresenceTests: XCTestCase {
    func readWav(_ u: URL) -> [Float] {
        let d = try! Data(contentsOf: u); var i = 12, out: [Float] = []
        while i + 8 <= d.count {
            let id = String(decoding: d[i..<(i + 4)], as: UTF8.self)
            let size = Int(d[i + 4]) | Int(d[i + 5]) << 8 | Int(d[i + 6]) << 16 | Int(d[i + 7]) << 24
            if id == "data" { let n = min(size, d.count - i - 8) / 2
                d.withUnsafeBytes { r in let p = r.baseAddress!.advanced(by: i + 8).assumingMemoryBound(to: Int16.self); out = (0..<n).map { Float(Int16(littleEndian: p[$0])) / 32768 } }; break }
            i += 8 + size + (size & 1)
        }
        return out
    }
    func testLearner() throws {
        let eng = try TasmeeEngine(resources: EngineTests.assets)
        let dir = URL(fileURLWithPath: "/Volumes/Ahmed ssd/quran/app/Tasmee/Data/demo")
        for (f, s, a0, a1) in [("learner_fatiha.wav", 1, 1, 7), ("learner_5_109.wav", 5, 109, 109)] {
            let x = readWav(dir.appendingPathComponent(f))
            let S = eng.db(.hafs).surah(s)!
            let r = eng.check(x, surah: s, near: S.ayahStart[a0 - 1]..<S.ayahStart[a1])
            print("LEARNER \(f) flagged=\(r.words.filter { $0.ok == false }.map { "\($0.word):\($0.notes.map(\.rule))" })")
            guard let h = eng.hear(x, riwaya: .hafs) else { continue }
            var hh = h; _ = eng.stripOpener(&hh, TasmeeEngine.istiadha)
            let ref = S.ref(S.ayahStart[a0 - 1], S.ayahStart[a1])
            let b = Imam.boundaries(ref.ph, hh.script.filter { $0 != 0x20 })
            var v: [String] = []
            for k in 0..<ref.words.count {
                let p = eng.presence(ref, hh, b, k)
                v.append("\(ref.words[k]) \(String(format: "%.0f/%.1f", p.present, p.perLetter))")
            }
            print("LEARNER \(f): " + v.joined(separator: " | "))
        }
    }
}
