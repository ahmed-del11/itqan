import Foundation
import CoreGraphics
import CoreText
import ImageIO
import UniformTypeIdentifiers

let S: CGFloat = 1024
func rgb(_ h: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat((h >> 16) & 255)/255, green: CGFloat((h >> 8) & 255)/255, blue: CGFloat(h & 255)/255, alpha: a)
}
let black = rgb(0x121110), gold = rgb(0xC9A24A), goldDim = rgb(0x8E7535), goldHi = rgb(0xE2C277)

func canvas() -> CGContext {
    let c = CGContext(data: nil, width: Int(S), height: Int(S), bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    // flip to top-left origin
    c.translateBy(x: 0, y: S); c.scaleBy(x: 1, y: -1)
    return c
}
func save(_ c: CGContext, _ path: String) {
    let img = c.makeImage()!
    let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(d, img, nil); CGImageDestinationFinalize(d)
}

enum Mode { case dark, light, tinted }

func ground(_ c: CGContext, _ m: Mode) {
    switch m {
    case .light:
        c.setFillColor(black); c.fill(CGRect(x: 0, y: 0, width: S, height: S))
        // soft lift toward the centre-top
        let g = CGGradient(colorsSpace: nil, colors: [rgb(0x26221D), rgb(0x121110)] as CFArray, locations: [0, 1])!
        c.drawRadialGradient(g, startCenter: CGPoint(x: 512, y: 430), startRadius: 0, endCenter: CGPoint(x: 512, y: 430), endRadius: 720, options: [])
        // weave: white 3.5% diagonal strokes
        c.saveGState()
        c.setStrokeColor(rgb(0xFFFFFF, 0.028)); c.setLineWidth(3)
        var x: CGFloat = -S
        while x < S { c.move(to: CGPoint(x: x, y: S)); c.addLine(to: CGPoint(x: x + S, y: 0)); x += 22 }
        c.strokePath(); c.restoreGState()
    case .dark, .tinted:
        break // transparent: iOS supplies the ground
    }
}

func goldFill(_ c: CGContext, _ m: Mode, rect: CGRect) {
    if m == .tinted {
        c.setFillColor(rgb(0xFFFFFF)); c.fill(rect); return
    }
    let g = CGGradient(colorsSpace: nil, colors: [goldHi, gold, goldDim] as CFArray, locations: [0, 0.55, 1])!
    c.drawLinearGradient(g, start: CGPoint(x: rect.minX, y: rect.minY), end: CGPoint(x: rect.maxX * 0.4 + rect.minX * 0.6, y: rect.maxY), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}

// ---- the mark: an open mushaf resting on a rehal, the reading line stitched in gold ----
func mushafPath() -> (CGPath, CGPath) {
    let p = CGMutablePath()
    // right page (reader's start, RTL) and left page, meeting at the spine with a small gap
    let cx: CGFloat = 512, gap: CGFloat = 10
    let topY: CGFloat = 330, outerTop: CGFloat = 296, botY: CGFloat = 610, outerBot: CGFloat = 580
    let w: CGFloat = 268
    for s in [-1.0, 1.0] as [CGFloat] {
        let sx = cx + s * gap, ox = cx + s * (gap + w)
        p.move(to: CGPoint(x: sx, y: topY + 18))
        p.addCurve(to: CGPoint(x: ox, y: outerTop), control1: CGPoint(x: sx + s * 70, y: topY - 34), control2: CGPoint(x: ox - s * 90, y: outerTop - 6))
        p.addLine(to: CGPoint(x: ox, y: outerBot))
        p.addCurve(to: CGPoint(x: sx, y: botY + 22), control1: CGPoint(x: ox - s * 90, y: outerBot - 6), control2: CGPoint(x: sx + s * 70, y: botY - 30))
        p.closeSubpath()
    }
    // rehal: two crossed legs under the book, cut from one band
    let r = CGMutablePath()
    let legW: CGFloat = 36
    func leg(_ a: CGPoint, _ b: CGPoint) {
        let dx = b.x - a.x, dy = b.y - a.y, l = (dx*dx + dy*dy).squareRoot()
        let nx = -dy / l * legW / 2, ny = dx / l * legW / 2
        r.move(to: CGPoint(x: a.x + nx, y: a.y + ny)); r.addLine(to: CGPoint(x: b.x + nx, y: b.y + ny))
        r.addLine(to: CGPoint(x: b.x - nx, y: b.y - ny)); r.addLine(to: CGPoint(x: a.x - nx, y: a.y - ny)); r.closeSubpath()
    }
    leg(CGPoint(x: 352, y: 612), CGPoint(x: 690, y: 800))
    leg(CGPoint(x: 672, y: 612), CGPoint(x: 334, y: 800))
    return (p, r)
}

func drawMark(_ c: CGContext, _ m: Mode) {
    let (book, rehal) = mushafPath()
    // rehal first, separated from the book by a ground-coloured keyline
    c.saveGState(); c.addPath(rehal); c.clip(using: .winding)
    goldFill(c, m, rect: CGRect(x: 280, y: 560, width: 470, height: 260)); c.restoreGState()
    // the knot where the legs cross: cut out a small diamond so the cross reads as two pieces
    c.saveGState()
    c.setBlendMode(.clear)
    c.addPath(book); c.setLineWidth(36); c.setLineJoin(.round); c.strokePath()
    c.restoreGState()
    c.saveGState(); c.addPath(book); c.clip(using: .winding)
    goldFill(c, m, rect: CGRect(x: 230, y: 280, width: 564, height: 360)); c.restoreGState()
    // text lines on each page, cut into the gold; the middle line on the right page is the stitched thread
    c.saveGState(); c.setBlendMode(.clear)
    c.setLineCap(.round)
    for s in [-1.0, 1.0] as [CGFloat] {
        for (i, y) in ([392, 448, 504] as [CGFloat]).enumerated() {
            let inner: CGFloat = 512 + s * 58, outer: CGFloat = 512 + s * 238
            let lift: CGFloat = -10 + CGFloat(i) * 1.5
            c.setLineWidth(13)
            c.move(to: CGPoint(x: inner, y: y + 8)); c.addQuadCurve(to: CGPoint(x: outer, y: y + lift), control: CGPoint(x: (inner + outer) / 2, y: y - 14))
            c.strokePath()
        }
    }
    c.restoreGState()
}

let STAR = ProcessInfo.processInfo.environment["STAR"] == "1"
func star(_ c: CGContext, _ m: Mode) {
    let p = CGMutablePath(), R: CGFloat = 352, cx: CGFloat = 512, cy: CGFloat = 512
    let rIn: CGFloat = R / (CGFloat(2).squareRoot() * CGFloat(cos(Double.pi / 8)))
    for i in 0..<16 {
        let t = CGFloat(i) * .pi / 8 - .pi / 2
        let rr = i % 2 == 0 ? R : rIn
        let pt = CGPoint(x: cx + rr * cos(t), y: cy + rr * sin(t))
        if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
    }
    p.closeSubpath()
    // an inner hairline echo, parallel to the outline, like the double rule of a mushaf frame
    let d: CGFloat = 34
    c.saveGState(); c.addPath(p); c.clip()
    let band = p.copy(strokingWithWidth: 2 * (d + 2.5), lineCap: .butt, lineJoin: .miter, miterLimit: 10)
    c.saveGState(); c.addPath(band); c.clip(using: .winding)
    goldFill(c, m, rect: CGRect(x: 100, y: 100, width: 824, height: 824)); c.restoreGState()
    c.setBlendMode(.clear); c.addPath(p); c.setLineWidth(2 * (d - 2.5)); c.setLineJoin(.miter); c.setMiterLimit(10); c.strokePath()
    c.restoreGState()
    let st = p.copy(strokingWithWidth: 16, lineCap: .butt, lineJoin: .miter, miterLimit: 10)
    c.saveGState(); c.addPath(st); c.clip(using: .winding)
    goldFill(c, m, rect: CGRect(x: 100, y: 100, width: 824, height: 824)); c.restoreGState()
}
func render(_ m: Mode, _ path: String) {
    let mk = canvas(); mk.clear(CGRect(x: 0, y: 0, width: S, height: S))
    if STAR {
        star(mk, m)
        mk.saveGState(); mk.translateBy(x: 512, y: 512); mk.scaleBy(x: 0.64, y: 0.64); mk.translateBy(x: -512, y: -548)
        drawMark(mk, m); mk.restoreGState()
    } else {
        mk.saveGState(); mk.translateBy(x: 512, y: 512); mk.scaleBy(x: 0.92, y: 0.92); mk.translateBy(x: -512, y: -548)
        drawMark(mk, m); mk.restoreGState()
    }
    let markImg = mk.makeImage()!
    let c = canvas(); c.clear(CGRect(x: 0, y: 0, width: S, height: S))
    ground(c, m)
    c.saveGState(); c.translateBy(x: 0, y: S); c.scaleBy(x: 1, y: -1)
    c.draw(markImg, in: CGRect(x: 0, y: 0, width: S, height: S)); c.restoreGState()
    save(c, path)
}

let out = CommandLine.arguments[1]
render(.light, out + "/icon-light.png")
render(.dark, out + "/icon-dark.png")
render(.tinted, out + "/icon-tinted.png")
