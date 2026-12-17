import SwiftUI

/// The Kiswah world: woven black for every bar and sheet, one gold thread for the active thing, silver for the
/// secondary, and the page — the only bright, busy surface — in the reader's chosen ground.
enum Kiswah {
    static let black = Color(red: 0.071, green: 0.067, blue: 0.063)        // #121110
    static let blackRaised = Color(red: 0.106, green: 0.098, blue: 0.090)  // #1B1917
    static let weave = Color.white.opacity(0.035)
    static let gold = Color(red: 0.788, green: 0.635, blue: 0.290)         // #C9A24A hizam thread
    static let goldDim = Color(red: 0.557, green: 0.459, blue: 0.208)      // #8E7535
    static let silver = Color(red: 0.725, green: 0.737, blue: 0.753)       // #B9BCC0
    static let silverDim = Color(red: 0.725, green: 0.737, blue: 0.753).opacity(0.78)
    static let mistake = Color(red: 0.851, green: 0.267, blue: 0.180)      // vermilion knot
    static let hint = Color(red: 0.878, green: 0.647, blue: 0.149)         // amber
}

enum PageTheme: String, CaseIterable, Identifiable, Codable {
    case system, paper, sepia, night
    var id: String { rawValue }
    var title: String {
        switch self {
        case .system: "تلقائي"
        case .paper: "أبيض"
        case .sepia: "عاجي"
        case .night: "ليلي"
        }
    }
    func resolved(_ scheme: ColorScheme) -> PageTheme {
        self == .system ? (scheme == .dark ? .night : .paper) : self
    }
    var ground: Color {
        switch self {
        case .paper, .system: Color(red: 0.984, green: 0.984, blue: 0.976)   // #FBFBF9
        case .sepia: Color(red: 0.957, green: 0.925, blue: 0.851)            // #F4ECD9
        case .night: Kiswah.black
        }
    }
    var ink: Color {
        switch self {
        case .paper, .system: Color(red: 0.106, green: 0.102, blue: 0.094)   // #1B1A18
        case .sepia: Color(red: 0.200, green: 0.161, blue: 0.110)            // #33291C
        case .night: Color(red: 0.914, green: 0.894, blue: 0.847)            // #E9E4D8
        }
    }
    var secondaryInk: Color { ink.opacity(0.58) }
    /// the gold reads darker on light grounds so it keeps contrast
    var gold: Color { self == .night ? Kiswah.gold : Color(red: 0.522, green: 0.400, blue: 0.122) }  // #85661F on paper ≥ 4.5:1
    var isDark: Bool { self == .night }
    /// vermilion re-cut per ground: text-strength on paper and sepia, the bright knot on night
    var mistake: Color { self == .night ? Color(red: 0.937, green: 0.396, blue: 0.314) : Color(red: 0.722, green: 0.200, blue: 0.122) }  // #EF6550 / #B8331F
    var hint: Color { self == .night ? Kiswah.hint : Color(red: 0.604, green: 0.408, blue: 0.031) }  // #9A6808 on light
    /// one step off the ground: the tray, cards, the pressed row
    var raised: Color {
        switch self {
        case .paper, .system: Color(red: 0.949, green: 0.945, blue: 0.929)   // #F2F1ED
        case .sepia: Color(red: 0.925, green: 0.886, blue: 0.796)            // #ECE2CB
        case .night: Kiswah.blackRaised
        }
    }
    var hairline: Color { ink.opacity(isDark ? 0.14 : 0.10) }
    /// the gold disc's glyph
    var onGold: Color { isDark ? Kiswah.black : .white }
}

private struct PageThemeKey: EnvironmentKey { static let defaultValue: PageTheme = .paper }
extension EnvironmentValues {
    var pageTheme: PageTheme { get { self[PageThemeKey.self] } set { self[PageThemeKey.self] = newValue } }
}

/// The faint twill of the Kiswah cloth, drawn once behind bars and sheets.
struct WovenBlack: View {
    var body: some View {
        Canvas { ctx, size in
            let step: CGFloat = 5
            var p = Path()
            var x: CGFloat = -size.height
            while x < size.width {
                p.move(to: CGPoint(x: x, y: 0))
                p.addLine(to: CGPoint(x: x + size.height, y: size.height))
                x += step
            }
            ctx.stroke(p, with: .color(Kiswah.weave), lineWidth: 0.6)
        }
        .background(Kiswah.black)
        .accessibilityHidden(true)
    }
}

extension Int {
    /// Arabic-Indic digits
    var arabic: String {
        let d = Array("٠١٢٣٤٥٦٧٨٩")
        return String(String(self).map { $0.isNumber ? d[Int(String($0))!] : $0 })
    }
}

/// Arabic number agreement: ١ → «خطأ واحد», ٢ → «خطآن», ٣–١٠ → «n أخطاء», ١١+ → «n خطأً»
func mistakesPhrase(_ n: Int) -> String {
    switch n {
    case 0: return "لا أخطاء"
    case 1: return "خطأ واحد"
    case 2: return "خطآن"
    case 3...10: return "\(n.arabic) أخطاء"
    default: return "\(n.arabic) خطأً"
    }
}
