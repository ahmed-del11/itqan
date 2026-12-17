import SwiftUI
import TasmeeEngine

/// The root. The page is the app: a quiet header and a bottom bar drawn in the page's own ground, the mushaf
/// between them, and one gold disc to start listening. Mistakes surface in a tray just above the bar.
struct ReaderView: View {
    @Environment(Settings.self) private var settings
    @Environment(\.colorScheme) private var scheme
    let mushaf: Mushaf
    @State private var session = ReciteSession.shared
    @State private var showIndex = false
    @State private var showSettings = false
    @State private var detail: Int? = nil
    @State private var position: Int? = nil
    @State private var trayWord: Int? = nil
    @State private var listen = Listen.shared
    @State private var showListen = false

    private var theme: PageTheme { settings.theme.resolved(scheme) }
    private var page: Int { min(max(0, settings.page), mushaf.pageCount - 1) }
    private var listening: Bool { session.phase == .listening || session.phase == .checking }

    var body: some View {
        VStack(spacing: 0) {
            ReaderHeader(mushaf: mushaf, page: page, theme: theme, status: statusText, listening: listening,
                         band: session.band(page: page)) { if !session.marks.isEmpty { session.showSummary = true } }
            content
                .overlay(alignment: .bottom) { tray }
            if listen.open && !listening {
                PlayerStrip(mushaf: mushaf, listen: listen, theme: theme) { showListen = true }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            bottomBar
        }
        .background(theme.ground.ignoresSafeArea())
        .environment(\.pageTheme, theme)
        .preferredColorScheme(theme.isDark ? .dark : .light)
        .tint(theme.gold)
        .animation(.snappy(duration: 0.32), value: trayWord)
        .animation(.snappy(duration: 0.32), value: listen.open)
        .animation(.easeOut(duration: 0.25), value: session.phase)
        .sensoryFeedback(.warning, trigger: session.mistakeTick)
        .sheet(isPresented: $showIndex) {
            IndexSheet(mushaf: mushaf, current: page) { p in settings.page = p; position = p; showIndex = false }
                .environment(\.pageTheme, theme)
        }
        .sheet(isPresented: $showSettings) { SettingsSheet().environment(\.pageTheme, theme) }
        .sheet(isPresented: $showListen) {
            ListenOptionsSheet(mushaf: mushaf, listen: listen).environment(\.pageTheme, theme)
                .presentationDetents([.medium, .large])
        }
        .sheet(item: Binding(get: { detail.map { WordRef(id: $0) } }, set: { detail = $0?.id })) { ref in
            MistakeSheet(mushaf: mushaf, word: ref.id, session: session) { w in
                detail = nil
                session.retry(ayahOf: w)
            } onGo: { w in
                detail = w
                let p = mushaf.page(ofWord: w)
                if p != settings.page { settings.page = p; position = p }
            }
            .environment(\.pageTheme, theme)
        }
        .sheet(isPresented: Bindable(session).showSummary) {
            SummarySheet(mushaf: mushaf, session: session) { w in
                session.showSummary = false
                let p = mushaf.page(ofWord: w)
                if p != settings.page { settings.page = p; position = p }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { detail = w }
            } onClear: {
                session.showSummary = false
                session.clearMarks()
            }
            .environment(\.pageTheme, theme)
        }
        .onChange(of: session.latestMistake) { _, w in
            trayWord = w
            guard let w else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 8) { if trayWord == w && detail == nil { trayWord = nil } }
        }
        .onChange(of: session.foundElsewhere) { _, p in
            if let p { settings.page = p; position = p; session.foundElsewhere = nil }
        }
        .onChange(of: listen.word) { _, w in
            // the page follows the sheikh
            guard listen.open, let w else { return }
            let p = mushaf.page(ofWord: w)
            if p != settings.page { settings.page = p; position = p }
        }
        .onAppear {
            listen.bind(mushaf: mushaf)
            position = page
            // screenshots: -open index | settings | detail | summary
            let a = ProcessInfo.processInfo.arguments
            if let i = a.firstIndex(of: "-open"), i + 1 < a.count {
                let what = a[i + 1]
                DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
                    switch what {
                    case "index": showIndex = true
                    case "settings": showSettings = true
                    case "summary": session.showSummary = true
                    case "sample": listen.playSample(word: mushaf.pageRange(page).lowerBound + 30)
                    case "ikhlas": listen.start(surah: 112, ayah: 1, newRange: true)
                    case "listen": listen.play(fromWord: mushaf.pageRange(page).lowerBound)
                    case "listenOptions": listen.play(fromWord: mushaf.pageRange(page).lowerBound); showListen = true
                    default: detail = session.mistakes.first
                    }
                }
            }
        }
        .onChange(of: settings.page) { _, p in if position != p { position = p }; session.pageChanged(p) }
    }

    // MARK: the tray: the newest mistake while reading, the review when done

    @ViewBuilder private var tray: some View {
        if listen.open && !listening {
            EmptyView()
        } else if let w = trayWord, let m = session.marks[w], m.state == .wrong {
            MistakeTray(mushaf: mushaf, word: w, mark: m, theme: theme, canPlay: session.canPlay(w),
                        playing: session.playing == w) {
                detail = w
            } onPlay: { session.play(w) } onClose: { trayWord = nil }
            .padding(.horizontal, 12)
            .padding(.bottom, 10)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .id(w)
        } else if !listening && !session.marks.isEmpty && !session.showSummary {
            Button { session.showSummary = true } label: {
                HStack(spacing: 8) {
                    Circle().fill(session.mistakeCount == 0 ? theme.gold : theme.mistake).frame(width: 7, height: 7)
                    Text(session.mistakeCount == 0 ? "لا أخطاء · عرض المراجعة" : "\(mistakesPhrase(session.mistakeCount)) · راجعها")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(theme.ink)
                }
                .padding(.horizontal, 18)
                .frame(height: 44)
                .background(Capsule().fill(theme.raised))
                .overlay(Capsule().stroke(theme.hairline, lineWidth: 0.5))
                .shadow(color: .black.opacity(theme.isDark ? 0.4 : 0.08), radius: 10, y: 4)
            }
            .buttonStyle(.plain)
            .padding(.bottom, 12)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    // MARK: bottom bar

    private var bottomBar: some View {
        HStack(alignment: .center) {
            HStack(spacing: 4) {
                barButton("list.bullet", "الفهرس") { showIndex = true }
                if listen.available {
                    barButton(listen.open ? "headphones.circle.fill" : "headphones", "استمع إلى الشيخ") {
                        if listen.open { listen.close() } else { listen.play(fromWord: mushaf.pageRange(page).lowerBound) }
                    }
                }
            }
            .frame(width: 100, alignment: .leading)
            Spacer()
            MicButton(phase: session.phase, level: session.level, enabled: settings.checkRiwaya != nil, theme: theme) {
                session.toggle(page: page)
            }
            Spacer()
            barButton("textformat.size", "الإعدادات") { showSettings = true }
                .frame(width: 100, alignment: .trailing)
        }
        .padding(.horizontal, 26)
        .padding(.top, 6)
        .padding(.bottom, 0)
        .frame(maxWidth: .infinity)
        .background(theme.ground.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { Rectangle().fill(theme.hairline).frame(height: 0.5) }
    }

    private var statusText: String? {
        switch session.phase {
        case .loading: return "يُجهَّز المصحّح…"
        case .denied: return "اسمح بالميكروفون من إعدادات الجهاز"
        case .unavailable(let m): return m
        case .listening, .checking: return session.notice ?? "أسمعك…"
        case .idle:
            if settings.checkRiwaya == nil { return "التصحيح متاح لحفص وورش" }
            return session.notice
        }
    }

    private func barButton(_ icon: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 18, weight: .regular)).foregroundStyle(theme.secondaryInk)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(label)
    }

    // MARK: the mushaf

    @ViewBuilder private var content: some View {
        let focus = detail ?? (listening ? session.cursor : (listen.open ? listen.word : trayWord))
        let hide = settings.hideMode != .off  // while reading, the gold ground follows the voice
        if settings.displayMode == .page {
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(0..<mushaf.pageCount, id: \.self) { p in
                        PageView(mushaf: mushaf, page: p, theme: theme, marks: session.marks,
                                 hideFrom: hide ? hideStart(p) : nil, veil: settings.hideMode.veil, focus: focus) { w in
                            tapped(w)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .containerRelativeFrame(.horizontal)
                        .id(p)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollIndicators(.hidden)
            .scrollPosition(id: $position)
            .onChange(of: position) { _, p in if let p, p != settings.page { settings.page = p } }
        } else {
            FlowReader(mushaf: mushaf, theme: theme, startPage: page, marks: session.marks, size: settings.flowSize, focus: focus,
                       hideFrom: hide ? (session.lastJudged.map { $0 + 1 } ?? mushaf.pageRange(page).lowerBound) : nil,
                       veil: settings.hideMode.veil) { w in
                tapped(w)
            } onPage: { p in if p != settings.page { settings.page = p } }
        }
    }

    /// a marked word opens its correction; while the sheikh recites, any word moves him to its ayah
    private func tapped(_ w: Int) {
        if session.marks[w] != nil { detail = w }
        else if listen.open { listen.play(fromWord: w) }
    }

    private func hideStart(_ p: Int) -> Int {
        let r = mushaf.pageRange(p)
        if let l = session.lastJudged, r.contains(l) || l >= r.upperBound { return l + 1 }
        return r.lowerBound
    }
}

struct WordRef: Identifiable { let id: Int }

// MARK: header

/// Surah name in the mushaf's own face, juz and page (or, while listening, what the teacher is doing), and one
/// gold hairline under it that fills as the page is recited, with a vermilion tick at each mistake.
struct ReaderHeader: View {
    let mushaf: Mushaf
    let page: Int
    let theme: PageTheme
    let status: String?
    let listening: Bool
    let band: (progress: Double, knots: [(Double, Int)])
    let onBand: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let r = mushaf.pageRange(page)
        let s = mushaf.surah(ofWord: r.lowerBound)
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                Text("سورة \(s.ar)")
                    .font(.custom(mushaf.fontName, size: 21, relativeTo: .headline))
                    .foregroundStyle(theme.ink)
                    .lineLimit(1)
                Spacer(minLength: 8)
                if let status {
                    HStack(spacing: 7) {
                        if listening { ListeningDot(color: theme.gold, still: reduceMotion) }
                        Text(status).font(.footnote.weight(.semibold)).foregroundStyle(listening ? theme.gold : theme.secondaryInk)
                            .lineLimit(1)
                    }
                    .transition(.opacity)
                } else {
                    Text("الجزء \(mushaf.juz(ofWord: r.lowerBound).arabic)  ·  ص \((page + 1).arabic)")
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(theme.secondaryInk)
                        .transition(.opacity)
                }
            }
            .frame(height: 44)
            .padding(.horizontal, 20)
            .accessibilityElement(children: .combine)

            // the page's thread
            GeometryReader { g in
                let w = g.size.width
                ZStack(alignment: .trailing) {
                    Rectangle().fill(theme.hairline).frame(height: 1)
                    Rectangle().fill(theme.gold).frame(width: max(0, w * band.progress), height: 2)
                        .animation(.easeOut(duration: 0.5), value: band.progress)
                    ForEach(band.knots, id: \.1) { k in
                        Capsule().fill(theme.mistake).frame(width: 3, height: 9)
                            .offset(x: -w * k.0)
                    }
                }
                .frame(width: w, height: 10)
                .environment(\.layoutDirection, .leftToRight)
            }
            .frame(height: 10)
            .contentShape(Rectangle())
            .onTapGesture(perform: onBand)
            .accessibilityLabel("ما سُمِّع من الصفحة")
            .accessibilityValue("\(Int(band.progress * 100))٪، \(mistakesPhrase(band.knots.count))")
            .accessibilityAddTraits(.isButton)
        }
        .background(theme.ground.ignoresSafeArea(edges: .top))
    }
}

