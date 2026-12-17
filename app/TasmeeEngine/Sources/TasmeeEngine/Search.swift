import Foundation

/// Which passage of the Quran was recited: an approximate-substring search of the heard script (normalised: the
/// first symbol of each phoneme group) over the whole Quran (quran-transcript's ref_norm_ph, 312 k symbols).
/// Bit-parallel Myers on the first 64 symbols finds candidate places (~1 ms), then a full semi-global alignment
/// around the best few picks the passage and its exact start / end.
public final class QuranSearch {
    let ref: PStr
    let refCodes: [UInt8]        // ref as small codes, for the bit-parallel scan
    let code: [UInt32: UInt8]
    let rows: [UInt16]   // per ref symbol: sura, aya, word (3 × u16)
    let groups: PhonemeGroups

    public struct Hit { public let sura: Int; public let ayaStart: Int; public let wordStart: Int; public let ayaEnd: Int; public let wordEnd: Int; public let errorRatio: Double }

    public init(refURL: URL, indexURL: URL, groupsURL: URL) throws {
        ref = try String(contentsOf: refURL, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines).p
        var cm: [UInt32: UInt8] = [:]
        for c in ref where cm[c] == nil { cm[c] = UInt8(cm.count) }
        code = cm
        refCodes = ref.map { cm[$0]! }
        let d = try Data(contentsOf: indexURL)
        rows = d.withUnsafeBytes { Array($0.bindMemory(to: UInt16.self)) }
        let g = try JSONSerialization.jsonObject(with: Data(contentsOf: groupsURL)) as! [String: Any]
        groups = PhonemeGroups(core: Set((g["core"] as! [String]).map { $0.p[0] }), residuals: Set((g["residuals"] as! String).p))
    }

    func normalize(_ s: PStr) -> PStr { groups.normalize(s) }

    func row(_ i: Int) -> (Int, Int, Int) { (Int(rows[3 * i]), Int(rows[3 * i + 1]), Int(rows[3 * i + 2])) }

    /// best-scoring end positions of `pat` (≤ 64 symbols) anywhere in ref: Myers 1999
    func myers(_ pat: PStr, keep: Int) -> [(end: Int, dist: Int)] {
        let m = pat.count
        var peq = [UInt64](repeating: 0, count: 256)
        for (i, c) in pat.enumerated() { if let k = code[c] { peq[Int(k)] |= 1 << UInt64(i) } }
        var pv: UInt64 = m == 64 ? ~0 : (1 << UInt64(m)) - 1, mv: UInt64 = 0
        var score = m
        let high: UInt64 = 1 << UInt64(m - 1)
        var best: [(Int, Int)] = []
        var worst = Int.max
        refCodes.withUnsafeBufferPointer { rc in
            for j in 0..<rc.count {
                let eq = peq[Int(rc[j])]
                let xv = eq | mv
                let xh = (((eq & pv) &+ pv) ^ pv) | eq
                var ph = mv | ~(xh | pv)
                var mh = pv & xh
                if ph & high != 0 { score += 1 } else if mh & high != 0 { score -= 1 }
                ph = ph << 1  // search mode: a match may start anywhere (D[0][j] = 0)
                mh = mh << 1
                pv = mh | ~(xv | ph)
                mv = ph & xv
                if score < worst || best.count < keep {
                    // keep distinct places (an end within 32 symbols of a kept one replaces it if better)
                    if let k = best.firstIndex(where: { abs($0.0 - j) < 32 }) {
                        if score < best[k].1 { best[k] = (j, score) }
                    } else {
                        best.append((j, score))
                    }
                    best.sort { $0.1 < $1.1 || ($0.1 == $1.1 && $0.0 < $1.0) }
                    if best.count > keep { best.removeLast() }
                    worst = best.count == keep ? best.last!.1 : Int.max
                }
            }
        }
        return best.map { (end: $0.0, dist: $0.1) }
    }

    /// semi-global alignment of pat inside ref[lo, hi): (start, end exclusive, distance)
    func local(_ pat: PStr, _ lo: Int, _ hi: Int) -> (Int, Int, Int) {
        let m = pat.count
        var prev = Array(0...m), prevStart = [Int](repeating: lo, count: m + 1)
        var bestD = Int.max, bestE = lo, bestS = lo
        var cur = prev, curStart = prevStart
        // column = text position; D[i] = cost of matching pat[0..i) ending here; D[0] = 0 (free start)
        prev = Array(0...m)
        for j in lo..<hi {
            cur[0] = 0; curStart[0] = j + 1
            let c = ref[j]
            for i in 1...m {
                let sub = prev[i - 1] + (pat[i - 1] == c ? 0 : 1)
                let del = prev[i] + 1        // ref symbol not in pattern
                let ins = cur[i - 1] + 1     // pattern symbol not in ref
                if sub <= del && sub <= ins { cur[i] = sub; curStart[i] = i - 1 == 0 ? j : prevStart[i - 1] }
                else if del <= ins { cur[i] = del; curStart[i] = prevStart[i] }
                else { cur[i] = ins; curStart[i] = curStart[i - 1] }
            }
            if cur[m] < bestD { bestD = cur[m]; bestE = j + 1; bestS = curStart[m] }
            swap(&prev, &cur); swap(&prevStart, &curStart)
        }
        return (bestS, bestE, bestD)
    }

    /// the recited passage, or nil
    public func find(_ heard: PStr, maxError: Double = 0.3) -> Hit? {
        let q = normalize(heard)
        guard q.count >= 3 else { return nil }
        let head = Array(q.prefix(64))
        let cands = myers(head, keep: 6)
        var best: (Int, Int, Int)? = nil
        for c in cands {
            let lo = max(0, c.end - head.count - 8)
            let hi = min(ref.count, lo + q.count + q.count / 2 + 24)
            let r = local(q, lo, hi)
            if best == nil || r.2 < best!.2 || (r.2 == best!.2 && r.0 < best!.0) { best = r }
        }
        guard let b = best, b.1 > b.0 else { return nil }
        let er = Double(b.2) / Double(q.count)
        guard er <= maxError else { return nil }
        let s = row(b.0), e = row(b.1 - 1)
        guard s.0 == e.0, (e.1, e.2) >= (s.1, s.2) else { return nil }
        return Hit(sura: s.0, ayaStart: s.1, wordStart: s.2, ayaEnd: e.1, wordEnd: e.2, errorRatio: er)
    }

    /// 0…1 similarity of two scripts, lengths ignored
    public func similarity(_ a: PStr, _ b: PStr) -> Double {
        let x = normalize(a), y = normalize(b)
        return 1 - Double(Lev.distance(x, y)) / Double(max(x.count, y.count, 1))
    }
}
