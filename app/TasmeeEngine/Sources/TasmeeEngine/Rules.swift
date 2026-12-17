import Foundation

// Port of HisnLabs tajweed-v2 `imam.py` (Apache-2.0): the rule engine that compares the heard phonetic script with the
// expected one and writes per-word remarks. Kept line-for-line close to the Python so the two can be diffed; checked
// against Python goldens (Tests). Only the Arabic messages are kept.

public enum UnitKind: Int, Codable { case madd, qalqalah, ikhfa, iqlab, ghunnah, idghamGhunnah, idgham, shadda }

public struct Unit {
    public var s: Int, e: Int
    public var kind: UnitKind
    public var word: Int
    public var golden: Int
    public var allowed: Set<Int>
    public var rule: String
    public var char: UInt32
}

public struct Ref {
    public var words: [String]
    public var ph: PStr
    public var spans: [(Int, Int)]
    public var units: [Unit]
    public var index: [Int]
    public var stops: [Int] = []
    public var restarts: [Int] = [0]
    public var ends: [Int]
    public var riwaya: Riwaya = .hafs
}

public enum Riwaya: Int, Codable, CaseIterable { case hafs = 0, warsh = 1 }

public enum Severity: String, Codable { case jali, khafi, hint, hintKhafi = "hint_khafi" }

public struct Note: Codable, Equatable {
    public var rule: String
    public var severity: Severity
    public var expected: String
    public var heard: String
    public var heardCount: Int?   // madd: the counts heard
    public var pos: Int?
    public var msg: String

    public init(rule: String, severity: Severity, expected: String, heard: String, heardCount: Int? = nil, pos: Int? = nil, msg: String) {
        self.rule = rule; self.severity = severity; self.expected = expected; self.heard = heard
        self.heardCount = heardCount; self.pos = pos; self.msg = msg
    }
}

public struct WordResult: Codable {
    public var word: String
    public var index: Int
    public var stop: Bool
    public var ok: Bool?          // nil = not judged (the recording stopped inside it)
    public var notes: [Note]
    public var verify: Double?
    public var dismissed: [Note] = []
    public var t0: Double? = nil      // seconds into the audio where the word was heard (for replaying it)
    public var t1: Double? = nil
}

enum Imam {
    static let onset = 3
    static let timeSix = 8.3, timeFive = 7.0

    struct MaddInfo { let allowed: Set<Int>; let ar: String }
    static let madd: [String: MaddInfo] = [
        "NormalMaddRule": .init(allowed: [2], ar: "المد الطبيعي"),
        "MonfaselMaddRule": .init(allowed: [2, 4, 5], ar: "المد المنفصل"),
        "MottaselMaddRule": .init(allowed: [4, 5, 6], ar: "المد المتصل"),
        "MottaselMaddPauseRule": .init(allowed: [4, 5, 6], ar: "المد المتصل وقفا"),
        "LazemMaddRule": .init(allowed: [6], ar: "المد اللازم"),
        "AaredMaddRule": .init(allowed: [2, 4, 6], ar: "المد العارض للسكون"),
        "LeenMaddRule": .init(allowed: [2, 4, 6], ar: "مد اللين"),
        "BadalMadd": .init(allowed: [2], ar: "مد البدل"),
        "LeenHamzaMadd": .init(allowed: [4, 6], ar: "مد اللين المهموز"),
    ]
    static let warshGolden: [String: Int] = ["MonfaselMaddRule": 6, "MottaselMaddRule": 6, "MottaselMaddPauseRule": 6]

    static func counts(_ n: Int) -> String {
        let w = [2: "حركتان", 3: "ثلاث حركات", 4: "أربع حركات", 5: "خمس حركات", 6: "ست حركات"]
        return n == 0 ? "بلا مد" : (w[n] ?? "\(n) حركات")
    }
    static let vowelName: [UInt32: String] = [PH.fatha: "فتحة", PH.damma: "ضمة", PH.kasra: "كسرة"]
    static let vowelWith: [UInt32: String] = [PH.fatha: "بفتحة", PH.damma: "بضمة", PH.kasra: "بكسرة"]
    static let letterName: [UInt32: String] = {
        let names = ["ء": "الهمزة", "ب": "الباء", "ت": "التاء", "ث": "الثاء", "ج": "الجيم", "ح": "الحاء", "خ": "الخاء", "د": "الدال",
                     "ذ": "الذال", "ر": "الراء", "ز": "الزاي", "س": "السين", "ش": "الشين", "ص": "الصاد", "ض": "الضاد", "ط": "الطاء",
                     "ظ": "الظاء", "ع": "العين", "غ": "الغين", "ف": "الفاء", "ق": "القاف", "ك": "الكاف", "ل": "اللام", "م": "الميم",
                     "ن": "النون", "ه": "الهاء", "و": "الواو", "ي": "الياء"]
        return Dictionary(uniqueKeysWithValues: names.map { ($0.key.p[0], $0.value) })
    }()

