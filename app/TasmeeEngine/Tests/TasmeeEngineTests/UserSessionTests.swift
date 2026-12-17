import XCTest
@testable import TasmeeEngine

/// real sessions recorded on the user's phone (Data/demo/user_*.wav)
final class UserSessionTests: XCTestCase {
    /// a recording on an unknown page: find it, then show every word's verdict
    func testUser2() throws {
        let eng = try TasmeeEngine(resources: EngineTests.assets)
        let x = LearnerPresenceTests().readWav(URL(fileURLWithPath: "/Volumes/Ahmed ssd/quran/app/Tasmee/Data/demo/user_2.wav"))
        print("USER2 secs=\(x.count / 16000)")
        var i = 0
        while i < x.count {
            let piece = Array(x[i..<min(x.count, i + 16000 * 12)])
            let r = eng.check(piece)
            print("USER2 @\(i / 16000)s surah=\(r.surah) first=\(r.firstWord) notFound=\(r.notFound)")
            for w in r.words { print("  \(w.word) ok=\(String(describing: w.ok)) v=\(String(describing: w.verify)) \(w.notes.map { "\($0.rule):\($0.msg)" })") }
            i += 16000 * 12
        }
    }

    /// what the model heard, phrase by phrase (split at pauses ≥ 0.35 s), to read what the reader actually said
    func testHeardText() throws {
        let eng = try TasmeeEngine(resources: EngineTests.assets)
        let f = ProcessInfo.processInfo.environment["USER_WAV"] ?? "user_4.wav"
        let x = LearnerPresenceTests().readWav(URL(fileURLWithPath: "/Volumes/Ahmed ssd/quran/app/Tasmee/Data/demo/" + f))
        var rms: [Float] = []
        var i = 0
        while i + 320 <= x.count { var e: Float = 0; for v in x[i..<(i + 320)] { e += v * v }; rms.append((e / 320).squareRoot()); i += 320 }
        let q = rms.sorted()[rms.count / 10] * 3
        var start = 0, quiet = 0, k = 0
        while k < rms.count {
            if rms[k] < q { quiet += 1 } else { quiet = 0 }
            if (quiet == 18 && k - start > 40) || k == rms.count - 1 {
                let a = start * 320, z = min(x.count, (k + 1) * 320)
                if let h = eng.hear(Array(x[a..<z]), riwaya: .hafs) {
                    print(String(format: "HEARD %5.1f-%5.1f ", Double(a) / 16000, Double(z) / 16000) + h.script.string)
                }
                start = k
            }
            k += 1
        }
    }

    /// every saved session, checked whole against 59:1–3: what is flagged
    func testAllSessions() throws {
        let eng = try TasmeeEngine(resources: EngineTests.assets)
        let S = eng.db(.hafs).surah(59)!
        for f in (ProcessInfo.processInfo.environment["SESSIONS"]?.split(separator: ",").map(String.init) ?? ["user_59", "user_2", "user_3", "user_4", "user_5"]) {
            print("BEGIN \(f)")
            let x = LearnerPresenceTests().readWav(URL(fileURLWithPath: "/Volumes/Ahmed ssd/quran/app/Tasmee/Data/demo/\(f).wav"))
            let r = eng.check(x, surah: 59, near: S.ayahStart[0]..<S.ayahStart[3])
            print("SESSION \(f) flagged=\(r.words.filter { $0.ok == false }.map { "\($0.word):\($0.notes.map(\.rule))" })")
        }
    }

    func testSegment() throws {
        let eng = try TasmeeEngine(resources: EngineTests.assets)
        let env = ProcessInfo.processInfo.environment
        let x = LearnerPresenceTests().readWav(URL(fileURLWithPath: "/Volumes/Ahmed ssd/quran/app/Tasmee/Data/demo/" + (env["USER_WAV"] ?? "user_5.wav")))
        let a = Int(Double(env["SEG_A"] ?? "21.3")! * 16000), z = min(x.count, Int(Double(env["SEG_Z"] ?? "32.1")! * 16000))
        let S = eng.db(.hafs).surah(59)!
        let r = eng.check(Array(x[a..<z]), surah: 59, near: S.ayahStart[0]..<S.ayahStart[3])
        print("SEG first=\(r.firstWord) notFound=\(r.notFound)")
        for w in r.words { print("  \(w.word) ok=\(String(describing: w.ok)) v=\(String(describing: w.verify)) \(w.notes.map { "\($0.rule):\($0.msg)" }) dismissed=\(w.dismissed.map(\.rule))") }
    }

    func testUser59() throws {
        let eng = try TasmeeEngine(resources: EngineTests.assets)
        let x = LearnerPresenceTests().readWav(URL(fileURLWithPath: "/Volumes/Ahmed ssd/quran/app/Tasmee/Data/demo/user_59.wav"))
        let S = eng.db(.hafs).surah(59)!
        print("USER secs=\(x.count / 16000)")
        // the whole recording at once, then in pieces cut at pauses
        let r = eng.check(x, surah: 59, near: S.ayahStart[0]..<S.ayahStart[4])
        print("USER whole words=\(r.words.count) notFound=\(r.notFound)")
        for w in r.words { print("  \(w.word) ok=\(String(describing: w.ok)) v=\(String(describing: w.verify)) \(w.notes.map { "\($0.rule):\($0.msg)" })") }
    }
}
