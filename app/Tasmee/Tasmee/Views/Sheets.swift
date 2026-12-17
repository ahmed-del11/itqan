import SwiftUI
import TasmeeEngine

// MARK: index

/// Surahs and ajza. The current juz leads; the rest stays one scroll away. A dot's size is how much of the surah
/// has been recited to the app (one fixed ramp), a vermilion count how many words were wrong last time.
struct IndexSheet: View {
    let mushaf: Mushaf
    let current: Int
    let go: (Int) -> Void
    @State private var tab = 0
    @State private var query = ""
    @Environment(\.dismiss) private var dismiss
    @Environment(\.pageTheme) private var theme
    private let progress = ProgressStore.shared

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
            List {
                if tab == 0 {
                    ForEach(filtered) { s in
                        Button { go(mushaf.page(ofSurah: s.n)) } label: { surahRow(s) }
                            .listRowBackground(isCurrent(s) ? theme.gold.opacity(theme.isDark ? 0.16 : 0.10) : Color.clear)
                            .id("s\(s.n)")
                    }
                } else {
                    ForEach(1...max(1, mushaf.juzStarts.count), id: \.self) { j in
                        let w = mushaf.juzStarts.isEmpty ? 0 : mushaf.juzStarts[j - 1]
                        let s = mushaf.surah(ofWord: w)
                        Button { go(mushaf.page(ofWord: w)) } label: {
                            HStack(spacing: 14) {
                                NumberRing(n: j)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("الجزء \(j.arabic)").font(.body.weight(.medium)).foregroundStyle(.primary)
                                    Text("يبدأ في سورة \(s.ar) · الآية \(mushaf.ayahNumber(ofWord: w).arabic)").font(.footnote).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text("ص \((mushaf.page(ofWord: w) + 1).arabic)").font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 4)
                        }
                        .listRowBackground(mushaf.juz(ofWord: mushaf.pageRange(current).lowerBound) == j ? theme.gold.opacity(theme.isDark ? 0.16 : 0.10) : Color.clear)
                        .id("j\(j)")
                    }
                }
            }
            .onAppear { scrollToCurrent(proxy) }
            .onChange(of: tab) { _, _ in scrollToCurrent(proxy) }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(theme.ground.ignoresSafeArea())
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "ابحث عن سورة")
            .navigationTitle("الفهرس")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Picker("", selection: $tab) { Text("السور").tag(0); Text("الأجزاء").tag(1) }
                        .pickerStyle(.segmented).frame(width: 220)
                }
                ToolbarItem(placement: .confirmationAction) { Button("تم") { dismiss() } }
            }
        }
        .preferredColorScheme(theme.isDark ? .dark : .light)
        .tint(theme.gold)
    }

    private func scrollToCurrent(_ proxy: ScrollViewProxy) {
        let w = mushaf.pageRange(current).lowerBound
        let id = tab == 0 ? "s\(mushaf.surah(ofWord: w).n)" : "j\(mushaf.juz(ofWord: w))"
        DispatchQueue.main.async { proxy.scrollTo(id, anchor: .center) }
    }

    private var filtered: [Mushaf.Surah] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return mushaf.surahs }
        let strip = { (s: String) in s.unicodeScalars.filter { !(0x064B...0x065F).contains($0.value) && $0.value != 0x0670 }.map(String.init).joined() }
        return mushaf.surahs.filter { strip($0.ar).contains(strip(q)) || $0.en.localizedCaseInsensitiveContains(q) || String($0.n) == q }
    }

    private func isCurrent(_ s: Mushaf.Surah) -> Bool { mushaf.surah(ofWord: mushaf.pageRange(current).lowerBound).n == s.n }

    private func surahRow(_ s: Mushaf.Surah) -> some View {
        let words = (s.n < mushaf.surahStarts.count ? mushaf.surahStarts[s.n] : mushaf.words.count) - mushaf.surahStarts[s.n - 1]
        let cov = progress.coverage(surah: s.n, words: words)
        let wrong = progress.mistakes(surah: s.n)
        return HStack(spacing: 14) {
            NumberRing(n: s.n)
            VStack(alignment: .leading, spacing: 3) {
                Text(s.ar).font(.custom(mushaf.fontName, size: 22, relativeTo: .body)).foregroundStyle(.primary)
                Text("\(s.makki ? "مكية" : "مدنية") · \(s.ayat.arabic) آية").font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            if wrong > 0 {
                Text(mistakesPhrase(wrong)).font(.caption.weight(.semibold).monospacedDigit()).foregroundStyle(theme.mistake)
                    .padding(.bottom, 2)
                    .overlay(alignment: .bottom) { Capsule().fill(theme.mistake).frame(height: 1.5) }
            }
            MemoryDot(coverage: cov)
            Text("ص \((mushaf.page(ofSurah: s.n) + 1).arabic)").font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                .frame(minWidth: 44, alignment: .trailing)
        }
        .padding(.vertical, 4)
    }
}

