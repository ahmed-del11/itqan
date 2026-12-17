import SwiftUI

/// The continuous reading mode: ayat flow at the reader's chosen size, surah by surah, with the same marks.
struct FlowReader: View {
    let mushaf: Mushaf
    let theme: PageTheme
    let startPage: Int
    let marks: [Int: WordMark]
    let size: Double
    var focus: Int? = nil
    var hideFrom: Int? = nil     // memory mode: words from here on are veiled until recited
    var veil: Double = 0.07
    let onWord: (Int) -> Void
    let onPage: (Int) -> Void
    @State private var scrolled: Int? = nil

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(0..<mushaf.pageCount, id: \.self) { p in
                    pageBlock(p).id(p)
                }
            }
            .scrollTargetLayout()
            .padding(.horizontal, 20)
        }
        .scrollPosition(id: $scrolled, anchor: .top)
        .onAppear { scrolled = startPage }
        .onChange(of: scrolled) { _, p in if let p { onPage(p) } }
    }

    @ViewBuilder private func pageBlock(_ p: Int) -> some View {
        let r = mushaf.pageRange(p)
        let f = CGFloat(size)
        VStack(spacing: 10) {
            ForEach(segments(r), id: \.lowerBound) { seg in
                if mushaf.surahStarts.contains(seg.lowerBound) {
                    let s = mushaf.surah(ofWord: seg.lowerBound)
                    SurahBand(surah: s, font: mushaf.fontName, size: min(f, 30), theme: theme)
                        .frame(height: min(f, 30) * 2.1)
                        .padding(.top, 18)
                    if s.basmalah && s.n != 1 {
                        Text("بِسۡمِ ٱللَّهِ ٱلرَّحۡمَٰنِ ٱلرَّحِيمِ").font(.custom(mushaf.fontName, fixedSize: f)).foregroundStyle(theme.ink)
                    }
                }
                WordFlow(spacing: f * 0.28, lineSpacing: f * 0.55) {
                    ForEach(Array(seg), id: \.self) { i in
                        let m = marks[i]
                        Text(mushaf.words[i])
                            .font(.custom(mushaf.fontName, fixedSize: f))
                            .foregroundStyle(m?.state == .wrong ? theme.mistake : theme.ink)
                            .opacity((hideFrom.map { i >= $0 } ?? false) ? veil : 1)
                            .background {
                                if focus == i {
                                    RoundedRectangle(cornerRadius: f * 0.25, style: .continuous).fill(theme.gold.opacity(theme.isDark ? 0.22 : 0.14))
                                        .padding(.horizontal, -f * 0.12).padding(.vertical, -f * 0.05)
                                }
                            }
                            .overlay(alignment: .bottom) { MarkLine(state: m?.state, theme: theme).offset(y: f * 0.18) }
                            .onTapGesture { onWord(i) }
                        if mushaf.isAyahEnd(i) { AyahRosette(number: mushaf.ayahNumber(ofWord: i), size: f, theme: theme) }
                    }
                }
            }
            HStack {
                Rectangle().fill(theme.gold.opacity(0.3)).frame(height: 0.5)
                Text((p + 1).arabic).font(.caption.monospacedDigit()).foregroundStyle(theme.secondaryInk)
                Rectangle().fill(theme.gold.opacity(0.3)).frame(height: 0.5)
            }
            .padding(.vertical, 14)
        }
    }

    /// the page split where surahs start
    private func segments(_ r: Range<Int>) -> [Range<Int>] {
        var cuts = [r.lowerBound]
        for s in mushaf.surahStarts where s > r.lowerBound && s < r.upperBound { cuts.append(s) }
        cuts.append(r.upperBound)
        return zip(cuts, cuts.dropFirst()).map { $0..<$1 }
    }
}

/// Right-to-left wrapping of words (the app runs right to left, so leading = right).
struct WordFlow: Layout {
    var spacing: CGFloat
    var lineSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let W = proposal.width ?? 360
        var x: CGFloat = 0, y: CGFloat = 0, lineH: CGFloat = 0
        for s in subviews {
            let z = s.sizeThatFits(.unspecified)
            if x > 0 && x + z.width > W { y += lineH + lineSpacing; x = 0; lineH = 0 }
            x += z.width + spacing; lineH = max(lineH, z.height)
        }
        return CGSize(width: W, height: y + lineH)
    }

    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        // rows first, then each item centred on its row's axis (rosettes sit on the line, not above it)
        var rows: [[(Int, CGSize)]] = [[]]
        var x: CGFloat = 0
        for (i, s) in subviews.enumerated() {
            let z = s.sizeThatFits(.unspecified)
            if x > 0 && x + z.width > b.width { rows.append([]); x = 0 }
            rows[rows.count - 1].append((i, z)); x += z.width + spacing
        }
        var y = b.minY
        for row in rows {
            let h = row.map(\.1.height).max() ?? 0
            var x: CGFloat = 0
            for (i, z) in row {
                subviews[i].place(at: CGPoint(x: b.minX + x, y: y + (h - z.height) / 2), proposal: ProposedViewSize(z))
                x += z.width + spacing
            }
            y += h + lineSpacing
        }
    }
}
