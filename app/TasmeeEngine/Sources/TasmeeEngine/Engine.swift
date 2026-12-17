import Foundation

/// The whole checker (port of prototype/engine.py `check`): audio → heard phonetic script → passage → breaths →
/// rule remarks → second opinion → softening → strictness level.
public final class TasmeeEngine {
    public static let sr = 16000
    static let lead = Int(Double(sr) * 0.4)
    static let sameAyahMinSim = 0.5, cutMarginS = 0.25, maxAyatPerCheck = 12, maxSegmentSteps = 12
    static let presentMargin = 10.0, readPerLetter = -5.0
    /// a short word (≤ 5 sounds: أن، في، من، لا) fits weakly either way: it counts as passed over only when clearly absent
    static let shortSpan = 5, shortPresentMargin = 25.0
    /// nats by which the written word must fit worse than what was heard before a word read without clear remarks is checked for a swap
    static let swapDelta = 20.0
    func skipMargin(_ ref: Ref, _ k: Int) -> Double {
        k < ref.spans.count && ref.spans[k].1 - ref.spans[k].0 <= Self.shortSpan ? Self.shortPresentMargin : Self.presentMargin
    }
    static let lazemMin = 4, openerMaxDist = 0.3, minStopGapS = 0.18, verifyMargin = 7.0, onsetMadd = 5
    /// basic level: a letter or vowel remark stands only when the model is this sure (nats). On learners' voices the
    /// network mishears single letters in about a quarter of correctly read words, and its confidence on those overlaps
    /// real mistakes up to ~p90 (eval_iqra: correct p90 52.9, mistakes median 23.5): only the clearest stay
    static let basicVerifyMargin = 45.0
    static let istiadha = "ءَعُۥۥذُبِللَااهِمِنَششَيطَاانِررَجِۦۦۦۦم".p

    public enum Level: String, CaseIterable, Codable { case basic, tajweed }

    public struct Heard {
        public var script: PStr
        public var probs: [Double]
        public var times: [Double]      // per symbol (s), + the end of the last one
        var lp: [Float]                 // [frames × 43]
        var step: Double
        public var melMs: Double, netMs: Double
    }

    public struct Result {
        public var words: [WordResult] = []
        public var heard: String = ""
        public var silent = false, mismatch = false, notFound = false, cut = false, istiadha = false, basmala = false
        public var similarity: Double?
        public var found: (surah: Int, ayahStart: Int, ayahEnd: Int, wordStart: Int)?
        /// the passage judged: surah + global word index of the first word
        public var surah: Int = 0
        public var firstWord: Int = 0
        public var ms: [String: Double] = [:]
    }

    let mel = MelFrontEnd()
    let net: TajweedNet
    public let hafs: ExpectedDB
    public let warsh: ExpectedDB?
    public let search: QuranSearch
    let phonemes: [UInt32]

    /// resources: directory with tajweed.f16/.json, expected/, expected_warsh/, search_ref.txt, search_index.u16,
    /// phoneme_groups.json, phonemes.json
    public init(resources r: URL) throws {
        net = try TajweedNet(weights: r.appendingPathComponent("tajweed.f16"), index: r.appendingPathComponent("tajweed.json"))
        hafs = ExpectedDB(directory: r.appendingPathComponent("expected"), riwaya: .hafs)
        let w = r.appendingPathComponent("expected_warsh")
        warsh = FileManager.default.fileExists(atPath: w.path) ? ExpectedDB(directory: w, riwaya: .warsh) : nil
        search = try QuranSearch(refURL: r.appendingPathComponent("search_ref.txt"), indexURL: r.appendingPathComponent("search_index.u16"),
                                 groupsURL: r.appendingPathComponent("phoneme_groups.json"))
        let ph = try JSONSerialization.jsonObject(with: Data(contentsOf: r.appendingPathComponent("phonemes.json"))) as! [String]
        phonemes = ph.map { $0.p[0] }
    }

    public func db(_ r: Riwaya) -> ExpectedDB { r == .warsh ? (warsh ?? hafs) : hafs }

    // MARK: hearing

    /// a phone mic records raw and quiet: bring the voice (its loud 20 ms frames, not the pauses) to the level the
    /// network was trained on, so how loud the reader was never changes the verdict
    static func levelled(_ x: [Float]) -> [Float] {
        let w = 320
        guard x.count >= w * 5 else { return x }
        var rms: [Float] = []
        var peak: Float = 0
        var i = 0
        while i + w <= x.count {
            var e: Float = 0
            for v in x[i..<(i + w)] { e += v * v; peak = max(peak, abs(v)) }
            rms.append((e / Float(w)).squareRoot()); i += w
        }
        rms.sort()
        let p90 = rms[rms.count * 9 / 10]
        guard p90 > 1e-5 else { return x }
        let g = min(40, max(0.5, 0.08 / p90), 0.98 / max(peak, 1e-6))
        return abs(g - 1) < 0.1 ? x : x.map { $0 * g }
    }

