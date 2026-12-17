import SwiftUI
import UIKit

/// One printed page: 15 justified lines as in the Madinah mushaf, surah headers on a Kiswah band, gold ayah
/// rosettes, and the teacher's marks under the words (form first: solid = mistake, dotted = hint, hairline = heard).
struct PageView: View {
    let mushaf: Mushaf
    let page: Int
    let theme: PageTheme
    let marks: [Int: WordMark]
    let hideFrom: Int?          // memory mode: words from here on are veiled until recited
    var veil: Double = 0.07     // how much of a veiled word shows
    var focus: Int? = nil       // the word the reader is looking at (open remark) or the next to be recited
    let onWord: (Int) -> Void

    var body: some View {
        GeometryReader { geo in
            let rows = mushaf.rows(page: page)
            let W = geo.size.width, H = geo.size.height
            let f = fontSize(rows: rows, width: W, height: H)
            let lineH = H / 15
            let firstPages = page < 2
            VStack(spacing: 0) {
                if firstPages { Spacer(minLength: 0) }
                VStack(spacing: 0) {
                ForEach(rows) { row in
                    switch row.kind {
                    case .header(let s):
                        SurahBand(surah: s, font: mushaf.fontName, size: f, theme: theme)
                            .frame(height: lineH)
                    case .basmalah:
                        Text("بِسۡمِ ٱللَّهِ ٱلرَّحۡمَٰنِ ٱلرَّحِيمِ")
                            .font(.custom(mushaf.fontName, fixedSize: f))
                            .foregroundStyle(theme.ink)
                            .frame(maxWidth: .infinity)
                            .frame(height: lineH)
                            .accessibilityLabel("بسم الله الرحمن الرحيم")
                    case .line(let r):
                        line(r, f: f, width: W, centered: firstPages || isShort(r, f: f, width: W))
                            .frame(height: lineH)
                    }
                }
                }
                .padding(.vertical, firstPages ? lineH * 0.6 : 0)
                .padding(.horizontal, firstPages ? 16 : 0)
                .overlay { if firstPages { OpeningFrame(color: theme.gold) } }
                Spacer(minLength: 0)
            }
            .frame(width: W, height: H)
        }
    }

    // MARK: sizing

    private func uiFont(_ f: CGFloat) -> UIFont { UIFont(name: mushaf.fontName, size: f) ?? .systemFont(ofSize: f) }

    private func naturalWidth(_ r: Range<Int>, f: CGFloat) -> CGFloat {
        let font = uiFont(f)
        var w: CGFloat = 0
        for i in r {
            w += (mushaf.words[i] as NSString).size(withAttributes: [.font: font]).width
            if mushaf.isAyahEnd(i) { w += f * 1.2 }
        }
        return w + CGFloat(max(0, r.count - 1)) * f * 0.22
    }

    private func fontSize(rows: [Mushaf.Row], width W: CGFloat, height H: CGFloat) -> CGFloat {
        let base: CGFloat = 20
        var widest: CGFloat = 1
        for row in rows { if case .line(let r) = row.kind { widest = max(widest, naturalWidth(r, f: base)) } }
        let byWidth = base * W * 0.985 / widest
        let byHeight = H / 15 / 1.75
        return min(byWidth, byHeight, 34)
    }

    private func isShort(_ r: Range<Int>, f: CGFloat, width W: CGFloat) -> Bool { naturalWidth(r, f: f) < W * 0.6 }

    // MARK: a line

    @ViewBuilder private func line(_ r: Range<Int>, f: CGFloat, width W: CGFloat, centered: Bool) -> some View {
        JustifiedLine(justify: !centered, minGap: f * 0.22) {
            ForEach(Array(r), id: \.self) { i in
                word(i, f: f)
                if mushaf.isAyahEnd(i) {
                    AyahRosette(number: mushaf.ayahNumber(ofWord: i), size: f, theme: theme)
                }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .frame(width: W)
    }

    @ViewBuilder private func word(_ i: Int, f: CGFloat) -> some View {
        let m = marks[i]
        let veiled = hideFrom.map { i >= $0 } ?? false
        Text(mushaf.words[i])
            .font(.custom(mushaf.fontName, fixedSize: f))
            .foregroundStyle(m?.state == .wrong ? theme.mistake : theme.ink)
            .opacity(veiled ? veil : 1)
            .background {
                if focus == i {
                    RoundedRectangle(cornerRadius: f * 0.25, style: .continuous).fill(theme.gold.opacity(theme.isDark ? 0.22 : 0.14))
                        .padding(.horizontal, -f * 0.12).padding(.vertical, -f * 0.05)
                }
            }
            .overlay(alignment: .bottom) { MarkLine(state: m?.state, theme: theme).offset(y: f * 0.18) }
            .contentShape(Rectangle())
            .onTapGesture { onWord(i) }
            .accessibilityLabel(mushaf.words[i])
            .accessibilityValue(m.map { $0.state == .wrong ? "خطأ" : $0.state == .hint ? "تنبيه" : "صحيح" } ?? "")
    }
}

/// The mark under a word: state as line form, colour second.
struct MarkLine: View {
    let state: WordMark.State?
    let theme: PageTheme
    var body: some View {
        switch state {
        case .wrong:  // a solid vermilion line with a knot at its centre
            ZStack {
                Capsule().fill(theme.mistake).frame(height: 2.2).padding(.horizontal, 1)
                Circle().fill(theme.mistake).frame(width: 6, height: 6)
            }
        case .hint:
            Line().stroke(theme.hint, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, dash: [1.5, 3.2])).frame(height: 2)
        case .right:
            HeardHairline(color: theme.gold)
        default:
            EmptyView()
        }
    }
}

/// judged right: a gold hairline that settles from 0.55 to a quiet 0.18
struct HeardHairline: View {
    let color: Color
    @State private var settled = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        Rectangle().fill(color.opacity(settled ? 0.18 : 0.55)).frame(height: 0.8).padding(.horizontal, 2)
            .onAppear { withAnimation(reduceMotion ? nil : .easeOut(duration: 2.5)) { settled = true } }
    }
}

