import Foundation

/// A phonetic script as Unicode scalars (Python indexes strings by code point; Swift's Character would group a
/// letter with its haraka, so everything here works on scalars).
public typealias PStr = [UInt32]

public extension String {
    var p: PStr { unicodeScalars.map { $0.value } }
}

public extension Array where Element == UInt32 {
    var string: String {
        var s = String.UnicodeScalarView()
        for v in self { if let u = Unicode.Scalar(v) { s.append(u) } }
        return String(s)
    }
}

@inline(__always) func sc(_ s: String) -> UInt32 { s.unicodeScalars.first!.value }

enum PH {
    static let fatha = sc("َ"), damma = sc("ُ"), kasra = sc("ِ")
    static let harakat: Set<UInt32> = [fatha, damma, kasra]
    static let long: Set<UInt32> = [sc("ا"), sc("ۥ"), sc("ۦ")]
    static let alif = sc("ا"), waw = sc("ۥ"), yaa = sc("ۦ")
    static let nasal: Set<UInt32> = [sc("ن"), sc("م")]
    static let noon = sc("ن"), meem = sc("م")
    static let qalqalah = sc("ڇ"), ikhfa = sc("ں"), iqlab = sc("۾")
    static let hamza = sc("ء")
    static let yW: Set<UInt32> = [sc("ي"), sc("و")]
    static let stripMarks: Set<UInt32> = long.union([qalqalah, ikhfa, iqlab])
}

/// imam.strip_len: runs collapsed, then madd / ghunnah / qalqalah marks removed
func stripLen(_ s: ArraySlice<UInt32>) -> PStr {
    var out: PStr = []
    for c in s where out.last != c { out.append(c) }
    return out.filter { !PH.stripMarks.contains($0) }
}
func stripLen(_ s: PStr) -> PStr { stripLen(s[...]) }

/// every run of one symbol shrunk to one (lengths ignored, sounds kept)
func squash(_ s: PStr) -> PStr {
    var out: PStr = []
    for c in s where out.last != c { out.append(c) }
    return out
}

/// quran-transcript's search normalisation: the first symbol of each phoneme group
struct PhonemeGroups {
    let core: Set<UInt32>
    let residuals: Set<UInt32>
    /// chunck_phonemes = re.findall("((?:c1+|c2+|...)[residuals]?)") then the first char of each group
    func normalize(_ s: PStr) -> PStr {
        var out: PStr = []
        var i = 0
        while i < s.count {
            let c = s[i]
            if core.contains(c) {
                var j = i
                while j < s.count && s[j] == c { j += 1 }
                if j < s.count && residuals.contains(s[j]) { j += 1 }
                out.append(c)
                i = j
            } else {
                i += 1  // not part of any group: skipped by findall
            }
        }
        return out
    }
}

/// bundled data: `name` as is, or `name.z` (raw DEFLATE, written by app/tools) decompressed
public enum DataFile {
    public static func read(_ url: URL) throws -> Data {
        if FileManager.default.fileExists(atPath: url.path) { return try Data(contentsOf: url) }
        let z = try Data(contentsOf: url.appendingPathExtension("z"))
        return try (z as NSData).decompressed(using: .zlib) as Data
    }
}