    public func hear(_ audio: [Float], riwaya: Riwaya) -> Heard? {
        let t0 = Date()
        var a = [Float](repeating: 0, count: Self.lead)
        a += Self.levelled(audio)
        a += [Float](repeating: 0, count: Self.lead)
        let (m, T0) = mel.logMel(a)
        let T = min(3000, T0 / 2 * 2)
        guard T >= 2 else { return nil }
        var m2 = [Float](repeating: 0, count: 80 * T)
        for c in 0..<80 { for t in 0..<T { m2[c * T + t] = m[c * T0 + t] } }
        let t1 = Date()
        let lp = net.logProbs(mel: m2, T: T, riwaya: riwaya.rawValue)
        let t2 = Date()
        let F = lp.count / 43
        let step = Double(a.count) / Double(Self.sr) / Double(F)
        var out: PStr = [], probs: [Double] = [], times: [Double] = []
        var prev = 0, last = -1
        let leadS = Double(Self.lead) / Double(Self.sr)
        for t in 0..<F {
            var best = 0
            for j in 1..<43 where lp[t * 43 + j] > lp[t * 43 + best] { best = j }
            if best != 0 { last = t }
            if best != prev && best != 0 {
                out.append(phonemes[best - 1])
                probs.append(Double(exp(lp[t * 43 + best])))
                times.append((Double(t) + 0.5) * step - leadS)
            }
            prev = best
        }
        times.append(last >= 0 ? Double(last + 1) * step - leadS : 0)
        return Heard(script: out, probs: probs, times: times, lp: lp, step: step,
                     melMs: t1.timeIntervalSince(t0) * 1000, netMs: t2.timeIntervalSince(t1) * 1000)
    }

    // MARK: check

