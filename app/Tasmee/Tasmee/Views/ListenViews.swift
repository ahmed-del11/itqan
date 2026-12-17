import SwiftUI

/// The listening strip above the bar: where the sheikh is, and the few controls a listener reaches for.
struct PlayerStrip: View {
    let mushaf: Mushaf
    let listen: Listen
    let theme: PageTheme
    let onOptions: () -> Void

    var body: some View {
        let s = mushaf.surahs[listen.surah - 1]
        VStack(spacing: 4) {
            HStack(spacing: 0) {
                small("xmark", "إغلاق") { listen.close() }
                Spacer(minLength: 0)
                VStack(spacing: 1) {
                    Text("سورة \(s.ar) · الآية \(listen.ayah.arabic)")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(theme.ink)
                    Text(subtitle).font(.caption).foregroundStyle(theme.secondaryInk).lineLimit(1)
                }
                Spacer(minLength: 0)
                small(listen.ayahRepeat == 1 && listen.rangeRepeat == 1 ? "repeat" : "repeat.circle.fill", "التكرار والقارئ", action: onOptions)
            }
            HStack(spacing: 34) {
                small("chevron.right", "الآية السابقة") { listen.previous() }
                Button { listen.toggle() } label: {
                    ZStack {
                        Circle().fill(theme.gold)
                        if listen.loading && !listen.playing {
                            ProgressView().tint(theme.onGold)
                        } else {
                            Image(systemName: listen.playing ? "pause.fill" : "play.fill")
                                .font(.system(size: 20, weight: .semibold)).foregroundStyle(theme.onGold)
                        }
                    }
                    .frame(width: 52, height: 52)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(listen.playing ? "إيقاف مؤقت" : "تشغيل")
                small("chevron.left", "الآية التالية") { listen.next() }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(theme.raised))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(theme.hairline, lineWidth: 0.5))
        .shadow(color: .black.opacity(theme.isDark ? 0.45 : 0.10), radius: 14, y: 6)
    }

    private var subtitle: String {
        if let e = listen.error { return e }
        var parts = [listen.reciter.short]
        if listen.ayahRepeat != 1 { parts.append(listen.ayahRepeat == 0 ? "تكرار الآية دائمًا" : "كل آية \(times(listen.ayahRepeat))") }
        if let z = listen.rangeTo { parts.append("من \(listen.rangeFrom.arabic) إلى \(z.arabic)") }
        if listen.rangeRepeat != 1 { parts.append(listen.rangeRepeat == 0 ? "المقطع دائمًا" : "المقطع \(times(listen.rangeRepeat))") }
        if listen.speed != 1 { parts.append("×\(speedText(listen.speed))") }
        return parts.joined(separator: " · ")
    }

    private func small(_ icon: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 16, weight: .semibold)).foregroundStyle(theme.secondaryInk)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

func times(_ n: Int) -> String {
    switch n { case 1: "مرة"; case 2: "مرتين"; case 3...10: "\(n.arabic) مرات"; default: "\(n.arabic) مرة" }
}

func speedText(_ v: Float) -> String {
    v == 0.75 ? "٠٫٧٥" : v == 1.25 ? "١٫٢٥" : v == 1.5 ? "١٫٥" : "١"
}

/// Who recites, how often, which passage, how fast.
struct ListenOptionsSheet: View {
    let mushaf: Mushaf
    @Bindable var listen: Listen
    @Environment(\.pageTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var stored: Int64 = 0

    var body: some View {
        let n = mushaf.surahs[listen.surah - 1].ayat
        NavigationStack {
            Form {
                Section {
                    Picker("تكرار كل آية", selection: $listen.ayahRepeat) {
                        ForEach(Listen.repeats, id: \.self) { Text($0 == 0 ? "دائمًا" : $0.arabic).tag($0) }
                    }
                    Picker("من الآية", selection: Binding(get: { listen.rangeFrom }, set: { listen.setRange(from: $0, to: listen.rangeTo) })) {
                        ForEach(1...n, id: \.self) { Text($0.arabic).tag($0) }
                    }
                    Picker("إلى الآية", selection: Binding(get: { listen.rangeTo ?? 0 }, set: { listen.setRange(from: listen.rangeFrom, to: $0 == 0 ? nil : $0) })) {
                        Text("آخر السورة").tag(0)
                        ForEach(listen.rangeFrom...n, id: \.self) { Text($0.arabic).tag($0) }
                    }
                    Picker("تكرار المقطع", selection: $listen.rangeRepeat) {
                        ForEach(Listen.repeats, id: \.self) { Text($0 == 0 ? "دائمًا" : $0.arabic).tag($0) }
                    }
                    if listen.rangeTo == nil {
                        Toggle("الانتقال إلى السورة التالية", isOn: $listen.continueNext)
                    }
                } header: { Text("التكرار · سورة \(mushaf.surahs[listen.surah - 1].ar)") } footer: {
                    Text("للحفظ: اختر المقطع، وكرّر كل آية ثم المقطع كله.")
                }

                Section("القارئ") {
                    Picker("القارئ", selection: $listen.reciterID) {
                        ForEach(Listen.reciters) { Text($0.name).tag($0.id) }
                    }
                    .pickerStyle(.navigationLink)
                }

                Section("السرعة") {
                    Picker("السرعة", selection: $listen.speed) {
                        ForEach(Listen.speeds, id: \.self) { Text("×" + speedText($0)).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }

                Section {
                    LabeledContent("على الجهاز", value: ByteCountFormatter.string(fromByteCount: stored, countStyle: .file))
                    if stored > 0 {
                        Button("حذف التلاوات المنزّلة", role: .destructive) { listen.deleteStored(); stored = listen.storedBytes() }
                    }
                } header: { Text("التنزيل") } footer: {
                    Text("تُنزَّل كل سورة أول مرة تسمعها، ثم تعمل دون إنترنت. التلاوات من quran.com.")
                }
            }
            .navigationTitle("الاستماع")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("تم") { dismiss() } } }
            .onAppear { stored = listen.storedBytes() }
        }
        .preferredColorScheme(theme.isDark ? .dark : .light)
        .tint(theme.gold)
    }
}
