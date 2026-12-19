import SwiftUI

final class HitRegistry {
    enum Kind {
        case event(UUID)
        case cluster(time: Double, span: Double)
    }
    struct Entry {
        let rect: CGRect
        let kind: Kind
    }
    private var entries: [Entry] = []

    func reset() { entries.removeAll(keepingCapacity: true) }

    func add(_ rect: CGRect, _ kind: Kind) { entries.append(Entry(rect: rect, kind: kind)) }

    func hit(_ p: CGPoint) -> Kind? {
        var found: Kind? = nil
        for e in entries {
            if e.rect.insetBy(dx: -6, dy: -6).contains(p) { found = e.kind }
        }
        return found
    }
}

final class LabelSpace {
    private var rects: [CGRect] = []

    func claim(_ r: CGRect) -> Bool {
        let rr = r.insetBy(dx: -2, dy: -2)
        for o in rects where o.intersects(rr) { return false }
        rects.append(r)
        return true
    }

    func reserve(_ r: CGRect) { rects.append(r) }
}

enum TimelineRenderer {

    // MARK: - Layer blending

    /// 根据当前 span 计算要绘制的图层及权重：分界附近两层交叉淡入淡出，像地图切换细节层级。
    static func layers(for span: Double) -> [(lod: LOD, alpha: Double)] {
        let x = log(max(span, 1))
        let h = 0.32
        let bounds: [(outer: LOD, inner: LOD, b: Double)] = [
            (.life, .year, log(LOD.bLifeYear)),
            (.year, .month, log(LOD.bYearMonth)),
            (.month, .week, log(LOD.bMonthWeek)),
            (.week, .day, log(LOD.bWeekDay)),
            (.day, .hour, log(LOD.bDayHour)),
        ]
        for item in bounds {
            if x >= item.b - h && x <= item.b + h {
                let t = (x - (item.b - h)) / (2 * h)
                let ta = min(max(t, 0.0), 1.0)
                return [(item.outer, ta), (item.inner, 1 - ta)]
            }
        }
        if x > bounds[0].b + h { return [(.life, 1)] }
        if x < bounds[4].b - h { return [(.hour, 1)] }
        for i in 0..<(bounds.count - 1) {
            if x < bounds[i].b - h && x > bounds[i + 1].b + h {
                return [(bounds[i].inner, 1)]
            }
        }
        return [(LOD.forSpan(span), 1)]
    }

    // MARK: - Entry

    static func draw(_ ctx: inout GraphicsContext, size: CGSize, vp: Viewport, data: TimelineData, hits: HitRegistry) {
        let plot = PlotArea(width: size.width, height: size.height)
        hits.reset()
        drawAxis(&ctx, plot)

        let active = layers(for: vp.span)
        for item in active {
            if item.alpha < 0.03 { continue }
            ctx.opacity = item.alpha
            if item.alpha >= 0.5 {
                drawLayer(&ctx, lod: item.lod, plot, vp, data, hits)
            } else {
                let scratch = HitRegistry()
                drawLayer(&ctx, lod: item.lod, plot, vp, data, scratch)
            }
        }
        ctx.opacity = 1

        drawNow(&ctx, plot, vp, data)
        drawMinimap(&ctx, plot, vp, data)
    }

    private static func drawLayer(_ ctx: inout GraphicsContext, lod: LOD, _ plot: PlotArea, _ vp: Viewport, _ data: TimelineData, _ hits: HitRegistry) {
        switch lod {
        case .life: drawLife(&ctx, plot, vp, data, hits)
        case .year: drawYear(&ctx, plot, vp, data, hits)
        case .month: drawMonth(&ctx, plot, vp, data, hits)
        case .week: drawWeek(&ctx, plot, vp, data, hits)
        case .day: drawDay(&ctx, plot, vp, data, hits, detailed: false)
        case .hour: drawDay(&ctx, plot, vp, data, hits, detailed: true)
        }
    }

    // MARK: - Text helpers

    static func textWidth(_ s: String, size: CGFloat) -> CGFloat {
        var w: CGFloat = 0
        for ch in s.unicodeScalars {
            if ch.value > 0x2E80 {
                w += size * 1.02
            } else if ch.value == 32 {
                w += size * 0.32
            } else {
                w += size * 0.6
            }
        }
        return w
    }

    static func truncate(_ s: String, maxWidth: CGFloat, size: CGFloat) -> String {
        if textWidth(s, size: size) <= maxWidth { return s }
        var out = ""
        var w: CGFloat = 0
        let limit = max(0, maxWidth - size * 1.0)
        for ch in s {
            let cw = textWidth(String(ch), size: size)
            if w + cw > limit { break }
            out.append(ch)
            w += cw
        }
        return out + "…"
    }

    static func drawText(_ ctx: inout GraphicsContext, _ text: String, at point: CGPoint, anchor: UnitPoint,
                         size: CGFloat, weight: Font.Weight = .regular, color: Color) {
        let t = Text(text).font(.system(size: size, weight: weight)).foregroundStyle(color)
        ctx.draw(t, at: point, anchor: anchor)
    }

    // MARK: - Date helpers

    static func startOfDay(_ t: Double) -> Double {
        TimelineCal.cal.startOfDay(for: Date(timeIntervalSince1970: t)).timeIntervalSince1970
    }