    /// surah + ayah given: check against that ayah (words nil = whole ayah). surah nil: free recitation.
    public func check(_ audio: [Float], surah: Int? = nil, ayah: Int? = nil, near: Range<Int>? = nil, expect: Int? = nil, riwaya: Riwaya = .hafs, level: Level = .basic) -> Result {
        var R = Result()
        guard var h = hear(audio, riwaya: riwaya), !h.script.isEmpty else { R.silent = true; return R }
        R.ms["mel"] = h.melMs; R.ms["net"] = h.netMs
        let t0 = Date()
        let D = db(riwaya)
        // an opening isti'adha (and a basmala before a surah that isn't al-Fatiha) is not part of the ayah
        R.istiadha = stripOpener(&h, Self.istiadha)
        let isBasmala = surah == 1 && ayah == 1
        if !isBasmala, let f = D.surah(1) {
            R.basmala = stripOpener(&h, f.ref(0, f.ayat[0].count).ph)
        }
        var passage: (ExpectedDB.Surah, Int, Int)? = nil   // surah, first global word, end global word
        if let s = surah, let w = near, let S = D.surah(s) {
            // the reader is on this stretch of the mushaf: find what was recited inside it
            let lo = max(0, w.lowerBound), hi = min(S.words.count, w.upperBound)
            if lo < hi, let (a, b) = locate(h.script, in: S, lo, hi, prefer: expect) { passage = (S, a, b) }
            // the reader went back or skipped ahead inside the same surah: look through the whole surah, but only
            // accept a close match. Never leave the surah from here: a similar ayah elsewhere is not where they are.
            if passage == nil, let (a, b) = locate(h.script, in: S, 0, S.words.count, maxError: 0.25) { passage = (S, a, b) }
            if passage == nil { R.notFound = true; R.heard = h.script.string; return R }
        }
        if passage == nil, near == nil, let s = surah, let a = ayah, let S = D.surah(s), a >= 1, a <= S.ayahCount {
            let g0 = S.ayahStart[a - 1], g1 = S.ayahStart[a]
            R.similarity = search.similarity(h.script, S.ref(g0, g1).ph)
            if R.similarity! < Self.sameAyahMinSim { R.mismatch = true } else { passage = (S, g0, g1) }
        }
        if passage == nil {
            guard let hit = search.find(h.script), let S = D.surah(hit.sura), hit.ayaEnd - hit.ayaStart < Self.maxAyatPerCheck else {
                R.notFound = true; R.heard = h.script.string; return R
            }
            let g0 = S.global(ayah: hit.ayaStart, word: hit.wordStart)
            let g1 = min(S.words.count, S.global(ayah: hit.ayaEnd, word: hit.wordEnd) + 1)
            passage = (S, g0, g1)
            R.found = (hit.sura, hit.ayaStart, hit.ayaEnd, hit.wordStart)
        }
        let (S, g0start, g1) = passage!
        var g0 = g0start
        R.surah = S.number; R.firstWord = g0
        R.ms["search"] = Date().timeIntervalSince(t0) * 1000
        let pause = PauseFinder(audio)
        var ref = segment(S, g0, g1, h, pause)
        var res = Imam.listen(ref, h.script, probs: h.probs, minProb: 0.3, minProbJali: 0.7, times: h.times)
        // a word the reader passed over: matched letter by letter, its sounds smear over the words beside it and
        // they look wrong too. Find the words whose removal explains the mismatch, and judge the rest without them.
        var skipped = passOver(ref, h, res)
        // a word passed over next to the edge of the breath makes the match stop short of the edge word (which then
        // looks misread). When an edge word is wrong, try one word more on that side, and keep it only if it shows a skip.
        if skipped.isEmpty, near != nil, let f = res.first, let l = res.last, f.ok == false || l.ok == false {
            let a2 = f.ok == false ? max(0, g0 - 1) : g0, b2 = l.ok == false ? min(S.words.count, g1 + 1) : g1
            if a2 != g0 || b2 != g1 {
                let ref2 = segment(S, a2, b2, h, pause)
                let res2 = Imam.listen(ref2, h.script, probs: h.probs, minProb: 0.3, minProbJali: 0.7, times: h.times)
                let sk2 = passOver(ref2, h, res2)
                if !sk2.isEmpty { ref = ref2; res = res2; skipped = sk2; g0 = a2; R.firstWord = a2 }
            }
        }
        let full = ref
        if !skipped.isEmpty, let r2 = ref.removing(Set(skipped)) {
            ref = r2
            res = Imam.listen(ref, h.script, probs: h.probs, minProb: 0.3, minProbJali: 0.7, times: h.times)
        }
        // a held lazim madd is written as 4 counts and الٓمٓ / يسٓ have no natural madd to time it: 4+ passes
        for i in res.indices {
            res[i].notes.removeAll { $0.rule == "LazemMaddRule" && ($0.heardCount ?? 0) >= Self.lazemMin && ($0.heardCount ?? 0) < 6 }
            res[i].ok = res[i].notes.isEmpty
        }
        verify(ref, h, &res, margin: level == .basic ? Self.basicVerifyMargin : Self.verifyMargin, strict: level == .basic)
        // "not read" gets a second opinion too: does the audio fit better with this word in it than without?
        // (letter matching can give a word read in full too few letters, and then it looks skipped)
        if res.contains(where: { $0.notes.contains { $0.rule == "word" } }) {
            let b = Imam.boundaries(ref.ph, h.script.filter { $0 != 0x20 })
            let heard = h.script.filter { $0 != 0x20 }
            for k in res.indices where k < ref.spans.count && res[k].notes.contains(where: { $0.rule == "word" }) {
                let p = presence(ref, h, b, k)
                let letters = ProcessInfo.processInfo.environment["TASMEE_NO_LP2"] == nil && lettersPresent(ref, heard, b, k)
                guard letters || p.present < skipMargin(ref, k) else { continue }      // nothing there: passed over
                let old = res[k].notes.filter { $0.rule == "word" }
                res[k].notes.removeAll { $0.rule == "word" }
                if ProcessInfo.processInfo.environment["TASMEE_DEBUG"] != nil { print("presence \(S.words[g0 + k]) present=\(p.present) perLetter=\(p.perLetter)") }
                // a short word (أن، في، من…) has too few sounds for its fit to say which word it was: only a clear
                // skip counts, anything heard there is taken as the word itself
                let short = ref.spans[k].1 - ref.spans[k].0 <= Self.shortSpan
                if short || letters || p.perLetter <= Self.readPerLetter {            // the written word: read
                    res[k].dismissed += old
                } else {                                                     // something else was said there
                    let (a, z) = ref.spans[k]
                    res[k].notes.append(Note(rule: "other_word", severity: .jali, expected: Array(ref.ph[a..<z]).string,
                                             heard: Array(heard[min(heard.count, b[a])..<min(heard.count, max(b[a], b[z]))]).string,
                                             pos: a, msg: "قرأتَ كلمة أخرى مكان هذه الكلمة"))
                }
                res[k].ok = res[k].notes.isEmpty
            }
        }
        if R.found != nil || near != nil {  // the reciter stopped here; later words are not omissions
            while let l = res.last, l.notes.map(\.rule) == ["word"] { res.removeLast() }
        }
        if !res.isEmpty, let lastT = h.times.last, Double(audio.count) / Double(Self.sr) - lastT < Self.cutMarginS {
            R.cut = true
            res[res.count - 1].ok = nil; res[res.count - 1].notes = []
        }
        soften(ref, &res)
        if ref.words.count < full.words.count {
            let idx = full.index.isEmpty ? Array(0..<full.words.count) : full.index
            for k in skipped.sorted() where k < res.count {   // a word passed over before the last one heard
                let (a, z) = full.spans[k]
                res.insert(WordResult(word: full.words[k], index: idx[k], stop: false, ok: false,
                                      notes: [Note(rule: "word", severity: .jali, expected: Array(full.ph[a..<z]).string, heard: "", pos: a, msg: "لم تُقرأ هذه الكلمة")],
                                      verify: nil), at: k)
            }
        }
        name(&res, in: S, near: g0)
        if near != nil {  // the reciter started here; earlier words are not omissions
            while let f = res.first, f.notes.map(\.rule) == ["word"] { res.removeFirst() }
        }
        // the breath ends with a word "not read" and then "another word": the reader said another word in place of
        // the first and stopped there; the second was never reached
        if R.found != nil || near != nil, res.count >= 2, let l = res.last, l.notes.map(\.rule) == ["other_word"],
           let w = res[res.count - 2].notes.first, res[res.count - 2].notes.count == 1, w.rule == "word" {
            var n = l.notes[0]
            n.expected = w.expected; n.pos = w.pos
            res[res.count - 2].notes = [n]
            res.removeLast()
        }
        let keep: Set<Severity> = level == .basic ? [.jali, .hint, .hintKhafi] : [.jali, .khafi, .hint, .hintKhafi]
        for i in res.indices where res[i].ok != nil {
            res[i].notes = res[i].notes.filter { keep.contains($0.severity) }
            if level == .tajweed { for k in res[i].notes.indices where res[i].notes[k].severity == .hintKhafi { res[i].notes[k].severity = .khafi } }
            res[i].ok = !res[i].notes.contains { $0.severity == .jali || $0.severity == .khafi }
        }
        R.words = res
        R.heard = h.script.string
        R.ms["rules"] = Date().timeIntervalSince(t0) * 1000
        return R
    }

    // MARK: pieces

