import SwiftUI
import TasmeeEngine

// MARK: what kind of mistake

/// The teacher's remarks on one word, named the way a teacher would: the haraka, the letter, a missing word…
struct MistakeKind {
    let title: String
    let symbol: String

    init(_ notes: [Note]) {
        let rules = notes.filter { $0.severity == .jali || $0.severity == .khafi }.map(\.rule)
        let r = rules.first ?? notes.first?.rule ?? ""
        switch r {
        case "vowel": (title, symbol) = ("خطأ في الحركة", "textformat.abc")
        case "letter": (title, symbol) = ("خطأ في الحرف", "character")
        case "dropped": (title, symbol) = ("حرف ناقص", "minus.circle")
        case "added": (title, symbol) = ("زيادة", "plus.circle")
        case "other_word": (title, symbol) = ("كلمة مختلفة", "arrow.left.arrow.right")
        case "word": (title, symbol) = ("كلمة لم تُقرأ", "text.badge.minus")
        case "skipped_ayah": (title, symbol) = ("آية لم تُقرأ", "text.badge.minus")
        case "shadda": (title, symbol) = ("الشدّة", "character")
        case "hamza_light": (title, symbol) = ("الهمزة", "waveform")
        case let x where x.contains("Madd") || x.hasPrefix("madd"): (title, symbol) = ("المدّ", "waveform")
        case "ghunnah", "idgham", "idgham_ghunnah", "ikhfa", "iqlab", "qalqalah": (title, symbol) = ("أحكام التجويد", "waveform")
        default: (title, symbol) = (notes.isEmpty ? "صحيحة" : "تنبيه", "info.circle")
        }
    }
}

/// The printed word with the letter a remark names (and its marks) coloured, and the word as the reader said it
enum MistakeText {
    static let letters: [String: Character] = ["الهمزة": "ء", "الباء": "ب", "التاء": "ت", "الثاء": "ث", "الجيم": "ج", "الحاء": "ح", "الخاء": "خ",
        "الدال": "د", "الذال": "ذ", "الراء": "ر", "الزاي": "ز", "السين": "س", "الشين": "ش", "الصاد": "ص", "الضاد": "ض", "الطاء": "ط",
        "الظاء": "ظ", "العين": "ع", "الغين": "غ", "الفاء": "ف", "القاف": "ق", "الكاف": "ك", "اللام": "ل", "الميم": "م", "النون": "ن",
        "الهاء": "ه", "الواو": "و", "الياء": "ي"]
    static let hamzas: Set<Character> = ["ء", "أ", "إ", "ؤ", "ئ", "ٔ"]

    /// the vowel remark («العين: قرأتها بفتحة، والصواب كسرة»): which letter, and the vowel heard
    static func vowel(_ notes: [Note]) -> (letter: Character, heard: Character)? {
        guard let n = notes.first(where: { $0.rule == "vowel" }),
              let name = n.msg.split(separator: ":").first.map(String.init), let ch = letters[name] else { return nil }
        let heard: Character? = n.msg.contains("بفتحة") ? "\u{064E}" : n.msg.contains("بكسرة") ? "\u{0650}" : n.msg.contains("بضمة") ? "\u{064F}" : nil
        return heard.map { (ch, $0) }
    }

    /// index (in the word's characters) of the letter cluster the remark names
    static func letterIndex(_ word: String, _ ch: Character) -> String.Index? {
        word.firstIndex { c in
            guard let base = c.unicodeScalars.first.map(Character.init) else { return false }
            return base == ch || (ch == "ء" && hamzas.contains(base))
        }
    }

    static func highlighted(_ word: String, notes: [Note], ink: Color, mark: Color) -> AttributedString {
        var a = AttributedString(word)
        a.foregroundColor = ink
        guard let v = vowel(notes), let i = letterIndex(word, v.letter), let r = Range(i...i, in: a) else { return a }
        a[r].foregroundColor = mark
        return a
    }

    /// the word with the heard haraka in place of the right one, on the same letter
    static func asHeard(_ word: String, notes: [Note]) -> String? {
        if let o = notes.first(where: { $0.rule == "other_word" }) { return o.heard.isEmpty ? nil : o.heard }
        guard let v = vowel(notes), let i = letterIndex(word, v.letter) else { return nil }
        let cluster = word[i]
        var scalars = cluster.unicodeScalars.filter { !(0x064E...0x0650).contains($0.value) && !(0x064B...0x064D).contains($0.value) }
        scalars.append(contentsOf: v.heard.unicodeScalars)
        var out = word
        out.replaceSubrange(i...i, with: String(String.UnicodeScalarView(scalars)))
        return out
    }
}

