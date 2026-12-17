import Foundation

/// What the reader has recited to the app, kept on the device: per surah, the printed words judged and the ones
/// that were wrong last time. The index draws it as dot size on one fixed ramp.
@Observable final class ProgressStore {
    static let shared = ProgressStore()
    private let d = UserDefaults.standard
    private(set) var recited: [Int: Set<Int>] = [:]   // surah → display words judged
    private(set) var wrong: [Int: Set<Int>] = [:]

    init() {
        if let r = d.dictionary(forKey: "recited") as? [String: [Int]] { recited = Dictionary(uniqueKeysWithValues: r.map { (Int($0.key)!, Set($0.value)) }) }
        if let w = d.dictionary(forKey: "wrong") as? [String: [Int]] { wrong = Dictionary(uniqueKeysWithValues: w.map { (Int($0.key)!, Set($0.value)) }) }
    }

    func record(surah: Int, word: Int, wrong isWrong: Bool) {
        recited[surah, default: []].insert(word)
        if isWrong { wrong[surah, default: []].insert(word) } else { wrong[surah]?.remove(word) }
    }

    func save() {
        d.set(Dictionary(uniqueKeysWithValues: recited.map { (String($0.key), Array($0.value)) }), forKey: "recited")
        d.set(Dictionary(uniqueKeysWithValues: wrong.map { (String($0.key), Array($0.value)) }), forKey: "wrong")
    }

    /// 0 … 1 of the surah's words recited
    func coverage(surah: Int, words: Int) -> Double { Double(recited[surah]?.count ?? 0) / Double(max(1, words)) }
    func mistakes(surah: Int) -> Int { wrong[surah]?.count ?? 0 }
}