    /// positions in ref of words the reader passed over: dropping such a word from the passage removes most of the
    /// distance between what is written and what was heard (a word read, even badly, only adds to it when dropped)
    func passOver(_ ref: Ref, _ h: Heard, _ res: [WordResult]) -> [Int] {
        let heard = h.script.filter { $0 != 0x20 }
        var bad = res.indices.filter { res[$0].ok == false && res[$0].notes.contains { $0.severity == .jali } }
        guard !bad.isEmpty, bad.count <= 12, ref.words.count >= 2 else { return [] }
        let b = Imam.boundaries(ref.ph, heard)
        if ProcessInfo.processInfo.environment["TASMEE_NO_LP"] == nil { bad.removeAll { lettersPresent(ref, heard, b, $0) } }
        bad.removeAll { let p = presence(ref, h, b, $0).present; if ProcessInfo.processInfo.environment["TASMEE_DEBUG"] != nil { print("passover k=\($0) present=\(p)") }; return p < skipMargin(ref, $0) }   // something was said there: not passed over
        var drop: [Int] = []
        var d0 = Lev.distance(ref.ph, heard)
        for _ in 0..<3 {
            var best: (gain: Int, k: Int, d: Int)? = nil
            for k in bad where !drop.contains(k) {
                let (a, z) = ref.spans[k]
                guard z > a else { continue }
                var gone = Set(drop.flatMap { Array(ref.spans[$0].0..<ref.spans[$0].1) })
                for x in a..<z { gone.insert(x) }
                let ph = ref.ph.enumerated().filter { !gone.contains($0.offset) }.map(\.element)
                let d = Lev.distance(ph, heard)
                let gain = d0 - d
                if gain >= max(3, (z - a) * 3 / 5), gain > (best?.gain ?? 0) { best = (gain, k, d) }
            }
            guard let b = best else { break }
            drop.append(b.k); d0 = b.d
        }
        return drop
    }

    /// was word k said? CTC over the frames of the word and its two neighbours (all as written): `present` = how much
    /// worse the audio fits with the word in it than without, in nats (≥ presentMargin: nothing was said there);
    /// `perLetter` = the same per written sound (≤ readPerLetter: the written word itself was said; a learner's voice
    /// scores about −10 to −20, a sheikh's below −15, another word in its place about −2)
    func presence(_ ref: Ref, _ h: Heard, _ b: [Int], _ k: Int) -> (present: Double, perLetter: Double) {
        let n = ref.spans.count
        guard k < n, ref.spans[k].1 > ref.spans[k].0, h.times.count >= 2 else { return (.infinity, .infinity) }
        let lo = max(0, k - 1), hi = min(n - 1, k + 1)
        let hs = max(0, b[ref.spans[lo].0] - 2), he = min(h.times.count - 1, b[ref.spans[hi].1] + 2)
        guard he > hs else { return (.infinity, .infinity) }
        let ids = Dictionary(uniqueKeysWithValues: phonemes.enumerated().map { ($0.element, $0.offset + 1) })
        let F = h.lp.count / 43, leadS = Double(Self.lead) / Double(Self.sr)
        func frame(_ s: Double) -> Int { Int(((s + leadS) / h.step).rounded(.toNearestOrEven)) }
        let f0 = max(0, frame(h.times[hs]) - 4), f1 = min(F, frame(h.times[he]) + 5)
        guard f1 > f0 else { return (.infinity, .infinity) }
        let a = ref.spans[lo].0, z = ref.spans[hi].1, (ka, kz) = ref.spans[k]
        let with = ref.ph[a..<z].compactMap { ids[$0] }
        let without = (Array(ref.ph[a..<ka]) + Array(ref.ph[kz..<z])).compactMap { ids[$0] }
        let d = Self.ctcNLL(h.lp, f0, f1, with) - Self.ctcNLL(h.lp, f0, f1, without)
        return (d, d / Double(kz - ka))
    }

    /// a word said as another word: name the word of the surah that was said, when one is close to what was heard
    func name(_ res: inout [WordResult], in S: ExpectedDB.Surah, near g: Int) {
        let lo = max(0, g - 400), hi = min(S.words.count, g + 400)
        var r: Ref? = nil
        for i in res.indices {
            for j in res[i].notes.indices where res[i].notes[j].rule == "other_word" {
                let q = search.normalize(res[i].notes[j].heard.p)
                guard q.count >= 2 else { continue }
                if r == nil { r = S.ref(lo, hi) }
                guard let r else { continue }
                var best = (d: Int.max, w: "")
                for (k, sp) in r.spans.enumerated() where sp.1 > sp.0 {
                    let t = search.normalize(Array(r.ph[sp.0..<sp.1]))
                    guard abs(t.count - q.count) <= 2 else { continue }
                    let d = Lev.distance(t, q)
                    if d < best.d { best = (d, r.words[k]) }
                }
                if best.d * 4 <= q.count, best.w != res[i].word {
                    res[i].notes[j].heard = best.w
                    res[i].notes[j].msg = "قرأتَ «\(best.w)» مكان هذه الكلمة"
                } else {
                    res[i].notes[j].heard = ""
                }
            }
        }
    }