    static func monthStart(_ t: Double) -> Double {
        let cal = TimelineCal.cal
        let comps = cal.dateComponents([.year, .month], from: Date(timeIntervalSince1970: t))
        return cal.date(from: comps)?.timeIntervalSince1970 ?? t
    }

    static func yearStart(_ y: Int) -> Double {
        var dc = DateComponents()
        dc.year = y
        dc.month = 1
        dc.day = 1
        return TimelineCal.cal.date(from: dc)?.timeIntervalSince1970 ?? 0
    }

    static func yearText(_ t: Double) -> String {
        String(TimelineCal.cal.component(.year, from: Date(timeIntervalSince1970: t)))
    }

    static func monthDayText(_ t: Double) -> String {
        let c = TimelineCal.cal.dateComponents([.month, .day], from: Date(timeIntervalSince1970: t))
        return "\(c.month ?? 1) 月 \(c.day ?? 1) 日"
    }

    static func monthDayShort(_ t: Double) -> String {
        let c = TimelineCal.cal.dateComponents([.month, .day], from: Date(timeIntervalSince1970: t))
        return "\(c.month ?? 1)/\(c.day ?? 1)"
    }

    static func tickStep(span: Double, height: CGFloat) -> Double {
        let raw = span * 18.0 / Double(max(1, height))
        let cands: [Double] = [60, 120, 300, 600, 900, 1800, 3600, 7200, 10800, 21600, 43200, 86400]
        for c in cands where c >= raw { return c }
        return 86400 * 7
    }

    // MARK: - Axis / Now / Minimap

    static func drawAxis(_ ctx: inout GraphicsContext, _ plot: PlotArea) {
        let x = plot.axisX
        var p = Path()
        p.move(to: CGPoint(x: x, y: plot.top - 14))
        p.addLine(to: CGPoint(x: x, y: plot.bottom + 14))
        ctx.stroke(p, with: .color(Palette.cyan.opacity(0.09)), style: StrokeStyle(lineWidth: 16, lineCap: .round))
        ctx.stroke(p, with: .color(Palette.cyan.opacity(0.18)), style: StrokeStyle(lineWidth: 6, lineCap: .round))
        let g = Gradient(colors: [Palette.violet, Palette.cyan])
        ctx.stroke(p, with: .linearGradient(g, startPoint: CGPoint(x: x, y: plot.top), endPoint: CGPoint(x: x, y: plot.bottom)),
                   style: StrokeStyle(lineWidth: 2, lineCap: .round))
    }

    static func drawNow(_ ctx: inout GraphicsContext, _ plot: PlotArea, _ vp: Viewport, _ data: TimelineData) {
        let y = plot.y(for: data.nowT, vp: vp)
        if y < plot.top - 6 || y > plot.bottom + 6 { return }
        var p = Path()
        p.move(to: CGPoint(x: plot.axisX, y: y))
        p.addLine(to: CGPoint(x: plot.trailX, y: y))
        ctx.stroke(p, with: .color(Color.white.opacity(0.35)), style: StrokeStyle(lineWidth: 1, dash: [3, 5]))

        let label = "今天"
        let w = textWidth(label, size: 11) + 20
        let r = CGRect(x: plot.trailX - w, y: y - 10, width: w, height: 20)
        ctx.fill(Path(roundedRect: r, cornerRadius: 10), with: .color(Palette.cyan.opacity(0.95)))
        drawText(&ctx, label, at: CGPoint(x: r.midX, y: r.midY), anchor: .center, size: 11, weight: .bold, color: Color(hex: 0x05202B))
    }

    static func drawMinimap(_ ctx: inout GraphicsContext, _ plot: PlotArea, _ vp: Viewport, _ data: TimelineData) {
        let w: CGFloat = 14
        let x = plot.width - 30
        let top = plot.top
        let h = plot.height
        let bg = CGRect(x: x, y: top, width: w, height: h)
        ctx.fill(Path(roundedRect: bg, cornerRadius: 7), with: .color(Color.white.opacity(0.06)))
        ctx.stroke(Path(roundedRect: bg, cornerRadius: 7), with: .color(Color.white.opacity(0.12)), lineWidth: 0.8)

        let bins = data.minimapBins
        let n = bins.count
        if n > 0 {
            for i in 0..<n {
                let v = bins[i]
                if v <= 0.02 { continue }
                let yy = top + h - CGFloat(i + 1) / CGFloat(n) * h
                let bw = 2 + CGFloat(v) * 8
                let bh = max(1.5, h / CGFloat(n) - 0.5)
                let r = CGRect(x: x + (w - bw) / 2, y: yy, width: bw, height: bh)
                ctx.fill(Path(roundedRect: r, cornerRadius: 1), with: .color(Palette.cyan.opacity(0.55)))
            }
        }

        let lo = vp.centerT - vp.span / 2
        let hi = vp.centerT + vp.span / 2
        let total = max(1, data.nowT - data.birthT)
        let fTop = top + h * CGFloat(max(0, min(1, (data.nowT - hi) / total)))
        let fBot = top + h * CGFloat(max(0, min(1, (data.nowT - lo) / total)))
        let fy = min(fTop, fBot)
        let fh = max(8, abs(fBot - fTop))
        let frame = CGRect(x: x - 3, y: fy, width: w + 6, height: fh)
        ctx.fill(Path(roundedRect: frame, cornerRadius: 8), with: .color(Color.white.opacity(0.10)))
        ctx.stroke(Path(roundedRect: frame, cornerRadius: 8), with: .color(Color.white.opacity(0.9)), lineWidth: 1.5)
    }