/// a gold dot that breathes while the app is listening
struct ListeningDot: View {
    let color: Color
    let still: Bool
    @State private var on = false
    var body: some View {
        Circle().fill(color).frame(width: 7, height: 7)
            .opacity(still ? 1 : (on ? 1 : 0.35))
            .scaleEffect(still ? 1 : (on ? 1 : 0.7))
            .onAppear { if !still { withAnimation(.easeInOut(duration: 0.9).repeatForever()) { on = true } } }
    }
}

// MARK: mic

/// The gold disc: rest (gold, mic), listening (ring breathes with the voice, stop), checking.
struct MicButton: View {
    let phase: ReciteSession.Phase
    let level: Float
    let enabled: Bool
    let theme: PageTheme
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var active: Bool { phase == .listening || phase == .checking }

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .stroke(theme.gold.opacity(active ? 0.35 : 0), lineWidth: 6)
                    .scaleEffect(reduceMotion ? 1.12 : 1.04 + CGFloat(level) * 0.28)
                    .animation(.easeOut(duration: 0.12), value: level)
                Circle().fill(theme.gold)
                if phase == .loading {
                    ProgressView().tint(theme.onGold)
                } else {
                    Image(systemName: active ? "stop.fill" : "mic.fill")
                        .font(.system(size: active ? 16 : 20, weight: .semibold))
                        .foregroundStyle(theme.onGold)
                        .contentTransition(.symbolEffect(.replace))
                }
            }
            .frame(width: 50, height: 50)
            .opacity(enabled ? 1 : 0.35)
        }
        .buttonStyle(.plain)
        .disabled(!enabled || phase == .loading)
        .accessibilityLabel(active ? "إيقاف الاستماع" : "ابدأ التسميع")
        .sensoryFeedback(.impact(weight: .medium), trigger: active)
    }
}

