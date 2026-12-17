import CoreText
import Foundation
import UIKit
import TasmeeEngine

/// One printed riwayah (King Fahd Complex text via quran-ws/quran-text, CC BY 4.0): words with their waqf signs,
/// pages, lines, surahs, ayat, juz — and, for Hafs and Warsh, which engine word each printed word is.
final class Mushaf {
    struct Surah: Identifiable {
        let n: Int, ar: String, en: String, makki: Bool, basmalah: Bool, ayat: Int, first: Int
        var id: Int { n }
    }
    struct Row: Identifiable {
        enum Kind { case header(Surah), basmalah, line(Range<Int>) }
        let id: Int
        let kind: Kind
    }

    let key: String
    let nameAr: String
    let fontName: String
    let words: [String]
    let stop: [Bool]
    let surahStarts: [Int], ayahStarts: [Int], pageStarts: [Int], lineStarts: [Int], juzStarts: [Int]
    let surahs: [Surah]
    let engine: [Int]?   // display word → engine word index within its surah
    private let ayahOfWord: [Int32]

    static let riwayat: [(key: String, name: String)] = [
        ("hafs", "حفص عن عاصم"), ("warsh", "ورش عن نافع"), ("qalun", "قالون عن نافع"), ("duri", "الدوري عن أبي عمرو"),
        ("susi", "السوسي عن أبي عمرو"), ("shubah", "شعبة عن عاصم"), ("bazzi", "البزي عن ابن كثير"),
    ]

    init(key: String, data: URL) throws {
        let j = try JSONSerialization.jsonObject(with: DataFile.read(data.appendingPathComponent("mushaf/\(key).json"))) as! [String: Any]
        self.key = key
        nameAr = j["name_ar"] as! String
        words = j["words"] as! [String]
        stop = (j["stop"] as! [Int]).map { $0 == 1 }
        surahStarts = j["surah_starts"] as! [Int]
        ayahStarts = j["ayah_starts"] as! [Int]
        pageStarts = j["page_starts"] as! [Int]
        lineStarts = j["line_starts"] as! [Int]
        juzStarts = j["juz_starts"] as? [Int] ?? []
        engine = j["engine"] as? [Int]
        surahs = (j["surahs"] as! [[String: Any]]).map {
            Surah(n: $0["n"] as! Int, ar: $0["ar"] as! String, en: $0["en"] as! String, makki: ($0["place"] as! String) == "makki",
                  basmalah: $0["basmalah"] as! Bool, ayat: $0["ayat"] as! Int, first: $0["first"] as! Int)
        }
        fontName = Fonts.register(data.appendingPathComponent("fonts/\(j["font"] as! String)")) ?? "KFGQPC HAFS Uthmanic Script"
        var aw = [Int32](repeating: 0, count: words.count)
        for (i, s) in ayahStarts.enumerated() {
            let e = i + 1 < ayahStarts.count ? ayahStarts[i + 1] : words.count
            for k in s..<e { aw[k] = Int32(i) }
        }
        ayahOfWord = aw
    }

    var pageCount: Int { pageStarts.count }
    func pageRange(_ p: Int) -> Range<Int> { pageStarts[p]..<(p + 1 < pageStarts.count ? pageStarts[p + 1] : words.count) }

    /// global ayah index of a word, its surah and ayah number
    func ayahIndex(ofWord w: Int) -> Int { Int(ayahOfWord[w]) }
    func surah(ofWord w: Int) -> Surah {
        var lo = 0, hi = surahStarts.count - 1
        while lo < hi { let m = (lo + hi + 1) / 2; if surahStarts[m] <= w { lo = m } else { hi = m - 1 } }
        return surahs[lo]
    }
    func ayahNumber(ofWord w: Int) -> Int { ayahIndex(ofWord: w) - surah(ofWord: w).first + 1 }
    func isAyahEnd(_ w: Int) -> Bool { w + 1 == words.count || ayahOfWord[w + 1] != ayahOfWord[w] }
    func page(ofWord w: Int) -> Int {
        var lo = 0, hi = pageStarts.count - 1
        while lo < hi { let m = (lo + hi + 1) / 2; if pageStarts[m] <= w { lo = m } else { hi = m - 1 } }
        return lo
    }
    func juz(ofWord w: Int) -> Int {
        guard !juzStarts.isEmpty else { return 0 }
        var j = 0
        while j + 1 < juzStarts.count && juzStarts[j + 1] <= w { j += 1 }
        return j + 1
    }
    func page(ofSurah n: Int) -> Int { page(ofWord: surahStarts[n - 1]) }

    /// the rows of a printed page: surah headers and basmalahs where a surah starts, then its lines
    func rows(page p: Int) -> [Row] {
        let r = pageRange(p)
        var lines: [Range<Int>] = []
        var lo = 0, hi = lineStarts.count
        while lo < hi { let m = (lo + hi) / 2; if lineStarts[m] < r.lowerBound { lo = m + 1 } else { hi = m } }
        var i = lo
        while i < lineStarts.count && lineStarts[i] < r.upperBound {
            let e = i + 1 < lineStarts.count ? min(lineStarts[i + 1], r.upperBound) : r.upperBound
            lines.append(lineStarts[i]..<e)
            i += 1
        }
        var rows: [Row] = []
        let starts = Set(surahStarts)
        for l in lines {
            if starts.contains(l.lowerBound) {
                let s = surah(ofWord: l.lowerBound)
                rows.append(Row(id: rows.count, kind: .header(s)))
                if s.basmalah && s.n != 1 { rows.append(Row(id: rows.count, kind: .basmalah)) }
            }
            rows.append(Row(id: rows.count, kind: .line(l)))
        }
        return rows
    }

    /// display word of an engine word (surah n, engine index g), built lazily
    private var inverse: [Int: [Int: Int]] = [:]
    func displayWord(surah n: Int, engineWord g: Int) -> Int? {
        guard let engine else { return nil }
        if inverse[n] == nil {
            var m: [Int: Int] = [:]
            let s = surahStarts[n - 1], e = n < surahStarts.count ? surahStarts[n] : words.count
            for w in s..<e where engine[w] >= 0 && m[engine[w]] == nil { m[engine[w]] = w }
            inverse[n] = m
        }
        return inverse[n]?[g]
    }
}

enum Fonts {
    private static var registered: [URL: String] = [:]
    /// register a bundled font file and return its PostScript name
    static func register(_ url: URL) -> String? {
        if let n = registered[url] { return n }
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        guard let descs = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor], let d = descs.first,
              let name = CTFontDescriptorCopyAttribute(d, kCTFontNameAttribute) as? String else { return nil }
        registered[url] = name
        return name
    }
}