    /// b[i] = position in the heard script that corresponds to position i of the expected one
    static func boundaries(_ ref: PStr, _ heard: PStr) -> [Int] {
        var b = [Int](repeating: 0, count: ref.count + 1)
        for op in Lev.opcodes(ref, heard) {
            for k in op.i1...op.i2 {
                if op.i2 > op.i1 {
                    let v = Double((k - op.i1) * (op.j2 - op.j1)) / Double(op.i2 - op.i1)
                    b[k] = op.j1 + Int(v.rounded(.toNearestOrEven))
                } else { b[k] = op.j1 }
            }
        }
        b[ref.count] = heard.count
        return b
    }

    /// the run of c in heard[a:b], grown over its neighbours
    static func run(_ heard: PStr, _ a: Int, _ b: Int, _ c: UInt32) -> (Int, Int, Int) {
        guard a < b, let k = (a..<min(b, heard.count)).first(where: { heard[$0] == c }) else { return (0, a, a) }
        var s = k, e = k
        while s > 0 && heard[s - 1] == c { s -= 1 }
        while e < heard.count && heard[e] == c { e += 1 }
        return (e - s, s, e)
    }

    static func dur(_ heard: PStr, _ times: [Double], _ s: Int, _ e: Int) -> Double {
        let a = (s > 0 && PH.harakat.contains(heard[s - 1])) ? times[s - 1] : times[s]
        return max(0, times[min(e, times.count - 1)] - a)
    }

    static func tempo(_ ref: Ref, _ heard: PStr, _ b: [Int], _ times: [Double]?) -> Double? {
        guard let times, times.count == heard.count + 1 else { return nil }
        let ends = Set(ref.ends.isEmpty ? [ref.words.count - 1] : ref.ends)
        var nat: [Double] = []
        for u in ref.units where u.kind == .madd && u.rule == "NormalMaddRule" && !ends.contains(u.word) {
            let (n, s, e) = run(heard, max(0, b[u.s] - 1), min(heard.count, b[u.e] + 1), u.char)
            if n >= 1 && n <= 3 { nat.append(dur(heard, times, s, e)) }
        }
        nat = nat.filter { $0 > 0.08 && $0 < 2.0 }
        guard nat.count >= 2 else { return nil }
        let srt = nat.sorted()
        return srt[srt.count / 2] / 2
    }

    static func wordAt(_ spans: [(Int, Int)], _ i: Int) -> Int {
        spans.firstIndex(where: { $0.0 <= i && i < $0.1 }) ?? (spans.count - 1)
    }