    /// the words [a, b) of S inside [lo, hi) that the heard script matches best, or nil when it is not there
    /// Between equally good places (a phrase that comes twice), the one nearest `prefer` wins: where the reader is
    /// expected, or just behind it when they go back.
    func locate(_ heard: PStr, in S: ExpectedDB.Surah, _ lo: Int, _ hi: Int, maxError: Double = 0.35, prefer: Int? = nil) -> (Int, Int)? {
        let q = search.normalize(heard)
        guard q.count >= 3 else { return nil }
        let r = S.ref(lo, hi)
        var text: [UInt32] = [], word: [Int] = []
        for (k, sp) in r.spans.enumerated() {
            let n = search.normalize(Array(r.ph[sp.0..<max(sp.0, sp.1)]))
            text += n; word += [Int](repeating: lo + k, count: n.count)
        }
        guard !text.isEmpty else { return nil }
        // semi-global: free start and end in the text
        let m = q.count
        var prev = Array(0...m), cur = prev, ps = [Int](repeating: 0, count: m + 1), cs = ps
        var best = (d: Int.max, s: 0, e: 0)
        for j in 0..<text.count {
            cur[0] = 0; cs[0] = j + 1
            for i in 1...m {
                let sub = prev[i - 1] + (q[i - 1] == text[j] ? 0 : 1), del = prev[i] + 1, ins = cur[i - 1] + 1
                if sub <= del && sub <= ins { cur[i] = sub; cs[i] = i == 1 ? j : ps[i - 1] }
                else if del <= ins { cur[i] = del; cs[i] = ps[i] }
                else { cur[i] = ins; cs[i] = cs[i - 1] }
            }
            if cur[m] < best.d { best = (cur[m], cs[m], j + 1) }
            else if cur[m] == best.d, let p = prefer, cs[m] < word.count, best.s < word.count,
                    abs(word[cs[m]] - p) < abs(word[best.s] - p) { best = (cur[m], cs[m], j + 1) }
            swap(&prev, &cur); swap(&ps, &cs)
        }
        guard best.e > best.s, Double(best.d) / Double(m) <= maxError else { return nil }
        // a word only grazed at either edge (a breath-start hamza matched to the last letter of the word before)
        // is not part of the passage: keep the edge words only when at least half of them was covered
        func len(_ w: Int) -> Int { word.filter { $0 == w }.count }
        var a = word[min(best.s, word.count - 1)], b = word[best.e - 1]
        if a < b && Double(word[best.s..<best.e].filter { $0 == a }.count) < Double(len(a)) / 2 { a += 1 }
        if b > a && Double(word[best.s..<best.e].filter { $0 == b }.count) < Double(len(b)) / 2 { b -= 1 }
        return (a, b + 1)
    }

    /// cut an opening isti'adha / basmala off the heard script
    func stripOpener(_ h: inout Heard, _ template: PStr) -> Bool {
        let tgt = search.normalize(template)
        guard !tgt.isEmpty else { return false }
        var best: (Double, Int)? = nil
        let lo = max(1, template.count - 12), hi = min(h.script.count, template.count + 12)
        guard lo <= hi else { return false }
        for k in lo...hi {
            let d = Double(Lev.distance(search.normalize(Array(h.script[0..<k])), tgt)) / Double(tgt.count)
            if best == nil || d < best!.0 { best = (d, k) }
        }
        guard let (d, k) = best, d <= Self.openerMaxDist, h.script.count - k >= 6 else { return false }
        h.script = Array(h.script[k...]); h.probs = Array(h.probs[k...]); h.times = Array(h.times[k...])
        return true
    }

    /// Where did the reciter breathe? Default: a stop at every ayah end (or one breath), then greedy stops /
    /// restarts / joins with a length-blind cost; a stop must be audible (silence in the audio).
    func segment(_ S: ExpectedDB.Surah, _ g0: Int, _ g1: Int, _ h: Heard, _ pause: PauseFinder, back: Int = 4, margin: Int = 3) -> Ref {
        var cache: [Int: Ref] = [:]
        func ref(_ a: Int, _ b: Int) -> Ref {
            let key = a * 100_000 + b
            if let r = cache[key] { return r }
            let r = S.ref(g0 + a, g0 + b); cache[key] = r; return r
        }
        let hs = squash(h.script)
        func cost(_ phr: [(Int, Int)]) -> Int { Lev.distance(squash(phr.flatMap { ref($0.0, $0.1).ph }), hs) }
        var bounds: [Int] = [0]
        for a in 1...S.ayahCount {
            let st = S.ayahStart[a] - g0
            if st > 0 && st < g1 - g0 { bounds.append(st) }
        }
        bounds.append(g1 - g0)
        let split = zip(bounds, bounds.dropFirst()).filter { $0.1 > $0.0 }.map { ($0.0, $0.1) }
        let one = [(0, g1 - g0)]
        var phr = cost(split) <= cost(one) ? split : one
        var best = cost(phr)
        for _ in 0..<Self.maxSegmentSteps {
            var cands: [([(Int, Int)], Int)] = []
            for (i, (a, b)) in phr.enumerated() {
                if b - a >= 2 {
                    for k in (a + 1)..<b {
                        for j in max(a + 1, k - back)...k {
                            cands.append((Array(phr[..<i]) + [(a, k), (j, b)] + Array(phr[(i + 1)...]), j == k ? 1 : margin))
                        }
                    }
                }
                if i + 1 < phr.count && phr[i + 1].0 == b {
                    cands.append((Array(phr[..<i]) + [(a, phr[i + 1].1)] + Array(phr[(i + 2)...]), margin))
                }
            }
            if cands.isEmpty { break }
            var pick: (gain: Int, need: Int, phr: [(Int, Int)])? = nil
            for (x, m) in cands {
                let g = best - cost(x)
                if pick == nil || ((g >= m) && !(pick!.gain >= pick!.need)) || ((g >= m) == (pick!.gain >= pick!.need) && g > pick!.gain) {
                    pick = (g, m, x)
                }
            }
            guard let p = pick, p.gain >= p.need else { break }
            best -= p.gain; phr = p.phr
        }
        // a stop must be audible: no silence where a breath is supposed to end → join (clean stops only)
        var changed = true
        while changed && phr.count > 1 {
            changed = false
            let joined = Imam.join(phr.map { (ref($0.0, $0.1), $0.0) })
            let bnd = Imam.boundaries(joined.ph, h.script)
            for i in 0..<(phr.count - 1) where phr[i].1 == phr[i + 1].0 {
                let e = joined.ends[i]
                let j = bnd[joined.spans[e + 1].0]
                if j > 0 && j < h.times.count && !pause.isPause(h.times[j - 1], h.times[j]) {
                    phr = Array(phr[..<i]) + [(phr[i].0, phr[i + 1].1)] + Array(phr[(i + 2)...])
                    changed = true
                    break
                }
            }
        }
        return Imam.join(phr.map { (ref($0.0, $0.1), $0.0) })
    }

