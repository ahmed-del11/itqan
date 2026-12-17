import SwiftUI
import TasmeeEngine

enum DisplayMode: String, CaseIterable, Identifiable, Codable {
    case page, flow
    var id: String { rawValue }
    var title: String { self == .page ? "صفحات المصحف" : "متصل" }
}

/// Memory mode: the words not yet recited are faint, or gone until recited
enum HideMode: String, CaseIterable, Identifiable {
    case off, faint, full
    var id: String { rawValue }
    var title: String { switch self { case .off: "ظاهرة"; case .faint: "باهتة"; case .full: "مخفية تمامًا" } }
    /// how much of a veiled word shows
    var veil: Double { switch self { case .off: 1; case .faint: 0.07; case .full: 0 } }
}

/// The reader's choices, kept on the device.
@Observable final class Settings {
    private let d = UserDefaults.standard

    var riwayah: String { didSet { d.set(riwayah, forKey: "riwayah") } }
    var displayMode: DisplayMode { didSet { d.set(displayMode.rawValue, forKey: "displayMode") } }
    var theme: PageTheme { didSet { d.set(theme.rawValue, forKey: "theme") } }
    var flowSize: Double { didSet { d.set(flowSize, forKey: "flowSize") } }
    var level: TasmeeEngine.Level { didSet { d.set(level.rawValue, forKey: "level") } }
    var hideMode: HideMode { didSet { d.set(hideMode.rawValue, forKey: "hideMode") } }
    var page: Int { didSet { d.set(page, forKey: "page") } }

    init() {
        riwayah = d.string(forKey: "riwayah") ?? "hafs"
        displayMode = DisplayMode(rawValue: d.string(forKey: "displayMode") ?? "") ?? .page
        theme = PageTheme(rawValue: d.string(forKey: "theme") ?? "") ?? .system
        flowSize = d.object(forKey: "flowSize") as? Double ?? 28
        level = TasmeeEngine.Level(rawValue: d.string(forKey: "level") ?? "") ?? .basic
        hideMode = HideMode(rawValue: d.string(forKey: "hideMode") ?? "") ?? (d.bool(forKey: "hideText") ? .faint : .off)
        page = d.object(forKey: "page") as? Int ?? 0
    }

    /// the riwayah the recitation is checked in: the model knows Hafs and Warsh
    var checkRiwaya: Riwaya? {
        switch riwayah {
        case "hafs": .hafs
        case "warsh": .warsh
        default: nil
        }
    }
}