    // MARK: - L0 · Life

    static func drawLife(_ ctx: inout GraphicsContext, _ plot: PlotArea, _ vp: Viewport, _ data: TimelineData, _ hits: HitRegistry) {
        let lo = vp.centerT - vp.span * 0.6
        let hi = vp.centerT + vp.span * 0.6
        let space = LabelSpace()
        let cal = TimelineCal.cal
        let y0 = cal.component(.year, from: Date(timeIntervalSince1970: data.birthT))
        let y1 = cal.component(.year, from: Date(timeIntervalSince1970: data.nowT))
        let neutral = Color(hex: 0x5C668E)

        // 1. 年度色带（按当年主导分类着色）
        if y1 >= y0 && y1 - y0 <= 120 {
            for year in y0...y1 {
                let s = yearStart(year)
                let rawEnd = yearStart(year + 1)
                let e = min(rawEnd, data.nowT + 86400 * 2)
                if rawEnd < lo || s > hi { continue }
                let yTop = max(plot.top, plot.y(for: e, vp: vp))
                let yBot = min(plot.bottom, plot.y(for: s, vp: vp))
                let hBand = yBot - yTop
                if hBand < 3 { continue }
                let stat = data.yearStats[year]
                let count = stat?.count ?? 0
                let cat = stat?.topCategory.color ?? neutral
                let rect = CGRect(x: 20, y: yTop + 1, width: plot.trailX - 20, height: max(1, hBand - 2))
                let rp = Path(roundedRect: rect, cornerRadius: 10)
                ctx.fill(rp, with: .color(cat.opacity(count > 0 ? 0.10 : 0.035)))
                ctx.stroke(rp, with: .color(cat.opacity(count > 0 ? 0.24 : 0.10)), lineWidth: 0.8)
                ctx.fill(Path(roundedRect: CGRect(x: 20, y: yTop + 4, width: 3.5, height: max(2, hBand - 8)), cornerRadius: 1.75),
                         with: .color(cat.opacity(count > 0 ? 0.9 : 0.25)))

                if hBand >= 15 {
                    let age = max(0, year - y0)
                    let title = "\(year) · \(age) 岁"
                    drawText(&ctx, title, at: CGPoint(x: plot.axisX + 12, y: yTop + 13), anchor: .leading,
                             size: 11.5, weight: .semibold, color: Color.white.opacity(count > 0 ? 0.92 : 0.38))
                    if count > 0 {
                        drawText(&ctx, "\(count) 件", at: CGPoint(x: plot.trailX - 8, y: yTop + 13), anchor: .trailing,
                                 size: 9.5, weight: .medium, color: Color.white.opacity(0.45))
                    }
                    var labelH: CGFloat = 24
                    if hBand >= 36, let ms = stat?.milestone {
                        let mt = truncate("★ \(ms.title)", maxWidth: plot.trailX - plot.axisX - 44, size: 10)
                        drawText(&ctx, mt, at: CGPoint(x: plot.axisX + 12, y: yTop + 30), anchor: .leading,
                                 size: 10, weight: .medium, color: cat.opacity(0.95))
                        labelH = 38
                    }
                    space.reserve(CGRect(x: plot.axisX + 6, y: yTop + 2, width: 152, height: min(hBand, labelH)))
                }
            }
        }

        // 2. 月度活跃度「山脉图」
        let pts = data.monthlySeries.filter { $0.t >= lo - 40 * 86400 && $0.t <= hi + 40 * 86400 }
        if pts.count >= 2 {
            let maxW: CGFloat = 88
            let baseX: CGFloat = plot.trailX - maxW - 4
            let maxCount = Double(max(1, data.maxMonthCount))
            var area = Path()
            var line = Path()
            var first = true
            var lastY: CGFloat = 0
            for m in pts {
                let y = plot.y(for: m.t, vp: vp)
                let ratio = Double(m.count) / maxCount
                let w = maxW * CGFloat(pow(max(0, ratio), 0.55))
                let pt = CGPoint(x: baseX + w, y: y)
                if first {
                    area.move(to: CGPoint(x: baseX, y: y))
                    area.addLine(to: pt)
                    line.move(to: pt)
                    first = false
                } else {
                    area.addLine(to: pt)
                    line.addLine(to: pt)
                }
                lastY = y
            }
            area.addLine(to: CGPoint(x: baseX, y: lastY))
            area.closeSubpath()
            let fillG = Gradient(colors: [Palette.cyan.opacity(0.26), Palette.violet.opacity(0.05)])
            ctx.fill(area, with: .linearGradient(fillG, startPoint: CGPoint(x: baseX, y: 0), endPoint: CGPoint(x: baseX + maxW, y: 0)))
            let lineG = Gradient(colors: [Palette.cyan.opacity(0.85), Palette.violet.opacity(0.85)])
            ctx.stroke(line, with: .linearGradient(lineG, startPoint: CGPoint(x: baseX, y: plot.top), endPoint: CGPoint(x: baseX, y: plot.bottom)),
                       style: StrokeStyle(lineWidth: 1.3, lineJoin: .round))
        }

        // 3. 里程碑
        let msAll = data.eventsBetween(lo, hi).filter { $0.importance >= 3 }
        for e in msAll {
            let y = plot.y(for: e.start, vp: vp)
            if y < plot.top - 16 || y > plot.bottom + 16 { continue }
            let ax = plot.axisX
            ctx.fill(Path(ellipseIn: CGRect(x: ax - 10, y: y - 10, width: 20, height: 20)), with: .color(e.category.color.opacity(0.20)))
            ctx.fill(Path(ellipseIn: CGRect(x: ax - 5.5, y: y - 5.5, width: 11, height: 11)), with: .color(e.category.color))
            ctx.fill(Path(ellipseIn: CGRect(x: ax - 2.2, y: y - 2.2, width: 4.4, height: 4.4)), with: .color(Color.white))

            let label = "\(yearText(e.start)) · \(e.title)"
            let fs: CGFloat = 11.5
            let w = min(textWidth(label, size: fs) + 22, plot.trailX - ax - 30)
            let r = CGRect(x: ax + 22, y: y - 12, width: max(40, w), height: 24)
            if space.claim(r) {
                var lp = Path()
                lp.move(to: CGPoint(x: ax + 6, y: y))
                lp.addLine(to: CGPoint(x: r.minX, y: y))
                ctx.stroke(lp, with: .color(e.category.color.opacity(0.7)), lineWidth: 1)
                let rp = Path(roundedRect: r, cornerRadius: 12)
                ctx.fill(rp, with: .color(Color(hex: 0x151A36).opacity(0.94)))
                ctx.stroke(rp, with: .color(e.category.color.opacity(0.6)), lineWidth: 0.8)
                let txt = truncate(label, maxWidth: r.width - 22, size: fs)
                drawText(&ctx, txt, at: CGPoint(x: r.minX + 11, y: r.midY), anchor: .leading,
                         size: fs, weight: .semibold, color: Color.white.opacity(0.95))
                hits.add(r, .event(e.id))
            }
        }
    }