    /// CTC −log P(labels | frames), blank = 0
    static func ctcNLL(_ lp: [Float], _ f0: Int, _ f1: Int, _ labels: [Int]) -> Double {
        let T = f1 - f0
        if labels.isEmpty { var s = 0.0; for t in f0..<f1 { s -= Double(lp[t * 43]) }; return s }
        var ext = [0]
        for c in labels { ext += [c, 0] }
        let S = ext.count
        if T < labels.count { return 1e9 }
        func lae(_ a: Double, _ b: Double) -> Double {
            if a == -.infinity { return b }; if b == -.infinity { return a }
            let m = max(a, b); return m + log(exp(a - m) + exp(b - m))
        }
        var a = [Double](repeating: -.infinity, count: S)
        a[0] = Double(lp[f0 * 43 + ext[0]]); a[1] = Double(lp[f0 * 43 + ext[1]])
        var skip = [Bool](repeating: false, count: S)
        for s in 2..<S { skip[s] = ext[s] != 0 && ext[s] != ext[s - 2] }
        var n = a
        for t in (f0 + 1)..<f1 {
            for s in 0..<S {
                var v = a[s]
                if s >= 1 { v = lae(v, a[s - 1]) }
                if s >= 2 && skip[s] { v = lae(v, a[s - 2]) }
                n[s] = v + Double(lp[t * 43 + ext[s]])
            }
            swap(&a, &n)
        }
        return -lae(a[S - 1], a[S - 2])
    }

    /// how different two consonant strings sound: sounds the model confuses on a phone mic (ن/م/ل, ذ/د/ز/ث…) cost
    /// half; weak sounds (hamza, ه) come and go for half; a sound heard beyond either end of the word costs a
    /// quarter (the boundary between words is uncertain)
    static let alike: [Set<UInt32>] = ["نمل", "ذدزثظضتط", "حهعءخ", "صسزث", "قك", "فثب"].map { Set($0.unicodeScalars.map(\.value)) }
    static let weak: Set<UInt32> = Set("ءه".unicodeScalars.map(\.value))
    /// a stretch's consonants: vowels, madd letters, qalqalah and doubled letters left out, ghunnah marks as their letter
    static func consonants<C: Collection>(_ x: C) -> [UInt32] where C.Element == UInt32 {
        var o: [UInt32] = []
        for c0 in x where c0 != 0x20 && c0 != PH.qalqalah && !PH.harakat.contains(c0) && !PH.long.contains(c0) {
            let c = c0 == PH.iqlab ? PH.meem : c0 == PH.ikhfa ? PH.noon : c0
            if o.last != c { o.append(c) }
        }
        return o
    }

    /// are word k's letters in what was heard around it? The heard consonants of the word and its neighbours are
    /// matched against the three words as written and against the neighbours alone: when the word's own letters
    /// explain at least one more sound, it was said (a reader's voice the model hears oddly can still lose the
    /// letter matching for a short word, and then a word read in full looks passed over)
    func lettersPresent(_ ref: Ref, _ flat: PStr, _ b: [Int], _ k: Int) -> Bool {
        let n = ref.spans.count
        guard k < n, ref.spans[k].1 > ref.spans[k].0 else { return false }
        let lo = max(0, k - 1), hi = min(n - 1, k + 1)
        let s0 = min(flat.count, b[ref.spans[lo].0]), s1 = min(flat.count, max(s0, b[ref.spans[hi].1]))
        let got = Self.consonants(flat[s0..<s1])
        let (a, z) = (ref.spans[lo].0, ref.spans[hi].1), (ka, kz) = ref.spans[k]
        let with = Self.consonants(ref.ph[a..<z])
        let without = Self.consonants(Array(ref.ph[a..<ka]) + Array(ref.ph[kz..<z]))
        guard with.count > without.count else { return false }
        let dw = Self.soundDistance(with, got), dn = Self.soundDistance(without, got)
        if ProcessInfo.processInfo.environment["TASMEE_DEBUG"] != nil { print("letters k=\(k) \(ref.words[k]) got=\(got.string) with=\(dw) without=\(dn)") }
        return dn - dw >= 1.0
    }

    static func soundDistance(_ a: [UInt32], _ b: [UInt32]) -> Double {
        let n = a.count, m = b.count
        func sub(_ x: UInt32, _ y: UInt32) -> Double { x == y ? 0 : alike.contains { $0.contains(x) && $0.contains(y) } ? 0.5 : 1 }
        func indel(_ x: UInt32) -> Double { weak.contains(x) ? 0.5 : 1 }
        var d = [[Double]](repeating: [Double](repeating: 0, count: m + 1), count: n + 1)
        for i in 0...n { for j in 0...m {
            if i == 0 && j == 0 { continue }
            var best = Double.infinity
            if i > 0 { best = min(best, d[i - 1][j] + ((j == 0 || j == m) && (i == 1 || i == n) ? 0.5 : indel(a[i - 1]))) }
            if j > 0 { best = min(best, d[i][j - 1] + ((i == 0 || i == n) ? 0.25 : indel(b[j - 1]))) }
            if i > 0 && j > 0 { best = min(best, d[i - 1][j - 1] + sub(a[i - 1], b[j - 1])) }
            d[i][j] = best
        } }
        return d[n][m]
    }