    static func listen(_ ref: Ref, _ heardIn: PStr, probs: [Double]?, minProb: Double, minProbJali: Double?, times: [Double]?) -> [WordResult] {
        let heard = heardIn.filter { $0 != 0x20 }
        let ph = ref.ph
        let b = boundaries(ph, heard)
        var notes = [[Note]](repeating: [], count: ref.words.count)
        var covered = [Bool](repeating: false, count: ph.count)
        var pos: Int? = nil
        var span = (0, 0)

        func unsure(_ hs: Int, _ he: Int, _ thr: Double? = nil) -> Bool {
            guard let probs, !probs.isEmpty else { return false }
            let lo = max(0, hs - 1), hi = min(probs.count, he + 1)
            guard lo < hi else { return false }
            return probs[lo..<hi].min()! < (thr ?? minProb)
        }
        let jaliThr = minProbJali ?? minProb

        func add(_ w: Int, _ rule: String, _ sev: Severity, _ exp: String, _ got: String, _ msg: String, heardCount: Int? = nil) {
            if unsure(span.0, span.1) { return }
            notes[w].append(Note(rule: rule, severity: sev, expected: exp, heard: got, heardCount: heardCount, pos: pos, msg: msg))
        }
        func moreNun(_ u: Unit, _ hs: Int, _ he: Int) -> Bool {
            let h = heard[max(0, hs - 2)..<min(he, heard.count)].filter { $0 == PH.noon }.count
            let r = ph[max(0, u.s - 2)..<u.e].filter { $0 == PH.noon }.count
            return h > r
        }
        func has(_ c: UInt32, _ lo: Int, _ hi: Int) -> Bool {
            let a = max(0, lo), z = min(heard.count, hi)
            return a < z && heard[a..<z].contains(c)
        }

        var maddSeen: [String: [(Int, Int)]] = [:]
        var maddOrder: [String] = []
        let unit = tempo(ref, heard, b, times)
        for u in ref.units {
            for x in u.s..<u.e { covered[x] = true }
            let hs = b[u.s], he = b[u.e]
            pos = u.s; span = (hs, he)
            switch u.kind {
            case .madd:
                var (n, rs, re) = run(heard, max(0, hs - 1), min(heard.count, he + 1), u.char)
                if u.rule.hasPrefix("Leen") && n > 0 { n += 1 }
                let sym = n
                var allowed = u.allowed
                if let unit, let times, n == 4 || n == 5 {
                    let tc = dur(heard, times, rs, re) / unit
                    n = tc >= timeSix ? 6 : tc >= timeFive ? 5 : 4
                    if ref.riwaya == .warsh && warshGolden[u.rule] != nil { allowed = [6] }
                }
                _ = (rs, re)
                let name = madd[u.rule]!.ar
                let near = allowed.sorted().min(by: { abs($0 - n) < abs($1 - n) })!
                if maddSeen[u.rule] == nil { maddOrder.append(u.rule) }
                maddSeen[u.rule, default: []].append((u.word, sym))
                if n == 0 && !u.rule.hasPrefix("Leen") {
                    add(u.word, u.rule, .jali, String(u.golden), "0", "\(name): المد محذوف", heardCount: 0)
                } else if abs(n - near) > 1 && !unsure(hs, he) {
                    let want = u.allowed.contains(u.golden) ? u.golden : near
                    notes[u.word].append(Note(rule: u.rule, severity: .khafi, expected: allowed.sorted().map(String.init).joined(separator: ","),
                                              heard: String(n), heardCount: n, pos: u.s, msg: "\(name): \(counts(n)) بدل \(counts(want))"))
                }
            case .qalqalah:
                if !has(PH.qalqalah, hs - 1, he + 1) {
                    let letter = u.s > 0 ? [ph[u.s - 1]].string : ""
                    add(u.word, "qalqalah", .khafi, "ڇ", "", "القلقلة غير ظاهرة على \(letter)")
                }
            case .ikhfa:
                let (n, _, _) = run(heard, hs, max(he, hs + 1), PH.ikhfa)
                if n == 0 && has(PH.noon, hs, he + 1) { add(u.word, "ikhfa", .khafi, String(u.golden), "0", "إخفاء: أظهرتَ النون، والصواب إخفاؤها مع الغنة") }
                else if n > 0 && n < u.golden - 1 { add(u.word, "ikhfa", .khafi, String(u.golden), String(n), "إخفاء: الغنة قصيرة") }
            case .iqlab:
                if !has(PH.iqlab, hs - 1, he + 1) { add(u.word, "iqlab", .khafi, String(u.golden), "0", "إقلاب: تُقلب النون ميمًا مخفاة مع الغنة") }
            case .ghunnah, .idghamGhunnah:
                let (n, _, _) = run(heard, max(0, hs - 1), min(heard.count, he + 1), u.char)
                if u.kind == .idghamGhunnah && u.char != PH.noon && moreNun(u, hs, he) {
                    add(u.word, "idgham", .khafi, String(u.golden), String(n), "إدغام: أظهرتَ النون، والصواب إدغامها في \([u.char].string)")
                } else if n < u.golden {
                    add(u.word, u.kind == .ghunnah ? "ghunnah" : "idgham_ghunnah", .khafi, String(u.golden), String(n),
                        u.kind == .ghunnah ? "الغنة ناقصة: أطِل الغنة حركتين" : "إدغام بغنة: الغنة ناقصة")
                }
            case .shadda, .idgham:
                let (n, _, _) = run(heard, max(0, hs - 1), min(heard.count, he + 1), u.char)
                if u.kind == .idgham && moreNun(u, hs, he) {
                    add(u.word, "idgham", .khafi, "2", String(n), "إدغام: أظهرتَ النون، والصواب إدغامها في \([u.char].string)")
                } else if n == 1 {
                    add(u.word, "shadda", .jali, "2", "1", "الشدة على \([u.char].string) غير ظاهرة")
                }
            }
        }

        // whatever the rules did not explain: other letters, other vowels, dropped or added sounds (clear mistakes)
        let okExtra: Set<UInt32> = PH.long.union([PH.qalqalah, PH.ikhfa, PH.iqlab, PH.noon, PH.meem])
        for op in Lev.opcodes(ph, heard) where op.tag != .equal {
            let exp = Array(ph[op.i1..<op.i2]), got = Array(heard[op.j1..<op.j2])
            if op.i2 > op.i1 && covered[op.i1..<op.i2].allSatisfy({ $0 }) && (got.isEmpty || Set(got).isSubset(of: Set(exp).union(okExtra))) { continue }
            if op.tag == .insert && ref.units.contains(where: { $0.kind == .madd && $0.s <= op.i1 && op.i1 <= $0.e && Set(got).isSubset(of: [$0.char]) }) { continue }
            if ref.riwaya == .warsh && (op.tag == .insert || op.tag == .replace) && got.contains(PH.hamza)
                && Set(stripLen(got)).isSubset(of: PH.harakat.union([PH.hamza])) { continue }
            let w = wordAt(ref.spans, op.i1)
            pos = op.i1; span = (op.j1, op.j2)
            if op.i1 < onset { continue }
            let eCore = stripLen(exp), gCore = stripLen(got)
            if eCore == gCore { continue }
            if unsure(op.j1, op.j2, jaliThr) { continue }
            if op.tag == .replace && eCore.count == 1 && gCore.count == 1 && PH.harakat.contains(eCore[0]) && PH.harakat.contains(gCore[0]) {
                // name the letter the vowel sits on: «العين: قرأتها بفتحة، والصواب كسرة»
                var k = op.i1 - 1
                while k >= 0 && (PH.harakat.contains(ph[k]) || PH.long.contains(ph[k])) { k -= 1 }
                let on = k >= 0 ? letterName[ph[k]].map { "\($0): " } ?? "" : ""
                notes[w].append(Note(rule: "vowel", severity: .jali, expected: exp.string, heard: got.string, pos: op.i1,
                                     msg: "\(on)قرأتها \(vowelWith[gCore[0]]!)، والصواب \(vowelName[eCore[0]]!)"))
            } else if op.tag == .replace {
                add(w, "letter", .jali, exp.string, got.string, "نطقتَ \(got.string) بدل \(exp.string)")
            } else if op.tag == .delete {
                if exp.count == 1 && Set(exp).isSubset(of: PH.long.union(PH.harakat)) { continue }
                add(w, "dropped", .jali, exp.string, "", "سقط حرف: \(exp.string)")
            } else if op.tag == .insert {
                if op.i1 == 0 || op.i1 == ph.count { continue }
                if Set(got).isSubset(of: PH.long) {
                    if got.count >= 2 { add(w, "madd_added", .khafi, "", got.string, "مد زائد في غير موضعه") }
                    continue
                }
                if got.count == 1 && PH.harakat.contains(got[0]) { continue }
                add(w, "added", .jali, "", got.string, "زيادة: \(got.string)")
            }
        }

        // a word said as another word: most of its letters are not the ones written. That is one mistake, the word,
        // not a list of letters (vowels and lengthening are left out of the count: they are not what makes a word another)
        func core(_ x: PStr) -> PStr { x.filter { !PH.harakat.contains($0) && !PH.stripMarks.contains($0) } }
        for (k, (a, z)) in ref.spans.enumerated() where z > a && b[z] > b[a] {
            guard notes[k].contains(where: { $0.severity == .jali && ["letter", "dropped", "added"].contains($0.rule) }) else { continue }
            let e = core(Array(ph[a..<z])), g = core(Array(heard[b[a]..<b[z]]))
            let d = Lev.distance(e, g)
            guard e.count >= 2, !g.isEmpty, d >= 2, d * 2 >= max(e.count, g.count) else { continue }
            notes[k] = [Note(rule: "other_word", severity: .jali, expected: Array(ph[a..<z]).string,
                             heard: Array(heard[b[a]..<b[z]]).string, pos: a, msg: "قرأتَ كلمة أخرى مكان هذه الكلمة")]
        }

        // a word whose sounds are (almost) all missing was skipped
        for (k, (a, z)) in ref.spans.enumerated() where z > a && b[z] - b[a] <= max(0, (z - a) / 4) {
            notes[k] = [Note(rule: "word", severity: .jali, expected: Array(ph[a..<z]).string,
                             heard: Array(heard[b[a]..<b[z]]).string, pos: a, msg: "لم تُقرأ هذه الكلمة")]
        }

        // the same kind of madd must keep the same length through the recitation
        for rule in maddOrder where ["MonfaselMaddRule", "MottaselMaddRule", "AaredMaddRule", "BadalMadd"].contains(rule) {
            let seen = maddSeen[rule]!
            guard seen.count >= 2 else { continue }
            let lens = seen.map(\.1).filter { $0 != 0 }
            guard !lens.isEmpty, lens.max()! - lens.min()! >= 2 else { continue }
            let mean = (Double(lens.reduce(0, +)) / Double(lens.count)).rounded(.toNearestOrEven)
            var best = seen[0]
            for x in seen where abs(Double(x.1) - mean) > abs(Double(best.1) - mean) { best = x }
            notes[best.0].append(Note(rule: rule + ":uneven", severity: .khafi, expected: "same", heard: lens.map(String.init).joined(separator: ","),
                                      pos: nil, msg: "\(madd[rule]!.ar): سوِّ بين المدود (\(lens.map(String.init).joined(separator: " / ")))"))
        }

        let idx = ref.index.isEmpty ? Array(0..<ref.words.count) : ref.index
        let stops = Set(ref.ends.dropLast())
        return ref.words.enumerated().map { k, w in
            var r = WordResult(word: w, index: idx[k], stop: stops.contains(k), ok: notes[k].isEmpty, notes: notes[k], verify: nil)
            if let times, times.count == heard.count + 1, k < ref.spans.count {
                let (a, z) = ref.spans[k]
                let hs = b[a], he = b[z]
                if he > hs, hs < times.count { r.t0 = times[hs]; r.t1 = times[min(he, times.count - 1)] }
            }
            return r
        }
    }

