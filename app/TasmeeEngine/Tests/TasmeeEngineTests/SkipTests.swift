import XCTest
import AVFoundation
@testable import TasmeeEngine

/// a reader who leaves out one word, or says another word in its place: only that word is marked, and named right
final class SkipTests: XCTestCase {
    static let audio = URL(fileURLWithPath: "/Volumes/Ahmed ssd/quran/prototype/audio_sheikhs/Husary_64kbps")

    func wav(_ s: Int, _ a: Int) throws -> [Float] {
        let f = try AVAudioFile(forReading: Self.audio.appendingPathComponent(String(format: "%03d%03d.wav", s, a)))
        let fmt = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!
        let conv = AVAudioConverter(from: f.processingFormat, to: fmt)!
        let inBuf = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length))!
        try f.read(into: inBuf)
        let out = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(Double(f.length) * 16000 / f.processingFormat.sampleRate) + 1024)!
        var done = false
        _ = conv.convert(to: out, error: nil) { _, st in if done { st.pointee = .noDataNow; return nil }; done = true; st.pointee = .haveData; return inBuf }
        return Array(UnsafeBufferPointer(start: out.floatChannelData![0], count: Int(out.frameLength)))
    }

    func run(_ eng: TasmeeEngine, _ x: [Float], _ s: Int, _ a: Int) -> TasmeeEngine.Result {
        let S = eng.db(.hafs).surah(s)!
        let lo = max(0, S.ayahStart[a - 1] - 12), hi = min(S.words.count, S.ayahStart[a] + 20)
        return eng.check(x, surah: s, near: lo..<hi)
    }

    func show(_ r: TasmeeEngine.Result) -> String {
        r.words.map { w in w.ok == false ? "[\(w.word): \(w.notes.map(\.msg).joined(separator: "، "))]" : w.word }.joined(separator: " ")
    }

    func testSkipAndSwap() throws {
        let eng = try TasmeeEngine(resources: EngineTests.assets)
        var wrongNeighbours = 0, caught = 0, total = 0
        for (s, a, k) in [(2, 2, 2), (2, 5, 4), (67, 1, 2), (67, 2, 5), (97, 4, 3), (1, 7, 3), (1, 6, 1), (103, 3, 4), (113, 3, 2), (114, 5, 2), (97, 1, 1), (2, 5, 8)] {
            let x = try wav(s, a)
            let r0 = run(eng, x, s, a)
            let ws = r0.words
            guard k + 1 < ws.count, let t0 = ws[k].t0, let t1 = ws[k + 1].t0 else { print("SKIP? \(s):\(a) no times"); continue }
            let cut = Array(x[0..<Int((t0 - 0.03) * 16000)]) + Array(x[Int((t1 - 0.03) * 16000)...])
            let r = run(eng, cut, s, a)
            total += 1
            let flagged = r.words.filter { $0.ok == false }.map(\.word)
            if flagged.contains(ws[k].word) { caught += 1 }
            wrongNeighbours += flagged.filter { $0 != ws[k].word }.count
            print("SKIP \(s):\(a) drop «\(ws[k].word)»  clean=\(r0.words.filter { $0.ok == false }.count)\n   → \(show(r))")
        }
        var falseMarks = 0
        for f in try FileManager.default.contentsOfDirectory(atPath: Self.audio.path).sorted() where f.hasSuffix(".wav") {
            let s = Int(f.prefix(3))!, a = Int(f.dropFirst(3).prefix(3))!
            let r = run(eng, try wav(s, a), s, a)
            let bad = r.words.filter { $0.ok == false }
            falseMarks += bad.count
            if !bad.isEmpty { print("CLEAN \(s):\(a) → \(show(r))") }
        }
        print("CLEAN RESULT false marks on sheikh: \(falseMarks)")
        print("SKIP RESULT caught \(caught)/\(total), other words flagged \(wrongNeighbours)")

        // another word in place of the one written: 2:5 word «هدى» said with 2:2's «هدى»? use two different words
        for (s, a, k, s2, a2, k2) in [(113, 1, 3, 114, 1, 3), (1, 2, 1, 1, 4, 1), (112, 1, 2, 114, 1, 3), (1, 5, 1, 1, 6, 1), (1, 7, 3, 1, 4, 2)] {
            let x = try wav(s, a), y = try wav(s2, a2)
            let ws = run(eng, x, s, a).words, vs = run(eng, y, s2, a2).words
            guard k + 1 < ws.count, k2 + 1 < vs.count, let a0 = ws[k].t0, let a1 = ws[k + 1].t0, let b0 = vs[k2].t0, let b1 = vs[k2 + 1].t0 else { continue }
            let mix = Array(x[0..<Int((a0 - 0.03) * 16000)]) + Array(y[Int((b0 - 0.03) * 16000)..<Int((b1 - 0.03) * 16000)]) + Array(x[Int((a1 - 0.03) * 16000)...])
            print("SWAP \(s):\(a) «\(ws[k].word)» ← «\(vs[k2].word)»\n   → \(show(run(eng, mix, s, a)))")
        }
    }
}