    /// second opinion: put the correct reading back around each clear difference and rescore the audio; if the
    /// model finds it nearly as likely (< verifyMargin nats), the remark is dropped
    func verify(_ ref: Ref, _ h: Heard, _ res: inout [WordResult], margin: Double = TasmeeEngine.verifyMargin, strict: Bool = false, ctx: Int = 2, pad: Int = 3) {
        let ids = Dictionary(uniqueKeysWithValues: phonemes.enumerated().map { ($0.element, $0.offset + 1) })
        let F = h.lp.count / 43
        let leadS = Double(Self.lead) / Double(Self.sr)
        func frame(_ s: Double) -> Int { Int(((s + leadS) / h.step).rounded(.toNearestOrEven)) }
        func enc(_ x: PStr) -> [Int] { x.compactMap { ids[$0] } }
        let heard = h.script, times = h.times
        var deltas: [Int: Double] = [:]
        for op in Lev.opcodes(ref.ph, heard) where op.tag != .equal {
            let exp = Array(ref.ph[op.i1..<op.i2]), got = Array(heard[op.j1..<op.j2])
            let maddGone = !Set(exp).isDisjoint(with: PH.long) && Set(got).isDisjoint(with: PH.long)
            let shaddaGone = exp.count == 2 && got.count <= 1 && exp[0] == exp[1]
            if stripLen(exp) == stripLen(got) && !(maddGone || shaddaGone) { continue }
            let a = max(0, op.j1 - ctx), b = min(heard.count, op.j2 + ctx)
            let f0 = max(0, frame(a < times.count ? times[a] : times.last!) - pad)
            let f1 = min(F, frame(times[min(b, times.count - 1)]) + pad + 1)
            guard f1 > f0 else { continue }
            let alt = Array(heard[a..<op.j1]) + exp + Array(heard[op.j2..<b])
            let d = Self.ctcNLL(h.lp, f0, f1, enc(alt)) - Self.ctcNLL(h.lp, f0, f1, enc(Array(heard[a..<b])))
            let w = Imam.wordAt(ref.spans, min(op.i1, ref.ph.count - 1))
            deltas[w] = max(deltas[w] ?? -1e9, d)
        }
        // the word's consonants as written and as heard (vowels, madd letters and doubled letters left out): a
        // misheard letter changes one of them; another word changes several
        let flat = heard.filter { $0 != 0x20 }
        let bnd = Imam.boundaries(ref.ph, flat)
        func cons(_ x: ArraySlice<UInt32>) -> [UInt32] {
            var o: [UInt32] = []
            for c0 in x where c0 != 0x20 && c0 != PH.qalqalah && !PH.harakat.contains(c0) && !PH.long.contains(c0) {
                let c = c0 == PH.iqlab ? PH.meem : c0 == PH.ikhfa ? PH.noon : c0   // ghunnah marks: the letter itself
                if o.last != c { o.append(c) }
            }
            return o
        }
        for k in res.indices {
            if let d = deltas[k] { res[k].verify = (d * 100).rounded() / 100 }
            // the letter matching called it another word, but its consonants are (nearly) the written ones: the
            // difference is at its edge (a weak hamza after it heard as و, a neighbour's letter pulled in), not a swap
            if strict, k < ref.spans.count, ProcessInfo.processInfo.environment["TASMEE_NO_SWAP"] == nil, res[k].notes.contains(where: { $0.rule == "other_word" }) {
                let (a, z) = ref.spans[k]
                let exp = cons(ref.ph[a..<z]), got = cons(flat[min(flat.count, bnd[a])..<min(flat.count, max(bnd[a], bnd[z]))])
                let dist = Self.soundDistance(exp, got)
                if ProcessInfo.processInfo.environment["TASMEE_DEBUG"] != nil { print("swapcheck \(res[k].word) \(exp.string) | \(got.string) dist=\(dist)") }
                if !(dist >= 2 && dist * 5 >= Double(exp.count * 2)) {
                    res[k].dismissed += res[k].notes.filter { $0.rule == "other_word" }
                    res[k].notes.removeAll { $0.rule == "other_word" }
                    res[k].ok = !res[k].notes.contains { $0.severity == .jali || $0.severity == .khafi }
                }
            }
            if ProcessInfo.processInfo.environment["TASMEE_CONS_ALL"] != nil, k < ref.spans.count {
                let (a, z) = ref.spans[k]
                let exp = cons(ref.ph[a..<z]), got = cons(flat[min(flat.count, bnd[a])..<min(flat.count, max(bnd[a], bnd[z]))])
                print("CONSALL \(res[k].word) | \(exp.string) | \(got.string) | dist=\(Self.soundDistance(exp, got)) | delta=\(deltas[k].map { String(format: "%.1f", $0) } ?? "-") | ok=\(String(describing: res[k].ok))")
            }
            // another word said in place of this one: its consonants differ by more than the model's usual slips,
            // and either its remarks did not stand on their own or the written word fits the audio far worse (a
            // swap can come out as soft remarks only, which basic level hides)
            if strict, k < ref.spans.count, res[k].ok == false || (deltas[k] ?? 0) >= Self.swapDelta,
               !res[k].notes.contains(where: { $0.rule == "word" }), res[k].ok == false ? (deltas[k] ?? 0) < margin : true {
                let jali = res[k].notes.filter { $0.severity == .jali && $0.rule != "word" }
                do {
                    let (a, z) = ref.spans[k]
                    let exp = cons(ref.ph[a..<z]), got = cons(flat[min(flat.count, bnd[a])..<min(flat.count, max(bnd[a], bnd[z]))])
                    let dist = Self.soundDistance(exp, got)
                    if ProcessInfo.processInfo.environment["TASMEE_DEBUG"] != nil { print("cons \(exp.string) | \(got.string) dist=\(dist) full=\(Array(flat[min(flat.count, bnd[a])..<min(flat.count, max(bnd[a], bnd[z]))]).string)") }
                    if dist >= 2 && dist * 5 >= Double(exp.count * 2) {
                        res[k].dismissed = jali
                        res[k].notes.removeAll { n in jali.contains(n) }
                        res[k].notes.append(Note(rule: "other_word", severity: .jali, expected: Array(ref.ph[a..<z]).string,
                                                 heard: got.string, pos: a, msg: "قرأتَ كلمة أخرى مكان هذه الكلمة"))
                        res[k].notes.removeAll { $0.severity != .jali }
                        res[k].ok = false
                        continue
                    }
                }
            }
            // the letter a hidden nūn (ikhfa) leans into is folded into its nasal sound: a learner's ikhfa often comes
            // out with that letter barely there, which is a matter of ikhfa (tajweed), not a letter dropped
            if strict, res[k].ok == false, ProcessInfo.processInfo.environment["TASMEE_NO_FOLD"] == nil {
                let folded = res[k].notes.filter { n in
                    n.severity == .jali && n.rule == "dropped" && n.expected.p.contains(PH.ikhfa) && Self.consonants(n.expected.p).count <= 2
                }
                if !folded.isEmpty {
                    res[k].dismissed += folded
                    res[k].notes.removeAll { n in folded.contains(n) }
                    res[k].ok = !res[k].notes.contains { $0.severity == .jali || $0.severity == .khafi }
                }
            }
            if res[k].ok == false, (deltas[k] ?? (strict ? 0 : .infinity)) < margin {
                let jali = res[k].notes.filter { $0.severity == .jali && $0.rule != "word" }
                if !jali.isEmpty {
                    res[k].dismissed = jali
                    res[k].notes.removeAll { n in jali.contains(n) }
                    res[k].ok = res[k].notes.isEmpty
                }
            }
        }
    }