    // MARK: - L1 · Year

    static func bubbleRadius(_ count: Int) -> CGFloat {
        9 + min(8, CGFloat(Double(count).squareRoot()) * 1.25)
    }

    static func drawMonthBubble(_ ctx: inout GraphicsContext, center: CGPoint, count: Int, key: Int, data: TimelineData) {
        let r = bubbleRadius(count)
        let rect = CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
        ctx.fill(Path(ellipseIn: rect.insetBy(dx: -4, dy: -4)), with: .color(Color.white.opacity(0.05)))
        ctx.fill(Path(ellipseIn: rect), with: .color(Color(hex: 0x131834)))

        let shares = data.monthCategoryCounts[key] ?? [:]
        let total = max(1, shares.values.reduce(0, +))
        var angle = -CGFloat.pi / 2
        let ringR = r - 1.5
        for cat in EventCategory.allCases {
            let c = shares[cat] ?? 0
            if c == 0 { continue }
            let frac = CGFloat(c) / CGFloat(total)
            let sweep = frac * 2 * CGFloat.pi
            let end = angle + sweep
            var p = Path()
            p.addArc(center: center, radius: ringR, startAngle: .radians(Double(angle)), endAngle: .radians(Double(end)), clockwise: false)
            ctx.stroke(p, with: .color(cat.color.opacity(0.95)), style: StrokeStyle(lineWidth: 4.5, lineCap: .butt))
            angle = end
        }

        drawText(&ctx, "\(count)", at: center, anchor: .center, size: min(12, r * 0.72), weight: .bold, color: Color.white)
    }