// MARK: the remark

/// One word, fully: as printed with the letter at fault coloured, what kind of mistake, what was heard against
/// what is written, the reader's own voice, and «أعد الآية». Moves through the session's mistakes in place.
struct MistakeSheet: View {
    let mushaf: Mushaf
    let word: Int
    let session: ReciteSession
    let onRetry: (Int) -> Void
    let onGo: (Int) -> Void
    @Environment(\.pageTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var listen = Listen.shared

    var body: some View {
        let mark = session.marks[word]
        let notes = mark?.notes ?? []
        let wrong = mark?.state == .wrong
        let kind = MistakeKind(notes)
        let list = session.mistakes
        let at = list.firstIndex(of: word)
        let s = mushaf.surah(ofWord: word)
        VStack(spacing: 0) {
            // where, and the way through the session's mistakes
            HStack {
                navButton("chevron.right", "الخطأ السابق", at.flatMap { $0 > 0 ? list[$0 - 1] : nil })
                Spacer()
                VStack(spacing: 2) {
                    Text("سورة \(s.ar) · الآية \(mushaf.ayahNumber(ofWord: word).arabic)")
                        .font(.footnote.weight(.medium)).foregroundStyle(theme.secondaryInk)
                    if let at, list.count > 1 {
                        Text("\((at + 1).arabic) من \(list.count.arabic)").font(.caption.monospacedDigit()).foregroundStyle(theme.secondaryInk)
                    }
                }
                Spacer()
                navButton("chevron.left", "الخطأ التالي", at.flatMap { $0 + 1 < list.count ? list[$0 + 1] : nil })
            }
            .padding(.top, 14)

            Text(MistakeText.highlighted(mushaf.words[word], notes: notes, ink: wrong ? theme.ink : theme.ink, mark: theme.mistake))
                .font(.custom(mushaf.fontName, fixedSize: 52))
                .padding(.top, 10)
                .accessibilityLabel(mushaf.words[word])

            Text(kind.title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(wrong ? theme.mistake : theme.hint)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(Capsule().fill((wrong ? theme.mistake : theme.hint).opacity(0.1)))
                .padding(.top, 6)

            // what was said against what is written
            if let heard = MistakeText.asHeard(mushaf.words[word], notes: notes) {
                HStack(spacing: 0) {
                    compare("قرأتَ", heard, theme.mistake)
                    Rectangle().fill(theme.hairline).frame(width: 0.5).padding(.vertical, 12)
                    compare("الصواب", mushaf.words[word], theme.ink)
                }
                .frame(height: 96)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.raised))
                .padding(.top, 18)
            }

            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(notes.enumerated()), id: \.offset) { _, n in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Circle().fill(n.severity == .jali || n.severity == .khafi ? theme.mistake : theme.hint).frame(width: 6, height: 6)
                            .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 5 }
                        Text(n.msg).font(.body).foregroundStyle(theme.ink).fixedSize(horizontal: false, vertical: true)
                    }
                }
                if notes.isEmpty {
                    Text("قرأتَها صحيحة").font(.body).foregroundStyle(theme.gold)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 18)

            Spacer(minLength: 16)

            // the reader's voice beside the sheikh's, on this word
            if session.canPlay(word) || listen.available {
                HStack(spacing: 10) {
                    if session.canPlay(word) {
                        Button { session.play(word) } label: {
                            Label(session.playing == word ? "يُشغَّل…" : "قراءتك", systemImage: "person.wave.2")
                                .font(.body.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 50)
                        }
                        .buttonStyle(.bordered)
                        .tint(theme.ink)
                    }
                    if listen.available {
                        Button { listen.playSample(word: word) } label: {
                            Label(listen.sample == word ? "يُشغَّل…" : "الشيخ \(listen.reciter.short)", systemImage: "speaker.wave.2")
                                .font(.body.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 50)
                        }
                        .buttonStyle(.bordered)
                        .tint(theme.gold)
                    }
                }
                .buttonBorderShape(.roundedRectangle(radius: 14))
                .padding(.bottom, 4)
                if listen.available {
                    Button { listen.playSample(word: word, wholeAyah: true) } label: {
                        Text("اسمع الآية كاملة بصوت الشيخ").font(.footnote.weight(.semibold)).foregroundStyle(theme.secondaryInk)
                            .frame(minHeight: 36)
                    }
                    .buttonStyle(.plain)
                    .padding(.bottom, 4)
                }
                if let e = listen.error, listen.sample == nil {
                    Text(e).font(.caption).foregroundStyle(theme.secondaryInk).padding(.bottom, 4)
                }
            }

            HStack(spacing: 10) {
                Button { onRetry(word) } label: {
                    Label("أعد الآية", systemImage: "arrow.counterclockwise")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(.borderedProminent)
                .tint(theme.gold)
                .foregroundStyle(theme.onGold)
            }
            .buttonBorderShape(.roundedRectangle(radius: 14))
            .padding(.bottom, 8)
        }
        .padding(.horizontal, 22)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.ground.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(theme.ground)
        .preferredColorScheme(theme.isDark ? .dark : .light)
    }

    private func compare(_ label: String, _ w: String, _ color: Color) -> some View {
        VStack(spacing: 4) {
            Text(label).font(.caption.weight(.semibold)).foregroundStyle(theme.secondaryInk)
            Text(w).font(.custom(mushaf.fontName, fixedSize: 34)).foregroundStyle(color)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func navButton(_ icon: String, _ label: String, _ target: Int?) -> some View {
        Button { if let target { onGo(target) } } label: {
            Image(systemName: icon).font(.system(size: 15, weight: .semibold))
                .foregroundStyle(target == nil ? theme.hairline : theme.ink)
                .frame(width: 44, height: 44)
        }
        .disabled(target == nil)
        .accessibilityLabel(label)
    }
}

// MARK: the review

/// After a session: how much was read, how many mistakes, and each one by its word — tap to see it on the page.
struct SummarySheet: View {
    let mushaf: Mushaf
    let session: ReciteSession
    let onOpen: (Int) -> Void
    let onClear: () -> Void
    @Environment(\.pageTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let list = session.mistakes
        let read = session.marks.count
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 0) {
                        stat(read.arabic, read == 1 ? "كلمة سُمِّعت" : "كلمة سُمِّعت", theme.ink)
                        Rectangle().fill(theme.hairline).frame(width: 0.5, height: 44)
                        stat(list.count.arabic, list.isEmpty ? "لا أخطاء" : (list.count == 1 ? "خطأ" : list.count == 2 ? "خطآن" : "أخطاء"),
                             list.isEmpty ? theme.gold : theme.mistake)
                    }
                    .padding(.vertical, 10)
                    .listRowBackground(theme.raised)
                }
                if !list.isEmpty {
                    Section("الأخطاء بترتيب القراءة") {
                        ForEach(list, id: \.self) { w in
                            Button { onOpen(w) } label: { row(w) }
                                .listRowBackground(theme.raised)
                        }
                    }
                } else {
                    Section {
                        Text("ما شاء الله، قراءة صحيحة. تابع من حيث وقفت.")
                            .font(.body).foregroundStyle(theme.ink)
                            .listRowBackground(theme.raised)
                    }
                }
                Section {
                    Button(role: .destructive) { onClear() } label: {
                        Text("امسح العلامات وابدأ من جديد").frame(maxWidth: .infinity)
                    }
                    .listRowBackground(theme.raised)
                }
            }
            .scrollContentBackground(.hidden)
            .background(theme.ground.ignoresSafeArea())
            .navigationTitle("مراجعة التسميع")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("تم") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(theme.ground)
        .preferredColorScheme(theme.isDark ? .dark : .light)
        .tint(theme.gold)
    }

    private func stat(_ n: String, _ label: String, _ color: Color) -> some View {
        VStack(spacing: 2) {
            Text(n).font(.title.weight(.semibold).monospacedDigit()).foregroundStyle(color)
            Text(label).font(.footnote).foregroundStyle(theme.secondaryInk)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func row(_ w: Int) -> some View {
        let notes = session.marks[w]?.notes ?? []
        let k = MistakeKind(notes)
        return HStack(spacing: 14) {
            Text(mushaf.words[w])
                .font(.custom(mushaf.fontName, size: 26, relativeTo: .title3))
                .foregroundStyle(theme.mistake)
                .frame(minWidth: 70, alignment: .leading)
            VStack(alignment: .leading, spacing: 3) {
                Text(k.title).font(.subheadline.weight(.semibold)).foregroundStyle(theme.ink)
                Text(notes.first?.msg ?? "").font(.footnote).foregroundStyle(theme.secondaryInk).lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            Text("\(mushaf.surah(ofWord: w).ar) \(mushaf.ayahNumber(ofWord: w).arabic)")
                .font(.caption.monospacedDigit()).foregroundStyle(theme.secondaryInk)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}
