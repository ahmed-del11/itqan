import Foundation

/// Levenshtein distance / editops / opcodes, matching python-Levenshtein (rapidfuzz) exactly, tie-breaking included:
/// common prefix and suffix removed first, then rapidfuzz's backtrace (deletion, then insertion, then diagonal).
/// Verified against Levenshtein.opcodes on 3000 random phonetic pairs.
public enum Lev {
    public enum Tag: String { case equal, replace, insert, delete }
    public struct Op { public let tag: Tag; public let i1, i2, j1, j2: Int }

    public static func distance<T: Equatable>(_ a: [T], _ b: [T]) -> Int {
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var prev = Array(0...b.count), cur = [Int](repeating: 0, count: b.count + 1)
        for i in 1...a.count {
            cur[0] = i
            let ai = a[i - 1]
            for j in 1...b.count {
                let sub = prev[j - 1] + (ai == b[j - 1] ? 0 : 1)
                cur[j] = min(prev[j] + 1, cur[j - 1] + 1, sub)
            }
            swap(&prev, &cur)
        }
        return prev[b.count]
    }

    struct EditOp { let tag: Tag; let s: Int; let d: Int }

    static func editops<T: Equatable>(_ a: [T], _ b: [T]) -> [EditOp] {
        var p = 0
        while p < a.count && p < b.count && a[p] == b[p] { p += 1 }
        var s = 0
        while s < a.count - p && s < b.count - p && a[a.count - 1 - s] == b[b.count - 1 - s] { s += 1 }
        let A = Array(a[p..<(a.count - s)]), B = Array(b[p..<(b.count - s)])
        let n = A.count, m = B.count
        var ops: [EditOp] = []
        if n == 0 || m == 0 {
            if n > 0 { for c in 0..<n { ops.append(EditOp(tag: .delete, s: c + p, d: p)) } }
            if m > 0 { for r in 0..<m { ops.append(EditOp(tag: .insert, s: p, d: r + p)) } }
            return ops
        }
        let W = m + 1
        var D = [Int](repeating: 0, count: (n + 1) * W)
        for i in 0...n { D[i * W] = i }
        for j in 0...m { D[j] = j }
        for i in 1...n {
            for j in 1...m {
                let sub = D[(i - 1) * W + j - 1] + (A[i - 1] == B[j - 1] ? 0 : 1)
                D[i * W + j] = min(D[(i - 1) * W + j] + 1, D[i * W + j - 1] + 1, sub)
            }
        }
        // VP / VN in rapidfuzz terms: vertical delta along s1 at text position r
        @inline(__always) func delta(_ r: Int, _ c: Int) -> Int { D[(c + 1) * W + r + 1] - D[c * W + r + 1] }
        var col = n, row = m
        var rev: [EditOp] = []
        while row > 0 && col > 0 {
            if delta(row - 1, col - 1) == 1 {
                col -= 1; rev.append(EditOp(tag: .delete, s: col, d: row))
            } else {
                row -= 1
                if row > 0 && delta(row - 1, col - 1) == -1 {
                    rev.append(EditOp(tag: .insert, s: col, d: row))
                } else {
                    col -= 1
                    if A[col] != B[row] { rev.append(EditOp(tag: .replace, s: col, d: row)) }
                }
            }
        }
        while col > 0 { col -= 1; rev.append(EditOp(tag: .delete, s: col, d: row)) }
        while row > 0 { row -= 1; rev.append(EditOp(tag: .insert, s: col, d: row)) }
        return rev.reversed().map { EditOp(tag: $0.tag, s: $0.s + p, d: $0.d + p) }
    }

    public static func opcodes<T: Equatable>(_ a: [T], _ b: [T]) -> [Op] {
        let ops = editops(a, b)
        var out: [Op] = []
        var sp = 0, dp = 0, i = 0
        while i < ops.count {
            let t = ops[i].tag
            if sp < ops[i].s || dp < ops[i].d {
                out.append(Op(tag: .equal, i1: sp, i2: ops[i].s, j1: dp, j2: ops[i].d))
                sp = ops[i].s; dp = ops[i].d
            }
            let sb = sp, db = dp
            while i < ops.count && ops[i].tag == t && ops[i].s == sp && ops[i].d == dp {
                switch t {
                case .replace: sp += 1; dp += 1
                case .insert: dp += 1
                default: sp += 1
                }
                i += 1
            }
            out.append(Op(tag: t, i1: sb, i2: sp, j1: db, j2: dp))
        }
        if sp < a.count || dp < b.count { out.append(Op(tag: .equal, i1: sp, i2: a.count, j1: dp, j2: b.count)) }
        return out
    }
}