    static func drawYear(_ ctx: inout GraphicsContext, _ plot: PlotArea, _ vp: Viewport, _ data: TimelineData, _ hits: HitRegistry) {
        let lo = vp.centerT - vp.span * 0.55
        let hi = vp.centerT + vp.span * 0.55
        let space = LabelSpace()
        let cal = TimelineCal.cal

        var cursor = monthStart(lo)
        var guardN = 0
        while cursor <= hi && guardN < 60 {
            guardN += 1
            let d = Date(timeIntervalSince1970: cursor)
            let y = plot.y(for: cursor, vp: vp)
            let year = cal.component(.year, from: d)
            let month = cal.component(.month, from: d)

            var tp = Path()
            tp.move(to: CGPoint(x: plot.axisX - 10, y: y))
            tp.addLine(to: CGPoint(x: plot.axisX - 4, y: y))
            ctx.stroke(tp, with: .color(Color.white.opacity(0.38)), lineWidth: 1)
            drawText(&ctx, "\(month) 月", at: CGPoint(x: plot.axisX - 15, y: y), anchor: .trailing,
                     size: 11.5, weight: .semibold, color: Color.white.opacity(0.82))

            let key = year * 12 + (month - 1)
            let count = data.monthCount[key] ?? 0
            if count > 0 {
                let mid = cursor + 15 * 86400
                let my = plot.y(for: mid, vp: vp)
                if my > plot.top - 26 && my < plot.bottom + 26 {
                    drawMonthBubble(&ctx, center: CGPoint(x: plot.axisX, y: my), count: count, key: key, data: data)
                    let rr = bubbleRadius(count) + 4
                    hits.add(CGRect(x: plot.axisX - rr, y: my - rr, width: rr * 2, height: rr * 2), .cluster(time: mid, span: 34 * 86400))
                }
            }

            if let next = cal.date(byAdding: .month, value: 1, to: d) {
                cursor = next.timeIntervalSince1970
            } else {
                break
            }
        }

        let top = data.eventsBetween(lo, hi).filter { $0.importance >= 3 }
        for e in top {
            let y = plot.y(for: e.start, vp: vp)
            if y < plot.top - 20 || y > plot.bottom + 20 { continue }
            let h: CGFloat = 40
            let w: CGFloat = min(190, plot.trailX - plot.axisX - 26)
            let r = CGRect(x: plot.axisX + 24, y: y - h / 2, width: w, height: h)
            if !space.claim(r) { continue }
            var lp = Path()
            lp.move(to: CGPoint(x: plot.axisX + 16, y: y))
            lp.addLine(to: CGPoint(x: r.minX, y: y))
            ctx.stroke(lp, with: .color(e.category.color.opacity(0.7)), lineWidth: 1)
            let rp = Path(roundedRect: r, cornerRadius: 11)
            ctx.fill(rp, with: .color(Color(hex: 0x161B36).opacity(0.94)))
            ctx.stroke(rp, with: .color(e.category.color.opacity(0.5)), lineWidth: 0.8)
            ctx.fill(Path(roundedRect: CGRect(x: r.minX + 5, y: r.minY + 7, width: 3, height: h - 14), cornerRadius: 1.5), with: .color(e.category.color))
            drawText(&ctx, truncate(e.title, maxWidth: w - 26, size: 12), at: CGPoint(x: r.minX + 15, y: r.minY + 13), anchor: .leading,
                     size: 12, weight: .semibold, color: Color.white)
            let sub = "\(monthDayText(e.start)) · \(e.category.name)"
            drawText(&ctx, sub, at: CGPoint(x: r.minX + 15, y: r.minY + 28), anchor: .leading, size: 9.5, weight: .medium, color: Color.white.opacity(0.55))
            hits.add(r, .event(e.id))
        }
    }

    // MARK: - Span bars (trips etc.)

    static func drawSpanBars(_ ctx: inout GraphicsContext, _ plot: PlotArea, _ vp: Viewport, _ data: TimelineData) {
        let lo = vp.centerT - vp.span * 0.58
        let hi = vp.centerT + vp.span * 0.58
        let evs = data.eventsBetween(lo, hi)
        for e in evs where e.isSpan {
            guard let en = e.end else { continue }
            if en - e.start < 30 * 60 { continue }
            let ys = plot.y(for: en, vp: vp)
            let ye = plot.y(for: e.start, vp: vp)
            let top = max(plot.top, ys)
            let bot = min(plot.bottom, ye)
            if bot - top < 2 { continue }
            let r = CGRect(x: plot.axisX - 2, y: top, width: 4, height: bot - top)
            ctx.fill(Path(roundedRect: r, cornerRadius: 2), with: .color(e.category.color.opacity(0.9)))
        }
    }

    // MARK: - L2 · Month

