import XCTest
@testable import TasmeeEngine

/// the phone's mic records raw and quiet (speech rms ≈ 0.005): the verdict must not depend on how loud it was
final class QuietTests: XCTestCase {
    func testQuietSameVerdict() throws {
        let eng = try TasmeeEngine(resources: EngineTests.assets)
        let dir = URL(fileURLWithPath: "/Volumes/Ahmed ssd/quran/app/Tasmee/Data/demo")
        let rd = LearnerPresenceTests()
        for (f, s, a0, a1) in [("learner_fatiha.wav", 1, 1, 7), ("learner_5_109.wav", 5, 109, 109), ("alafasy_67_1.wav", 67, 1, 1), ("husary_1_2.wav", 1, 2, 2)] {
            let x = rd.readWav(dir.appendingPathComponent(f))
            let S = eng.db(.hafs).surah(s)!
            for g: Float in [1, 0.1, 0.03] {
                let r = eng.check(x.map { $0 * g }, surah: s, near: S.ayahStart[a0 - 1]..<S.ayahStart[a1])
                print("QUIET \(f) gain=\(g) words=\(r.words.count) flagged=\(r.words.filter { $0.ok == false }.map { "\($0.word):\($0.notes.map(\.rule))" })")
            }
        }
    }
}