/// a number in a thin gold ring
struct NumberRing: View {
    let n: Int
    @Environment(\.pageTheme) private var theme
    var body: some View {
        Text(n.arabic)
            .font(.footnote.weight(.semibold).monospacedDigit())
            .foregroundStyle(theme.gold)
            .frame(width: 38, height: 38)
            .overlay(Circle().stroke(theme.gold.opacity(0.6), lineWidth: 1))
    }
}

/// how much was recited, as dot diameter on one fixed ramp (none, a little, half, all)
struct MemoryDot: View {
    let coverage: Double
    @Environment(\.pageTheme) private var theme
    var body: some View {
        let d: CGFloat = coverage <= 0 ? 0 : coverage < 0.34 ? 5 : coverage < 0.67 ? 8 : 11
        Circle().fill(theme.gold).frame(width: d, height: d).frame(width: 14, height: 14)
            .accessibilityLabel(coverage <= 0 ? "لم تُسمَّع" : "سُمِّع \(Int(coverage * 100))٪")
    }
}

// MARK: settings

struct SettingsSheet: View {
    @Environment(Settings.self) private var settings
    @Environment(\.pageTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var s = settings
        NavigationStack {
            Form {
                Section {
                    Picker("الرواية", selection: $s.riwayah) {
                        ForEach(Mushaf.riwayat, id: \.key) { r in Text(r.name).tag(r.key) }
                    }
                    Picker("طريقة العرض", selection: $s.displayMode) {
                        ForEach(DisplayMode.allCases) { Text($0.title).tag($0) }
                    }
                    if s.displayMode == .flow {
                        VStack(alignment: .leading) {
                            Text("حجم الخط")
                            Slider(value: $s.flowSize, in: 20...48, step: 2) { Text("حجم الخط") }
                                minimumValueLabel: { Text("ا").font(.footnote) } maximumValueLabel: { Text("ا").font(.title2) }
                        }
                    }
                } header: { Text("المصحف") } footer: {
                    Text("نصوص مجمع الملك فهد لطباعة المصحف الشريف وخطوطه، لكل رواية.")
                }

                Section {
                    Picker("مستوى التصحيح", selection: $s.level) {
                        Text("الأخطاء الواضحة").tag(TasmeeEngine.Level.basic)
                        Text("مع أحكام التجويد").tag(TasmeeEngine.Level.tajweed)
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                    Picker("الآيات أثناء التسميع", selection: $s.hideMode) {
                        ForEach(HideMode.allCases) { Text($0.title).tag($0) }
                    }
                } header: { Text("التسميع") } footer: {
                    Text(s.level == .basic
                         ? "يصحّح الحركات والحروف والهمزات والكلمات المنسية أو الزائدة، ولا يعلّق على أحكام التجويد. لا يُعِدّ خطأً ما لم يتأكد منه."
                         : "يضيف المدود والغنّة والقلقلة والإخفاء. هذه أدق، وقد يخطئ فيها أحيانًا.")
                    + (s.checkRiwaya == nil ? Text("\nالتصحيح متاح لروايتي حفص وورش فقط.") : Text(""))
                }

                Section("المظهر") {
                    Picker("الصفحة", selection: $s.theme) {
                        ForEach(PageTheme.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }

                Section("عن التطبيق") {
                    LabeledContent("يعمل دون إنترنت", value: "التصحيح كله على جهازك")
                    LabeledContent("التلاوات", value: "تُنزَّل أول مرة من quran.com")
                    LabeledContent("الصوت", value: "يبقى في الذاكرة لتسمعه، ولا يُحفظ ولا يُرسل")
                    NavigationLink("المصادر والتراخيص") { CreditsView() }
                }
            }
            .navigationTitle("الإعدادات")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("تم") { dismiss() } } }
        }
        .preferredColorScheme(theme.isDark ? .dark : .light)
        .tint(theme.gold)
    }
}

struct CreditsView: View {
    var body: some View {
        List {
            credit("نص المصحف وخطوطه", "مجمع الملك فهد لطباعة المصحف الشريف — عبر مشروع quran-ws/quran-text (CC BY 4.0)")
            credit("نموذج الاستماع", "HisnLabs tajweed-v2 (Apache-2.0)، مبني على Whisper-base المدرَّب على التلاوة (tarteel-ai)")
            credit("الرسم الصوتي", "quran-transcript (MIT)")
            credit("فهرس السور", "Tanzil.net metadata (CC BY 3.0)")
        }
        .navigationTitle("المصادر")
    }
    private func credit(_ t: String, _ d: String) -> some View {
        VStack(alignment: .leading, spacing: 4) { Text(t).font(.body.weight(.medium)); Text(d).font(.footnote).foregroundStyle(.secondary) }
            .padding(.vertical, 4)
    }
}