// MARK: tray

/// The newest mistake, compact: the word as printed (in vermilion), what kind of mistake, the teacher's line,
/// and the reader's own voice one tap away. Tapping it opens the full remark.
struct MistakeTray: View {
    let mushaf: Mushaf
    let word: Int
    let mark: WordMark
    let theme: PageTheme
    let canPlay: Bool
    let playing: Bool
    let onOpen: () -> Void
    let onPlay: () -> Void
    let onClose: () -> Void

    var body: some View {
        let k = MistakeKind(mark.notes)
        HStack(spacing: 14) {
            Text(mushaf.words[word])
                .font(.custom(mushaf.fontName, fixedSize: 30))
                .foregroundStyle(theme.mistake)
                .padding(.vertical, 4)
            VStack(alignment: .leading, spacing: 3) {
                Text(k.title).font(.caption.weight(.bold)).foregroundStyle(theme.mistake)
                Text(mark.notes.first?.msg ?? "").font(.subheadline).foregroundStyle(theme.ink)
                    .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if canPlay {
                Button(action: onPlay) {
                    Image(systemName: playing ? "speaker.wave.2.fill" : "play.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(theme.ink)
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(theme.ground))
                        .overlay(Circle().stroke(theme.hairline, lineWidth: 0.5))
                }
                .buttonStyle(.plain)
                .frame(width: 44, height: 44)
                .accessibilityLabel("اسمع قراءتك لهذه الكلمة")
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 10)
        .padding(.vertical, 8)
        .frame(minHeight: 64)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(theme.raised))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(theme.hairline, lineWidth: 0.5))
        .shadow(color: .black.opacity(theme.isDark ? 0.45 : 0.10), radius: 14, y: 6)
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpen)
        .gesture(DragGesture(minimumDistance: 12).onEnded { if $0.translation.height > 20 { onClose() } })
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(k.title): \(mushaf.words[word]). \(mark.notes.first?.msg ?? "")")
        .accessibilityHint("اضغط لعرض التصحيح")
        .accessibilityAddTraits(.isButton)
    }
}