    /// remarks the model is known to get wrong on correct recitations become softer (see engine.py soften)
    func soften(_ ref: Ref, _ res: inout [WordResult]) {
        var starts = [0]
        for e in ref.ends.dropLast() where e + 1 < ref.spans.count { starts.append(ref.spans[e + 1].0) }
        let vowels = PH.harakat.union(PH.long)
        func nearStart(_ p: Int?) -> Bool { guard let p else { return false }; return starts.contains { p - $0 >= 0 && p - $0 < Self.onsetMadd } }
        for k in res.indices {
            var kept: [Note] = []
            for var n in res[k].notes {
                if n.severity == .jali && n.rule.hasSuffix("MaddRule") {
                    if nearStart(n.pos) { continue }
                    n.severity = .hintKhafi; n.msg = "مُدّ حركتين بوضوح"
                }
                if n.severity == .jali, n.rule == "dropped" || n.rule == "letter", let p = n.pos, p > 0 {
                    let core = stripLen(n.expected.p).filter { !PH.harakat.contains($0) }
                    if core == [PH.hamza] && Set(n.heard.p).isSubset(of: vowels) && vowels.contains(ref.ph[p - 1]) && !starts.contains(p) {
                        n.severity = .hint; n.rule = "hamza_light"; n.msg = "الهمزة مش واضحة — انطقها أوضح"
                    }
                }
                kept.append(n)
            }
            res[k].notes = kept
            if res[k].ok != nil { res[k].ok = !kept.contains { $0.severity == .jali || $0.severity == .khafi } }
        }
    }
}

/// is there ≥ 0.18 s of silence between two times? (20 ms frames quieter than 0.12 × the loud speech level)
struct PauseFinder {
    let silent: [Bool]
    let need: Int
    init(_ audio: [Float], frameS: Double = 0.02, quiet: Float = 0.12) {
        let n = Int(Double(TasmeeEngine.sr) * frameS)
        let F = audio.count / n
        var rms = [Float](repeating: 0, count: F)
        for f in 0..<F {
            var s: Float = 0
            for i in 0..<n { let v = audio[f * n + i]; s += v * v }
            rms[f] = (s / Float(n) + 1e-12).squareRoot()
        }
        let loud: Float
        if rms.isEmpty { loud = 1 } else {  // numpy percentile(90), linear
            let srt = rms.sorted(); let p = 0.9 * Double(srt.count - 1); let lo = Int(p), hi = min(lo + 1, srt.count - 1)
            loud = srt[lo] + Float(p - Double(lo)) * (srt[hi] - srt[lo])
        }
        silent = rms.map { $0 < quiet * loud }
        need = Int((TasmeeEngine.minStopGapS / frameS).rounded(.toNearestOrEven))
    }
    func isPause(_ t0: Double, _ t1: Double) -> Bool {
        let a = max(0, Int(t0 / 0.02)), b = min(silent.count, Int(t1 / 0.02) + 1)
        var run = 0, best = 0
        if a < b { for v in silent[a..<b] { run = v ? run + 1 : 0; best = max(best, run) } }
        return best >= need
    }
}
