import Foundation

/// The expected phonetic script of any run of words, without the Python phonetizer: per surah, three precomputed
/// pieces (app/tools/build_expected.py) — W: the whole surah in one breath, P[k]: words k, k+1 read alone (k as a
/// breath start, k+1 as a breath end), S[k]: word k alone — spliced like app/tools/expected_splice.py, which was
/// checked equal to the phonetizer on random runs.
public final class ExpectedDB {
    struct Piece { let ph: PStr; let spans: [(Int, Int)]; let units: [Unit] }
    public final class Surah {
        public let number: Int
        public let ayat: [[String]]          // engine words, per ayah
        public let words: [String]           // all words of the surah
        public let ayahStart: [Int]          // global word index where each ayah starts (+ end)
        let W: Piece, P: [Piece], S: [Piece]
        let riwaya: Riwaya
        init(number: Int, ayat: [[String]], W: Piece, P: [Piece], S: [Piece], riwaya: Riwaya) {
            self.number = number; self.ayat = ayat; self.W = W; self.P = P; self.S = S; self.riwaya = riwaya
            words = ayat.flatMap { $0 }
            var st = [0]
            for a in ayat { st.append(st.last! + a.count) }
            ayahStart = st
        }
        public var ayahCount: Int { ayat.count }
        /// global index of word `w` of ayah `a` (1-based ayah)
        public func global(ayah a: Int, word w: Int) -> Int { ayahStart[a - 1] + w }
        /// (1-based ayah, word in ayah) of a global word index
        public func local(_ g: Int) -> (Int, Int) {
            var a = 0
            while a + 1 < ayahStart.count - 1 && ayahStart[a + 1] <= g { a += 1 }
            return (a + 1, g - ayahStart[a])
        }

        /// the expected Ref of words [a, b) of the surah (global indices)
        func ref(_ a: Int, _ b: Int) -> Ref {
            let n = b - a
            if n == 1 { return make(S[a], a, b) }
            if n == 2 { return make(P[a], a, b) }
            var ph: PStr = [], spans: [(Int, Int)] = [], units: [Unit] = []
            func add(_ p: Piece, _ k0: Int, _ k1: Int, _ wOff: Int) {
                let s0 = p.spans[k0].0
                let s1 = k1 < p.spans.count ? p.spans[k1].0 : p.ph.count
                let o = ph.count
                for u in p.units where u.s >= s0 && u.s < s1 {
                    var v = u; v.s += o - s0; v.e += o - s0; v.word = u.word - k0 + wOff; units.append(v)
                }
                spans += p.spans[k0..<k1].map { ($0.0 - s0 + o, $0.1 - s0 + o) }
                ph += p.ph[s0..<s1]
            }
            add(P[a], 0, 1, 0)
            add(W, a + 1, b - 1, 1)
            add(P[b - 2], 1, 2, n - 1)
            return Ref(words: Array(words[a..<b]), ph: ph, spans: spans, units: units, index: Array(0..<n), ends: [n - 1], riwaya: riwaya)
        }

        func make(_ p: Piece, _ a: Int, _ b: Int) -> Ref {
            Ref(words: Array(words[a..<b]), ph: p.ph, spans: p.spans, units: p.units, index: Array(0..<(b - a)), ends: [b - a - 1], riwaya: riwaya)
        }
    }

    let dir: URL
    let riwaya: Riwaya
    private var cache: [Int: Surah] = [:]
    private let lock = NSLock()

    public init(directory: URL, riwaya: Riwaya) { dir = directory; self.riwaya = riwaya }

    public func surah(_ n: Int) -> Surah? {
        lock.lock(); defer { lock.unlock() }
        if let s = cache[n] { return s }
        let url = dir.appendingPathComponent(String(format: "%03d.json", n))
        guard let data = try? DataFile.read(url),
              let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let rules = j["rules"] as! [String]
        func piece(_ o: Any) -> Piece {
            let d = o as! [String: Any]
            let ph = (d["p"] as! String).p
            let spans = (d["s"] as! [[Int]]).map { ($0[0], $0[1]) }
            let units = (d["u"] as! [[Any]]).map { u -> Unit in
                let mask = u[5] as! Int
                var allowed = Set<Int>()
                for b in 0..<10 where mask & (1 << b) != 0 { allowed.insert(b) }
                let ch = (u[7] as! String).p.first ?? 0
                return Unit(s: u[0] as! Int, e: u[1] as! Int, kind: UnitKind(rawValue: u[2] as! Int)!, word: u[3] as! Int,
                            golden: u[4] as! Int, allowed: allowed, rule: rules[u[6] as! Int], char: ch)
            }
            return Piece(ph: ph, spans: spans, units: units)
        }
        let s = Surah(number: n, ayat: j["ayat"] as! [[String]], W: piece(j["W"]!), P: (j["P"] as! [Any]).map(piece),
                      S: (j["S"] as! [Any]).map(piece), riwaya: riwaya)
        cache[n] = s
        return s
    }
}
