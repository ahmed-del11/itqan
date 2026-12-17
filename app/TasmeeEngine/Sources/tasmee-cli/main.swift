import Foundation
import TasmeeEngine

func readF32(_ path: String) -> [Float] {
    let d = try! Data(contentsOf: URL(fileURLWithPath: path))
    return d.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
}

let args = CommandLine.arguments
let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
let assets = root.deletingLastPathComponent().appendingPathComponent("build_assets")
let golden = root.appendingPathComponent("Tests/golden").path

if args.count > 1 && args[1] == "net" {
    let audio = readF32(golden + "/husary_audio_padded.f32")
    let melRef = readF32(golden + "/husary_mel.f32")
    let lpRef = readF32(golden + "/husary_lp.f32")
    let fe = MelFrontEnd()
    var t0 = Date()
    let (mel, T0) = fe.logMel(audio)
    let T = T0 / 2 * 2
    // mel is [80 × T0]; compare the first T columns
    var md: Float = 0
    for c in 0..<80 { for t in 0..<T { md = max(md, abs(mel[c * T0 + t] - melRef[c * T + t])) } }
    print("mel ms", Int(Date().timeIntervalSince(t0) * 1000), "T", T, "max |Δmel|", md)
    var m2 = [Float](repeating: 0, count: 80 * T)
    for c in 0..<80 { for t in 0..<T { m2[c * T + t] = mel[c * T0 + t] } }
    let net = try! TajweedNet(weights: assets.appendingPathComponent("tajweed.f16"), index: assets.appendingPathComponent("tajweed.json"))
    t0 = Date()
    let lp = net.logProbs(mel: m2, T: T, riwaya: 0)
    let ms = Date().timeIntervalSince(t0) * 1000
    var d: Float = 0, agree = 0
    let n = lp.count / 43
    for t in 0..<n {
        var a1 = 0, a2 = 0
        for j in 0..<43 {
            d = max(d, abs(lp[t * 43 + j] - lpRef[t * 43 + j]))
            if lp[t * 43 + j] > lp[t * 43 + a1] { a1 = j }
            if lpRef[t * 43 + j] > lpRef[t * 43 + a2] { a2 = j }
        }
        agree += a1 == a2 ? 1 : 0
    }
    print("net ms", Int(ms), "frames", n, "max |Δlogprob|", d, "argmax agree", agree, "/", n)
}

func loadWav(_ path: String) -> [Float] {
    // 16-bit PCM wav (16 kHz mono), header parsed for the data chunk
    let d = try! Data(contentsOf: URL(fileURLWithPath: path))
    var i = 12, out: [Float] = []
    var channels = 1
    while i + 8 <= d.count {
        let id = String(decoding: d[i..<(i + 4)], as: UTF8.self)
        let size = Int(d[i + 4]) | Int(d[i + 5]) << 8 | Int(d[i + 6]) << 16 | Int(d[i + 7]) << 24
        if id == "fmt " { channels = Int(d[i + 10]) | Int(d[i + 11]) << 8 }
        if id == "data" {
            let n = min(size, d.count - i - 8) / 2
            d.withUnsafeBytes { raw in
                let p = raw.baseAddress!.advanced(by: i + 8).assumingMemoryBound(to: Int16.self)
                out = (0..<(n / channels)).map { f in
                    var s: Float = 0
                    for c in 0..<channels { s += Float(Int16(littleEndian: p[f * channels + c])) }
                    return s / Float(channels) / 32768
                }
            }
            break
        }
        i += 8 + size + (size & 1)
    }
    return out
}

if args.count > 1 && args[1] == "goldens" {
    let proto = root.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("prototype")
    let cases = try! JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: golden + "/check_goldens.json"))) as! [[String: Any]]
    let eng = try! TasmeeEngine(resources: assets)
    var wordsTot = 0, okAgree = 0, ruleAgree = 0, heardSame = 0, foundAgree = 0, foundTot = 0, mismatchAgree = 0
    var times: [Double] = []
    var shown = 0
    var msSum: [String: Double] = [:]
    for c in cases {
        let path = proto.appendingPathComponent(c["file"] as! String).path
        let audio = loadWav(path)
        let free = (c["mode"] as! String) == "free"
        let s = c["surah"] as? Int, a = c["ayah"] as? Int
        let t0 = Date()
        let r = eng.check(audio, surah: free ? nil : s, ayah: free ? nil : a)
        times.append(Date().timeIntervalSince(t0) * 1000)
        for (k, v) in r.ms { msSum[k, default: 0] += v }
        let info = c["info"] as! [String: Any]
        if r.heard == (c["heard"] as! String) { heardSame += 1 }
        if !free { mismatchAgree += ((info["mismatch"] as? Bool) ?? false) == r.mismatch ? 1 : 0 }
        let pw = c["words"] as! [[String: Any]]
        if free {
            foundTot += 1
            if pw.count == r.words.count && zip(pw, r.words).allSatisfy({ ($0["w"] as! String) == $1.word }) { foundAgree += 1 }
            else if shown < 6 { shown += 1; print("FREE DIFF", c["file"]!, "py:", pw.map { $0["w"] as! String }.joined(separator: " "), "| swift:", r.words.map(\.word).joined(separator: " "), r.notFound) }
            continue
        }
        guard pw.count == r.words.count else { if shown < 12 { shown += 1; print("COUNT DIFF", c["file"]!, pw.count, r.words.count) }; continue }
        for (p, w) in zip(pw, r.words) {
            wordsTot += 1
            if (p["ok"] as? Bool) == w.ok { okAgree += 1 }
            let pr = (p["rules"] as! [String]), sr = w.notes.map(\.rule)
            if pr == sr { ruleAgree += 1 } else if shown < 25 { shown += 1; print("RULE DIFF", c["file"]!, w.word, "py", pr, "swift", sr, "verify py", p["verify"] ?? "-", "swift", w.verify ?? -1) }
        }
    }
    print("cases", cases.count, "heard identical", heardSame)
    print("expected mode words", wordsTot, "ok agree", okAgree, "rules agree", ruleAgree, "mismatch agree", mismatchAgree)
    print("free mode same passage", foundAgree, "/", foundTot)
    let srt = times.sorted()
    print("median ms per check", srt[srt.count / 2], "p90", srt[srt.count * 9 / 10])
    print("mean ms:", msSum.mapValues { Int($0 / Double(cases.count)) })
}

if args.count > 4 && args[1] == "near" {
    let eng = try! TasmeeEngine(resources: assets)
    let a = loadWav(args[2])
    let s = Int(args[3])!, g0 = Int(args[4])!, g1 = Int(args[5])!
    let r = eng.check(a, surah: s, near: g0..<g1, level: args.count > 6 ? .tajweed : .basic)
    print("heard", r.heard, "surah", r.surah, "first", r.firstWord, "notFound", r.notFound, "found", r.found as Any)
    for w in r.words { print(w.index, w.word, w.ok as Any, w.notes.map { "\($0.rule):\($0.msg)" }, "dismissed", w.dismissed.map(\.msg), "v", w.verify ?? -1) }
}