struct Line: Shape {
    func path(in r: CGRect) -> Path { var p = Path(); p.move(to: CGPoint(x: r.minX, y: r.midY)); p.addLine(to: CGPoint(x: r.maxX, y: r.midY)); return p }
}

/// Words placed right to left; full lines are justified like the printed page, short lines centred.
struct JustifiedLine: Layout {
    var justify: Bool
    var minGap: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let h = subviews.map { $0.sizeThatFits(.unspecified).height }.max() ?? 0
        return CGSize(width: proposal.width ?? 0, height: h)
    }

    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let total = sizes.reduce(0) { $0 + $1.width }
        let n = CGFloat(max(1, subviews.count - 1))
        let gap = justify && subviews.count > 1 ? max(0, (b.width - total) / n) : minGap
        let used = total + gap * n
        var x = justify ? b.maxX : b.midX + used / 2
        for (i, s) in subviews.enumerated() {
            x -= sizes[i].width
            s.place(at: CGPoint(x: x, y: b.midY - sizes[i].height / 2), proposal: ProposedViewSize(sizes[i]))
            x -= gap
        }
    }
}

/// The end-of-ayah rosette in gold thread.
struct AyahRosette: View {
    let number: Int
    let size: CGFloat
    let theme: PageTheme
    var body: some View {
        ZStack {
            Circle().stroke(theme.gold, lineWidth: max(0.8, size * 0.045))
            Circle().inset(by: size * 0.11).stroke(theme.gold.opacity(0.55), lineWidth: max(0.5, size * 0.025))
            Text(number.arabic)
                .font(.system(size: size * (number > 99 ? 0.40 : 0.46), weight: .semibold))
                .foregroundStyle(theme.gold)
                .minimumScaleFactor(0.6)
        }
        .frame(width: size * 0.98, height: size * 0.98)
        .accessibilityLabel("الآية \(number.arabic)")
    }
}

/// A surah opens under a band of Kiswah black with the hizam's gold thread.
struct SurahBand: View {
    let surah: Mushaf.Surah
    let font: String
    let size: CGFloat
    let theme: PageTheme
    var body: some View {
        ZStack {
            WovenBlack()
                .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
            VStack(spacing: 0) {
                Rectangle().fill(Kiswah.gold).frame(height: 1)
                Spacer()
                Rectangle().fill(Kiswah.gold).frame(height: 1)
            }
            .padding(.vertical, size * 0.16)
            HStack {
                Text(surah.makki ? "مكية" : "مدنية")
                Spacer()
                Text("سُورَةُ \(surah.ar)").font(.custom(font, fixedSize: size * 0.92)).foregroundStyle(Kiswah.gold)
                Spacer()
                Text("\(surah.ayat.arabic) آية")
            }
            .font(.system(size: max(10, size * 0.42), weight: .medium))
            .foregroundStyle(Kiswah.silverDim)
            .padding(.horizontal, size * 0.7)
        }
        .padding(.vertical, size * 0.12)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("سورة \(surah.ar)")
    }
}

/// Al-Fatiha and the opening of Al-Baqarah sit inside a gold double rule, as the printed mushaf frames them.
struct OpeningFrame: View {
    let color: Color
    var body: some View {
        ZStack {
            Rectangle().stroke(color.opacity(0.7), lineWidth: 1.2)
            Rectangle().stroke(color.opacity(0.35), lineWidth: 0.7).padding(5)
            ForEach(0..<4) { i in  // a small diamond at each corner, as the printed rule turns
                Rectangle().fill(color.opacity(0.7)).frame(width: 7, height: 7).rotationEffect(.degrees(45))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: [.topLeading, .topTrailing, .bottomLeading, .bottomTrailing][i])
                    .padding(-3.5)
            }
        }
        .padding(.vertical, -4)
        .accessibilityHidden(true)
    }
}
