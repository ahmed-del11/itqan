import XCTest
@testable import TasmeeEngine

final class EngineTests: XCTestCase {
    static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    static let golden = root.appendingPathComponent("golden")
    static let assets = root.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("build_assets")

    /// the rule engine reads Levenshtein opcodes; they must equal python-Levenshtein's, tie-breaks included
    func testOpcodesMatchPython() throws {
        let pairs = try JSONSerialization.jsonObject(with: Data(contentsOf: Self.golden.appendingPathComponent("lev_pairs.json"))) as! [[String: Any]]
        for p in pairs {
            let a = (p["a"] as! String).p, b = (p["b"] as! String).p
            let want = (p["ops"] as! [[Any]]).map { "\($0[0]) \($0[1]) \($0[2]) \($0[3]) \($0[4])" }
            let got = Lev.opcodes(a, b).map { "\($0.tag.rawValue) \($0.i1) \($0.i2) \($0.j1) \($0.j2)" }
            XCTAssertEqual(got, want, "\(p["a"]!) → \(p["b"]!)")
        }
    }

    /// the network on a sheikh's ayah: every frame's best symbol equals ONNX fp32
    func testNetworkMatchesONNX() throws {
        let f = { (n: String) -> [Float] in try! Data(contentsOf: Self.golden.appendingPathComponent(n)).withUnsafeBytes { Array($0.bindMemory(to: Float.self)) } }
        let audio = f("husary_audio_padded.f32"), ref = f("husary_lp.f32")
        let (mel, T0) = MelFrontEnd().logMel(audio)
        let T = T0 / 2 * 2
        var m2 = [Float](repeating: 0, count: 80 * T)
        for c in 0..<80 { for t in 0..<T { m2[c * T + t] = mel[c * T0 + t] } }
        let net = try TajweedNet(weights: Self.assets.appendingPathComponent("tajweed.f16"), index: Self.assets.appendingPathComponent("tajweed.json"))
        let lp = net.logProbs(mel: m2, T: T, riwaya: 0)
        XCTAssertEqual(lp.count, ref.count)
        var agree = 0
        for t in 0..<(lp.count / 43) {
            let a = (0..<43).max { lp[t * 43 + $0] < lp[t * 43 + $1] }!, b = (0..<43).max { ref[t * 43 + $0] < ref[t * 43 + $1] }!
            agree += a == b ? 1 : 0
        }
        XCTAssertEqual(agree, lp.count / 43)
    }

    /// a sheikh's correct recitation of 1:2 gets no remark; the same audio checked against 1:5 is "not this ayah"
    func testCheckSheikh() throws {
        let eng = try TasmeeEngine(resources: Self.assets)
        let audio = try Data(contentsOf: Self.golden.appendingPathComponent("husary_audio_padded.f32")).withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        let lead = 6400
        let x = Array(audio[lead..<(audio.count - lead)])
        let r = eng.check(x, surah: 1, ayah: 2)
        XCTAssertFalse(r.mismatch)
        XCTAssertEqual(r.words.count, 4)
        XCTAssertTrue(r.words.allSatisfy { $0.ok != false }, "\(r.words.map { ($0.word, $0.notes.map(\.msg)) })")
        XCTAssertTrue(eng.check(x, surah: 1, ayah: 5).mismatch)
        let free = eng.check(x)
        XCTAssertEqual(free.surah, 1)
    }
}
