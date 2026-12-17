import XCTest
@testable import TasmeeEngine

/// a reader who goes back to read an ayah again is found where they went back to, and a phrase that comes twice is
/// placed where the reader is, not at its first occurrence
final class GoBackTests: XCTestCase {
    func testGoBack() throws {
        let eng = try TasmeeEngine(resources: EngineTests.assets)
        let st = SkipTests()
        // 1:3 «الرحمن الرحيم» is also the end of 1:1: with the reader at 1:3 it is 1:3
        let F = eng.db(.hafs).surah(1)!
        let r = eng.check(try st.wav(1, 3), surah: 1, near: 0..<F.ayahStart[4], expect: F.ayahStart[2])
        print("GOBACK 1:3 at=\(r.firstWord) want=\(F.ayahStart[2]) words=\(r.words.map(\.word))")
        XCTAssertEqual(r.firstWord, F.ayahStart[2])
        // reader reached the end of 67:2 and reads 67:1 again from its start
        let M = eng.db(.hafs).surah(67)!
        let at = M.ayahStart[2]
        let r2 = eng.check(try st.wav(67, 1), surah: 67, near: max(0, M.ayahStart[0])..<(at + 40), expect: at)
        print("GOBACK 67:1 again first=\(r2.firstWord) wrong=\(r2.words.filter { $0.ok == false }.map(\.word))")
        XCTAssertEqual(r2.firstWord, M.ayahStart[0])
        XCTAssertTrue(r2.words.allSatisfy { $0.ok != false })
    }
}

/// writes Data/demo/goback.wav for the simulator: 67:1, then 67:2 with one word said wrong, then 67:2 read again right
final class GoBackDemoWriter: XCTestCase {
    func testWriteDemo() throws {
        let eng = try TasmeeEngine(resources: EngineTests.assets)
        let st = SkipTests()
        let a = try st.wav(67, 1), b = try st.wav(67, 2), y = try st.wav(1, 2)
        let wb = st.run(eng, b, 67, 2).words, vy = st.run(eng, y, 1, 2).words
        let k = 3, k2 = 1   // «وَٱلْحَيَوٰةَ» ← «لِلَّهِ»
        guard let b0 = wb[k].t0, let b1 = wb[k + 1].t0, let y0 = vy[k2].t0, let y1 = vy[k2 + 1].t0 else { return XCTFail() }
        let wrong = Array(b[0..<Int((b0 - 0.03) * 16000)]) + Array(y[Int((y0 - 0.03) * 16000)..<Int((y1 - 0.03) * 16000)]) + Array(b[Int((b1 - 0.03) * 16000)...])
        let gap = [Float](repeating: 0, count: 16000 * 3 / 2)
        let all = a + gap + wrong + gap + b + gap
        var d = Data()
        func u32(_ v: Int) { var x = UInt32(v).littleEndian; d.append(Data(bytes: &x, count: 4)) }
        func u16(_ v: Int) { var x = UInt16(v).littleEndian; d.append(Data(bytes: &x, count: 2)) }
        let n = all.count * 2
        d.append("RIFF".data(using: .ascii)!); u32(36 + n); d.append("WAVEfmt ".data(using: .ascii)!)
        u32(16); u16(1); u16(1); u32(16000); u32(32000); u16(2); u16(16)
        d.append("data".data(using: .ascii)!); u32(n)
        for v in all { var x = Int16(max(-1, min(1, v)) * 32767).littleEndian; d.append(Data(bytes: &x, count: 2)) }
        try d.write(to: URL(fileURLWithPath: "/Volumes/Ahmed ssd/quran/app/Tasmee/Data/demo/goback.wav"))
        print("DEMO wrote \(all.count / 16000)s, wrong word «\(wb[k].word)»")
    }
}