    static func drawMonth(_ ctx: inout GraphicsContext, _ plot: PlotArea, _ vp: Viewport, _ data: TimelineData, _ hits: HitRegistry) {
        let lo = vp.centerT - vp.span * 0.6
        let hi = vp.centerT + vp.span * 0.6
        let space = LabelSpace()
        let todayStart = startOfDay(data.nowT)

        // 日刻度 + 周分隔线
        var dayT = startOfDay(lo)
        var guardN = 0
        while dayT <= hi && guardN < 90 {
            guardN += 1
            let y = plot.y(for: dayT, vp: vp)
            if y >= plot.top - 16 && y <= plot.bottom + 16 {
                let wd = DateText.weekdayIndex(dayT + 12 * 3600)
                let isToday = abs(dayT - todayStart) < 1
                let isMonday = wd == 1
                var tp = Path()
                tp.move(to: CGPoint(x: plot.axisX - 10, y: y))
                tp.addLine(to: CGPoint(x: plot.axisX - 4, y: y))
                ctx.stroke(tp, with: .color(Color.white.opacity(isToday ? 0.85 : 0.32)), lineWidth: 1)
                drawText(&ctx, monthDayShort(dayT), at: CGPoint(x: plot.axisX - 15, y: y - 5), anchor: .trailing,
                         size: 10, weight: isToday ? .bold : .medium, color: isToday ? Palette.cyan : Color.white.opacity(0.68))
                drawText(&ctx, DateText.shortWeekdays[wd], at: CGPoint(x: plot.axisX - 15, y: y + 7), anchor: .trailing,
                         size: 8, weight: .medium, color: isToday ? Palette.cyan.opacity(0.8) : Color.white.opacity(0.35))
                if isMonday {
                    var gp = Path()
                    gp.move(to: CGPoint(x: plot.axisX + 4, y: y))
                    gp.addLine(to: CGPoint(x: plot.trailX, y: y))
                    ctx.stroke(gp, with: .color(Color.white.opacity(0.10)), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
                }
            }
            dayT += 86400
        }

        drawSpanBars(&ctx, plot, vp, data)

        let evs = data.eventsBetween(lo, hi)
        var groups: [Double: [TimelineEvent]] = [:]
        for e in evs {
            let day = startOfDay(e.start)
            groups[day, default: []].append(e)
        }
        for key in groups.keys.sorted() {
            let list = groups[key] ?? []
            let dayMid = key + 12 * 3600
            let dy = plot.y(for: dayMid, vp: vp)
            if dy < plot.top - 30 || dy > plot.bottom + 30 { continue }

            if list.count >= 5 {
                let cat = TimelineData.dominant(list)
                let r: CGFloat = 9 + min(7, CGFloat(Double(list.count).squareRoot()) * 1.1)
                let rect = CGRect(x: plot.axisX - r, y: dy - r, width: r * 2, height: r * 2)
                ctx.fill(Path(ellipseIn: rect.insetBy(dx: -4, dy: -4)), with: .color(cat.color.opacity(0.16)))
                let g = Gradient(colors: [cat.color, cat.color.opacity(0.55)])
                ctx.fill(Path(ellipseIn: rect), with: .linearGradient(g, startPoint: CGPoint(x: rect.minX, y: rect.minY), endPoint: CGPoint(x: rect.maxX, y: rect.maxY)))
                ctx.stroke(Path(ellipseIn: rect), with: .color(Color.white.opacity(0.4)), lineWidth: 1)
                drawText(&ctx, "\(list.count)", at: CGPoint(x: rect.midX, y: rect.midY), anchor: .center, size: 11, weight: .bold, color: Color.white)
                hits.add(rect, .cluster(time: dayMid, span: 24 * 3600))
            } else {
                for e in list {
                    let y = plot.y(for: e.start, vp: vp)
                    if y < plot.top - 6 || y > plot.bottom + 6 { continue }
                    let dot = CGRect(x: plot.axisX + 7, y: y - 3.5, width: 7, height: 7)
                    ctx.fill(Path(ellipseIn: dot), with: .color(e.category.color))
                    ctx.stroke(Path(ellipseIn: dot), with: .color(Color.white.opacity(0.35)), lineWidth: 0.6)
                }
            }

            for e in list where e.importance >= 2 {
                let y = plot.y(for: e.start, vp: vp)
                if y < plot.top - 14 || y > plot.bottom + 14 { continue }
                let fs: CGFloat = 11.5
                let star: CGFloat = e.importance >= 3 ? 10 : 0
                let label = truncate(e.title, maxWidth: plot.trailX - plot.axisX - 56, size: fs)
                let w = min(textWidth(label, size: fs) + 20 + star, plot.trailX - plot.axisX - 24)
                let r = CGRect(x: plot.axisX + 20, y: y - 11, width: max(40, w), height: 22)
                if space.claim(r) {
                    let rp = Path(roundedRect: r, cornerRadius: 11)
                    ctx.fill(rp, with: .color(Color(hex: 0x151A36).opacity(0.94)))
                    ctx.stroke(rp, with: .color(e.category.color.opacity(e.importance >= 3 ? 0.65 : 0.4)), lineWidth: 0.8)
                    if e.importance >= 3 {
                        drawText(&ctx, "★", at: CGPoint(x: r.minX + 11, y: r.midY), anchor: .center, size: 9, weight: .bold, color: e.category.color)
                        drawText(&ctx, label, at: CGPoint(x: r.minX + 20, y: r.midY), anchor: .leading, size: fs, weight: .semibold, color: Color.white.opacity(0.95))
                    } else {
                        drawText(&ctx, label, at: CGPoint(x: r.minX + 10, y: r.midY), anchor: .leading, size: fs, weight: .medium, color: Color.white.opacity(0.9))
                    }
                    hits.add(r, .event(e.id))
                }
            }
        }
    }

    // MARK: - L3 · Week

    static func drawWeek(_ ctx: inout GraphicsContext, _ plot: PlotArea, _ vp: Viewport, _ data: TimelineData, _ hits: HitRegistry) {
        let lo = vp.centerT - vp.span * 0.6
        let hi = vp.centerT + vp.span * 0.6
        let todayStart = startOfDay(data.nowT)
        var dayT = startOfDay(lo)
        var guardN = 0
        while dayT <= hi && guardN < 16 {
            guardN += 1
            let cur = dayT
            dayT += 86400

            let yTop = plot.y(for: cur + 86400, vp: vp)
            let yBot = plot.y(for: cur, vp: vp)
            let topC = max(plot.top, yTop)
            let botC = min(plot.bottom, yBot)
            let blockH = botC - topC
            if blockH < 34 { continue }

            let isToday = abs(cur - todayStart) < 1
            if isToday {
                let bg = CGRect(x: plot.axisX + 4, y: topC + 1, width: plot.trailX - plot.axisX, height: blockH - 2)
                let bp = Path(roundedRect: bg, cornerRadius: 12)
                ctx.fill(bp, with: .color(Palette.cyan.opacity(0.07)))
                ctx.stroke(bp, with: .color(Palette.cyan.opacity(0.22)), lineWidth: 0.8)
            }

            var lineP = Path()
            lineP.move(to: CGPoint(x: plot.axisX, y: topC + 1))
            lineP.addLine(to: CGPoint(x: plot.trailX, y: topC + 1))
            ctx.stroke(lineP, with: .color(Color.white.opacity(0.14)), lineWidth: 1)

            let midY = plot.y(for: cur + 12 * 3600, vp: vp)
            if midY > plot.top && midY < plot.bottom {
                ctx.fill(Path(ellipseIn: CGRect(x: plot.axisX - 4, y: midY - 4, width: 8, height: 8)),
                         with: .color(isToday ? Palette.cyan : Color.white.opacity(0.75)))
            }

            let list = data.eventsBetween(cur, cur + 86400 - 1).filter { $0.start >= cur }.sorted { $0.start > $1.start }

            let header = "\(monthDayText(cur)) · \(DateText.weekday(cur + 12 * 3600))"
            drawText(&ctx, header, at: CGPoint(x: plot.axisX + 12, y: topC + 14), anchor: .leading,
                     size: 11.5, weight: .bold, color: isToday ? Palette.cyan : Color.white.opacity(0.92))
            if !list.isEmpty {
                drawText(&ctx, "\(list.count) 件", at: CGPoint(x: plot.trailX - 8, y: topC + 14), anchor: .trailing,
                         size: 9.5, weight: .medium, color: Color.white.opacity(0.42))
            }

            let rowStep: CGFloat = 23
            let avail = blockH - 24
            var maxRows = max(1, Int(avail / rowStep))
            if maxRows > 5 { maxRows = 5 }
            if maxRows > list.count { maxRows = list.count }
            var rowY = topC + 24
            for i in 0..<maxRows {
                let e = list[i]
                let r = CGRect(x: plot.axisX + 12, y: rowY, width: plot.trailX - plot.axisX - 12, height: 21)
                drawEventRow(&ctx, r, e)
                hits.add(r, .event(e.id))
                rowY += rowStep
            }
        }
    }

    static func drawEventRow(_ ctx: inout GraphicsContext, _ r: CGRect, _ e: TimelineEvent) {
        let rp = Path(roundedRect: r, cornerRadius: 8)
        ctx.fill(rp, with: .color(e.category.color.opacity(0.15)))
        ctx.stroke(rp, with: .color(e.category.color.opacity(0.36)), lineWidth: 0.7)

        let ts: CGFloat = 16
        let tr = CGRect(x: r.minX + 3, y: r.midY - ts / 2, width: ts, height: ts)
        let g = Gradient(colors: [e.category.color, e.category.color.opacity(0.45)])
        ctx.fill(Path(roundedRect: tr, cornerRadius: 5), with: .linearGradient(g, startPoint: CGPoint(x: tr.minX, y: tr.minY), endPoint: CGPoint(x: tr.maxX, y: tr.maxY)))
        drawText(&ctx, e.category.emoji, at: CGPoint(x: tr.midX, y: tr.midY), anchor: .center, size: 8.5, weight: .regular, color: Color.white)

        let timeStr = DateText.hm(e.start)
        drawText(&ctx, timeStr, at: CGPoint(x: r.maxX - 6, y: r.midY), anchor: .trailing, size: 8.5, weight: .medium, color: Color.white.opacity(0.5))
        let titleMax = r.width - ts - 6 - 12 - 36
        let title = truncate(e.title, maxWidth: titleMax, size: 11.5)
        drawText(&ctx, title, at: CGPoint(x: tr.maxX + 6, y: r.midY), anchor: .leading, size: 11.5, weight: .semibold, color: Color.white.opacity(0.94))
    }

    // MARK: - L4 / L5 · Day / Hour

    static func drawDay(_ ctx: inout GraphicsContext, _ plot: PlotArea, _ vp: Viewport, _ data: TimelineData, _ hits: HitRegistry, detailed: Bool) {
        let lo = vp.centerT - vp.span * 0.55
        let hi = vp.centerT + vp.span * 0.55
        let step = tickStep(span: vp.span, height: plot.height)
        var tickT = ceil(lo / step) * step
        var guardN = 0
        while tickT <= hi && guardN < 90 {
            guardN += 1
            let y = plot.y(for: tickT, vp: vp)
            if y >= plot.top - 10 && y <= plot.bottom + 10 {
                var tp = Path()
                tp.move(to: CGPoint(x: plot.axisX - 10, y: y))
                tp.addLine(to: CGPoint(x: plot.axisX - 3, y: y))
                ctx.stroke(tp, with: .color(Color.white.opacity(0.3)), lineWidth: 1)
                var gp = Path()
                gp.move(to: CGPoint(x: plot.axisX + 4, y: y))
                gp.addLine(to: CGPoint(x: plot.trailX, y: y))
                ctx.stroke(gp, with: .color(Color.white.opacity(0.055)), lineWidth: 1)
                drawText(&ctx, DateText.hm(tickT), at: CGPoint(x: plot.axisX - 15, y: y), anchor: .trailing, size: 10, weight: .medium, color: Color.white.opacity(0.62))
            }
            tickT += step
        }
        drawSpanBars(&ctx, plot, vp, data)

        let evs = data.eventsBetween(lo, hi).filter { $0.start >= lo - 86400 && $0.start <= hi + 600 }.sorted { $0.start > $1.start }
        let cardX = plot.axisX + 18
        let cardW = plot.trailX - cardX
        var cursor = plot.top - 6
        for e in evs {
            let ys = plot.y(for: e.start, vp: vp)
            if ys < plot.top - 14 { continue }
            let rawEnd = e.isSpan ? (e.end ?? e.start) : (e.start + 30 * 60)
            let ye = plot.y(for: rawEnd, vp: vp)
            var top = ye
            if top < cursor { top = cursor }
            if top > plot.bottom - 18 { break }
            var h = ys - top
            if h < 26 { h = 26 }
            if h > 170 { h = 170 }
            let r = CGRect(x: cardX, y: top, width: cardW, height: h)

            // 轴上时间标记
            var cp = Path()
            cp.move(to: CGPoint(x: plot.axisX + 2, y: ys))
            cp.addLine(to: CGPoint(x: plot.axisX + 13, y: ys))
            ctx.stroke(cp, with: .color(e.category.color.opacity(0.8)), lineWidth: 1.5)
            ctx.fill(Path(ellipseIn: CGRect(x: plot.axisX - 3.5, y: ys - 3.5, width: 7, height: 7)), with: .color(e.category.color))

            drawEventCard(&ctx, r, e, detailed: detailed)
            hits.add(r, .event(e.id))
            cursor = top + h + 5
        }
    }

    static func drawEventCard(_ ctx: inout GraphicsContext, _ r: CGRect, _ e: TimelineEvent, detailed: Bool) {
        let rp = Path(roundedRect: r, cornerRadius: 12)
        ctx.fill(rp, with: .color(e.category.color.opacity(0.16)))
        ctx.stroke(rp, with: .color(e.category.color.opacity(0.5)), lineWidth: 0.9)
        ctx.fill(Path(roundedRect: CGRect(x: r.minX, y: r.minY + 4, width: 3.5, height: max(2, r.height - 8)), cornerRadius: 1.75), with: .color(e.category.color))

        if r.height < 46 {
            drawText(&ctx, e.category.emoji, at: CGPoint(x: r.minX + 18, y: r.midY), anchor: .center, size: 12, weight: .regular, color: Color.white)
            let timeText = DateText.hm(e.start)
            drawText(&ctx, timeText, at: CGPoint(x: r.maxX - 10, y: r.midY), anchor: .trailing, size: 10, weight: .medium, color: Color.white.opacity(0.55))
            let tw = textWidth(timeText, size: 10)
            let title = truncate(e.title, maxWidth: r.width - 32 - tw - 24, size: 12.5)
            drawText(&ctx, title, at: CGPoint(x: r.minX + 32, y: r.midY), anchor: .leading, size: 12.5, weight: .semibold, color: Color.white)
            return
        }

        let th = min(CGFloat(40), r.height - 12)
        let tr = CGRect(x: r.minX + 9, y: r.minY + 11, width: th, height: th)
        let g = Gradient(colors: [e.category.color, e.category.color.opacity(0.4)])
        ctx.fill(Path(roundedRect: tr, cornerRadius: 9), with: .linearGradient(g, startPoint: CGPoint(x: tr.minX, y: tr.minY), endPoint: CGPoint(x: tr.maxX, y: tr.maxY)))
        drawText(&ctx, e.category.emoji, at: CGPoint(x: tr.midX, y: tr.midY), anchor: .center, size: th * 0.46, weight: .regular, color: Color.white)

        if e.photoCount > 0 {
            let badge = "\(e.photoCount) 张"
            let bw = textWidth(badge, size: 8.5) + 10
            let br = CGRect(x: tr.maxX - bw + 6, y: tr.maxY - 12, width: bw, height: 14)
            ctx.fill(Path(roundedRect: br, cornerRadius: 7), with: .color(Color.black.opacity(0.6)))
            drawText(&ctx, badge, at: CGPoint(x: br.midX, y: br.midY), anchor: .center, size: 8.5, weight: .semibold, color: Color.white)
        }

        let tx = tr.maxX + 10
        let maxW = r.maxX - 12 - tx
        let title = truncate(e.title, maxWidth: maxW, size: 13.5)
        drawText(&ctx, title, at: CGPoint(x: tx, y: r.minY + 17), anchor: .leading, size: 13.5, weight: .semibold, color: Color.white)

        var timeStr = "\(DateText.hm(e.start)) · \(e.category.name)"
        if let end = e.end, end > e.start {
            let dur = end - e.start
            if dur >= 86400 {
                timeStr = "\(DateText.hm(e.start)) · 持续 \(max(1, Int((dur / 86400).rounded()))) 天 · \(e.category.name)"
            } else {
                timeStr = "\(DateText.hm(e.start)) – \(DateText.hm(end)) · \(e.category.name)"
            }
        }
        drawText(&ctx, truncate(timeStr, maxWidth: maxW, size: 10), at: CGPoint(x: tx, y: r.minY + 34), anchor: .leading, size: 10, weight: .medium, color: Color.white.opacity(0.6))

        if r.height >= 66 && !e.place.isEmpty {
            drawText(&ctx, truncate("◦ \(e.place)", maxWidth: maxW, size: 10.5), at: CGPoint(x: tx, y: r.minY + 51), anchor: .leading,
                     size: 10.5, weight: .medium, color: Palette.cyan.opacity(0.9))
        }
        if r.height >= 88 && !e.note.isEmpty {
            let noteSize: CGFloat = detailed ? 10.5 : 10
            drawText(&ctx, truncate(e.note, maxWidth: maxW, size: noteSize), at: CGPoint(x: tx, y: r.minY + 69), anchor: .leading,
                     size: noteSize, weight: .regular, color: Color.white.opacity(0.62))
        }
    }
}