    /// imam._join: one Ref out of several breaths, (Ref, first passage index) in the order recited
    static func join(_ parts: [(Ref, Int)]) -> Ref {
        var words: [String] = [], ph: PStr = [], spans: [(Int, Int)] = [], units: [Unit] = [], index: [Int] = []
        for (r, a) in parts {
            let o = ph.count, w0 = words.count
            words += r.words
            index += (0..<r.words.count).map { a + $0 }
            spans += r.spans.map { ($0.0 + o, $0.1 + o) }
            units += r.units.map { var u = $0; u.s += o; u.e += o; u.word += w0; return u }
            ph += r.ph
        }
        var ends: [Int] = [], k = 0
        for (r, _) in parts { k += r.words.count; ends.append(k - 1) }
        return Ref(words: words, ph: ph, spans: spans, units: units, index: index,
                   stops: ends.dropLast().map { index[$0] }, restarts: parts.map(\.1), ends: ends, riwaya: parts.first?.0.riwaya ?? .hafs)
    }
}

extension Ref {
    /// the same passage without some of its words (the ones the reader passed over); nil when a whole breath would go
    func removing(_ drop: Set<Int>) -> Ref? {
        guard !drop.isEmpty else { return self }
        let idx = index.isEmpty ? Array(0..<words.count) : index
        var gone = [Bool](repeating: false, count: ph.count)
        for k in drop where k < spans.count { for x in spans[k].0..<max(spans[k].0, spans[k].1) { gone[x] = true } }
        var newPos = [Int](repeating: 0, count: ph.count + 1)
        var n = 0
        for x in 0..<ph.count { newPos[x] = n; if !gone[x] { n += 1 } }
        newPos[ph.count] = n
        var newW = [Int](repeating: -1, count: words.count), w = 0
        for k in 0..<words.count where !drop.contains(k) { newW[k] = w; w += 1 }
        var r = Ref(words: [], ph: [], spans: [], units: [], index: [], restarts: restarts, ends: [], riwaya: riwaya)
        for k in 0..<words.count where !drop.contains(k) {
            r.words.append(words[k]); r.index.append(idx[k])
            r.spans.append((newPos[spans[k].0], newPos[spans[k].1]))
        }
        r.ph = ph.enumerated().filter { !gone[$0.offset] }.map(\.element)
        r.units = units.compactMap { u in
            guard !drop.contains(u.word) else { return nil }
            var v = u; v.s = newPos[u.s]; v.e = newPos[u.e]; v.word = newW[u.word]; return v
        }
        var last = -1
        for e in ends {
            let kept = (0...e).filter { !drop.contains($0) }.count - 1
            guard kept > last else { return nil }
            r.ends.append(kept); last = kept
        }
        r.stops = r.ends.dropLast().map { r.index[$0] }
        return r
    }
}
