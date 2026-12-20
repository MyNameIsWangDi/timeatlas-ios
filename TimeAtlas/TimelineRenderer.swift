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

/// 横向时间画布：时间从左往右流动，缩放/拖动/双击/双指都以 X 轴为时间轴。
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

    static func clampX(_ x: CGFloat, _ w: CGFloat, _ plot: PlotArea) -> CGFloat {
        let lo = plot.left
        let hi = max(plot.left, plot.right - w)
        return min(max(x, lo), hi)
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

    static func tickStep(span: Double, length: CGFloat) -> Double {
        let raw = span * 50.0 / Double(max(1, length))
        let cands: [Double] = [60, 120, 300, 600, 900, 1800, 3600, 7200, 10800, 21600, 43200, 86400]
        for c in cands where c >= raw { return c }
        return 86400 * 7
    }

    // MARK: - Now line / Minimap

    static func drawNow(_ ctx: inout GraphicsContext, _ plot: PlotArea, _ vp: Viewport, _ data: TimelineData) {
        let x = plot.x(for: data.nowT, vp: vp)
        if x < plot.left - 8 || x > plot.right + 8 { return }
        let cx = min(max(x, plot.left), plot.right)
        var p = Path()
        p.move(to: CGPoint(x: cx, y: plot.top - 6))
        p.addLine(to: CGPoint(x: cx, y: plot.bottom + 6))
        ctx.stroke(p, with: .color(Color.white.opacity(0.30)), style: StrokeStyle(lineWidth: 1, dash: [3, 5]))

        let label = "今天"
        let w = textWidth(label, size: 11) + 20
        let px = clampX(cx - w / 2, w, plot)
        let r = CGRect(x: px, y: plot.top - 26, width: w, height: 20)
        ctx.fill(Path(roundedRect: r, cornerRadius: 10), with: .color(Palette.cyan.opacity(0.95)))
        drawText(&ctx, label, at: CGPoint(x: r.midX, y: r.midY), anchor: .center, size: 11, weight: .bold, color: Color(hex: 0x05202B))
    }

    static func drawMinimap(_ ctx: inout GraphicsContext, _ plot: PlotArea, _ vp: Viewport, _ data: TimelineData) {
        let y = plot.minimapY
        let h: CGFloat = 10
        let track = CGRect(x: plot.left, y: y - h / 2, width: plot.plotW, height: h)
        ctx.fill(Path(roundedRect: track, cornerRadius: 5), with: .color(Color.white.opacity(0.07)))
        ctx.stroke(Path(roundedRect: track, cornerRadius: 5), with: .color(Color.white.opacity(0.12)), lineWidth: 0.8)

        let bins = data.minimapBins
        let n = bins.count
        if n > 0 {
            let bw = max(1.2, plot.plotW / CGFloat(n) - 0.5)
            for i in 0..<n {
                let v = bins[i]
                if v <= 0.02 { continue }
                let bx = plot.left + CGFloat(i) / CGFloat(n) * plot.plotW
                let bh: CGFloat = 2 + CGFloat(v) * 7
                let r = CGRect(x: bx, y: y - bh / 2, width: bw, height: bh)
                ctx.fill(Path(roundedRect: r, cornerRadius: 1), with: .color(Palette.cyan.opacity(0.6)))
            }
        }

        let lo = vp.centerT - vp.span / 2
        let hi = vp.centerT + vp.span / 2
        let x1 = plot.mapX(for: lo, birth: data.birthT, now: data.nowT)
        let x2 = plot.mapX(for: hi, birth: data.birthT, now: data.nowT)
        let fx = min(x1, x2)
        let fw = max(10, abs(x2 - x1))
        let frame = CGRect(x: fx, y: y - 10, width: fw, height: 20)
        ctx.fill(Path(roundedRect: frame, cornerRadius: 10), with: .color(Color.white.opacity(0.10)))
        ctx.stroke(Path(roundedRect: frame, cornerRadius: 10), with: .color(Color.white.opacity(0.9)), lineWidth: 1.5)
    }

    // MARK: - L0 · Life (横向：年度柱状山脉)

    static func drawLife(_ ctx: inout GraphicsContext, _ plot: PlotArea, _ vp: Viewport, _ data: TimelineData, _ hits: HitRegistry) {
        let lo = vp.centerT - vp.span * 0.6
        let hi = vp.centerT + vp.span * 0.6
        let cal = TimelineCal.cal
        let y0 = cal.component(.year, from: Date(timeIntervalSince1970: data.birthT))
        let y1 = cal.component(.year, from: Date(timeIntervalSince1970: data.nowT))
        guard y1 >= y0 && y1 - y0 <= 120 else { return }
        let neutral = Color(hex: 0x5C668E)
        let axisY = plot.bottom - 46
        let day = 86400.0
        let pxPerYear = plot.plotW / CGFloat(max(1, vp.span / (365.25 * day)))
        let labelStep = max(1, Int(ceil(34.0 / max(1, pxPerYear))))
        let laneAreaTop = plot.top + 8
        let lanePitch: CGFloat = 26
        let barTopLimit = plot.top + 90
        let maxH = max(40, axisY - barTopLimit)

        var maxC = 1
        for y in y0...y1 {
            if let st = data.yearStats[y] { maxC = max(maxC, st.count) }
        }

        // 基线
        var axis = Path()
        axis.move(to: CGPoint(x: plot.left, y: axisY))
        axis.addLine(to: CGPoint(x: plot.right, y: axisY))
        ctx.stroke(axis, with: .color(Color.white.opacity(0.18)), lineWidth: 1)

        // 年度柱（带锯齿山脉感的渐变条）
        for year in (y0...y1).reversed() {
            let s = yearStart(year)
            let rawEnd = yearStart(year + 1)
            let e = min(rawEnd, data.nowT + day * 2)
            if rawEnd < lo || s > hi { continue }
            let x1 = plot.x(for: s, vp: vp)
            let x2 = plot.x(for: e, vp: vp)
            let xs = max(plot.left, x1)
            let xe = min(plot.right, x2)
            let w = xe - xs
            if w < 1.2 { continue }

            let stat = data.yearStats[year]
            let count = stat?.count ?? 0
            let cat: Color = stat?.topCategory.color ?? neutral
            var barH: CGFloat = 4
            if count > 0 {
                let ratio = Double(count) / Double(maxC)
                barH = max(8, maxH * CGFloat(pow(max(0, ratio), 0.62)))
            }
            let topY = axisY - barH
            let rr = CGRect(x: xs + 0.6, y: topY, width: max(1, w - 1.2), height: barH)
            let rp = Path(roundedRect: rr, cornerRadius: min(5, w * 0.3))
            let g = Gradient(colors: [cat.opacity(count > 0 ? 0.78 : 0.16), cat.opacity(count > 0 ? 0.16 : 0.05)])
            ctx.fill(rp, with: .linearGradient(g, startPoint: CGPoint(x: rp.boundingRect.midX, y: topY), endPoint: CGPoint(x: rp.boundingRect.midX, y: axisY)))
            if count > 0 {
                ctx.stroke(rp, with: .color(cat.opacity(0.6)), lineWidth: 0.7)
            }

            // 刻度
            var tp = Path()
            tp.move(to: CGPoint(x: x1, y: axisY - 4))
            tp.addLine(to: CGPoint(x: x1, y: axisY + 4))
            ctx.stroke(tp, with: .color(Color.white.opacity(0.24)), lineWidth: 1)

            // 年标签
            if (year - y0) % labelStep == 0 || year == y1 {
                let cx = xs + w / 2
                if cx > plot.left + 12 && cx < plot.right - 12 {
                    drawText(&ctx, "\(year)", at: CGPoint(x: cx, y: axisY + 16), anchor: .center,
                             size: 9.5, weight: .semibold, color: Color.white.opacity(0.74))
                    if pxPerYear * CGFloat(labelStep) >= 34 {
                        drawText(&ctx, "\(max(0, year - y0))岁", at: CGPoint(x: cx, y: axisY + 29), anchor: .center,
                                 size: 8, weight: .medium, color: Color.white.opacity(0.38))
                    }
                }
            }

            // 里程碑星标（贴在柱顶）
            if let ms = stat?.milestone, count > 0, w >= 7 {
                drawText(&ctx, "★", at: CGPoint(x: xs + w / 2, y: topY - 8), anchor: .center, size: 8.5, weight: .bold, color: Color(hex: 0xFFD66B))
            }
        }

        // 里程碑药丸（在顶部车道排布，避免重叠）
        let space = LabelSpace()
        let msAll = data.eventsBetween(lo, hi).filter { $0.importance >= 3 }.sorted { $0.start < $1.start }
        for e in msAll {
            let px0 = plot.x(for: e.start, vp: vp)
            if px0 < plot.left - 20 || px0 > plot.right + 20 { continue }
            let px = min(max(px0, plot.left), plot.right)
            let label = "★ \(e.title)"
            let fs: CGFloat = 10.5
            let w = min(textWidth(label, size: fs) + 26, 172)
            let x = clampX(px - w / 2, w, plot)
            var placed = false
            for lane in 0..<3 {
                let r = CGRect(x: x, y: laneAreaTop + CGFloat(lane) * lanePitch, width: max(40, w), height: 22)
                if space.claim(r) {
                    var lp = Path()
                    lp.move(to: CGPoint(x: px, y: r.maxY))
                    lp.addLine(to: CGPoint(x: px, y: axisY - 2))
                    ctx.stroke(lp, with: .color(e.category.color.opacity(0.42)), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
                    let rp = Path(roundedRect: r, cornerRadius: 11)
                    ctx.fill(rp, with: .color(Color(hex: 0x151A36).opacity(0.95)))
                    ctx.stroke(rp, with: .color(e.category.color.opacity(0.62)), lineWidth: 0.8)
                    let txt = truncate(label, maxWidth: r.width - 14, size: fs)
                    drawText(&ctx, txt, at: CGPoint(x: r.midX, y: r.midY), anchor: .center,
                             size: fs, weight: .semibold, color: Color.white.opacity(0.95))
                    hits.add(r, .event(e.id))
                    placed = true
                    break
                }
            }
            _ = placed
        }
        _ = lanePitch
    }

    // MARK: - L1 · Year (横向：12 个月气泡)

    static func bubbleRadius(_ count: Int) -> CGFloat {
        7 + min(6, CGFloat(Double(count).squareRoot()) * 1.0)
    }

    static func drawMonthBubble(_ ctx: inout GraphicsContext, center: CGPoint, count: Int, key: Int, data: TimelineData) {
        let r = bubbleRadius(count)
        let rect = CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
        ctx.fill(Path(ellipseIn: rect.insetBy(dx: -3.5, dy: -3.5)), with: .color(Color.white.opacity(0.05)))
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
            ctx.stroke(p, with: .color(cat.color.opacity(0.95)), style: StrokeStyle(lineWidth: 3.8, lineCap: .butt))
            angle = end
        }

        drawText(&ctx, "\(count)", at: center, anchor: .center, size: min(10.5, r * 0.7), weight: .bold, color: Color.white)
    }

    static func drawYear(_ ctx: inout GraphicsContext, _ plot: PlotArea, _ vp: Viewport, _ data: TimelineData, _ hits: HitRegistry) {
        let lo = vp.centerT - vp.span * 0.55
        let hi = vp.centerT + vp.span * 0.55
        let cal = TimelineCal.cal
        let axisY = plot.midY + 46

        var axis = Path()
        axis.move(to: CGPoint(x: plot.left, y: axisY))
        axis.addLine(to: CGPoint(x: plot.right, y: axisY))
        ctx.stroke(axis, with: .color(Color.white.opacity(0.20)), lineWidth: 1)

        var cursor = monthStart(lo)
        var guardN = 0
        while cursor <= hi && guardN < 40 {
            guardN += 1
            let d = Date(timeIntervalSince1970: cursor)
            let year = cal.component(.year, from: d)
            let month = cal.component(.month, from: d)
            let nextT = cal.date(byAdding: .month, value: 1, to: d)?.timeIntervalSince1970 ?? (cursor + 30 * 86400)
            let x1 = plot.x(for: cursor, vp: vp)
            let x2 = plot.x(for: nextT, vp: vp)
            let cx = (x1 + x2) / 2

            if x1 >= plot.left - 4 && x1 <= plot.right + 4 {
                var tp = Path()
                tp.move(to: CGPoint(x: x1, y: axisY - 5))
                tp.addLine(to: CGPoint(x: x1, y: axisY + 5))
                ctx.stroke(tp, with: .color(Color.white.opacity(0.32)), lineWidth: 1)
                if x1 > plot.left + 2 {
                    var gp = Path()
                    gp.move(to: CGPoint(x: x1, y: axisY - 44))
                    gp.addLine(to: CGPoint(x: x1, y: axisY - 5))
                    ctx.stroke(gp, with: .color(Color.white.opacity(0.06)), lineWidth: 1)
                }
            }
            if cx > plot.left + 8 && cx < plot.right - 8 {
                drawText(&ctx, "\(month)月", at: CGPoint(x: cx, y: axisY + 18), anchor: .center,
                         size: 10.5, weight: .semibold, color: Color.white.opacity(0.78))
                if month == 1 {
                    drawText(&ctx, "\(year)", at: CGPoint(x: cx, y: axisY + 32), anchor: .center,
                             size: 8.5, weight: .bold, color: Palette.cyan.opacity(0.85))
                }
            }

            let key = year * 12 + (month - 1)
            let count = data.monthCount[key] ?? 0
            if count > 0 {
                let mid = cursor + 15 * 86400
                let bx = plot.x(for: mid, vp: vp)
                if bx > plot.left + 6 && bx < plot.right - 6 {
                    drawMonthBubble(&ctx, center: CGPoint(x: bx, y: axisY), count: count, key: key, data: data)
                    let rr = bubbleRadius(count) + 3
                    hits.add(CGRect(x: bx - rr, y: axisY - rr, width: rr * 2, height: rr * 2), .cluster(time: mid, span: 34 * 86400))
                }
            }
            cursor = nextT
        }

        // 里程碑卡片（气泡上方车道）
        let space = LabelSpace()
        let top = data.eventsBetween(lo, hi).filter { $0.importance >= 3 }.sorted { $0.start < $1.start }
        let laneTop = plot.top + 12
        let lanePitch: CGFloat = 26
        for e in top {
            let px0 = plot.x(for: e.start, vp: vp)
            if px0 < plot.left - 20 || px0 > plot.right + 20 { continue }
            let px = min(max(px0, plot.left), plot.right)
            let w: CGFloat = 168
            let x = clampX(px - w / 2, w, plot)
            var placed = false
            for lane in 0..<4 {
                let r = CGRect(x: x, y: laneTop + CGFloat(lane) * lanePitch, width: w, height: 22)
                if space.claim(r) {
                    var lp = Path()
                    lp.move(to: CGPoint(x: px, y: r.maxY))
                    lp.addLine(to: CGPoint(x: px, y: axisY - 14))
                    ctx.stroke(lp, with: .color(e.category.color.opacity(0.45)), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
                    let rp = Path(roundedRect: r, cornerRadius: 11)
                    ctx.fill(rp, with: .color(Color(hex: 0x161B36).opacity(0.95)))
                    ctx.stroke(rp, with: .color(e.category.color.opacity(0.58)), lineWidth: 0.8)
                    ctx.fill(Path(roundedRect: CGRect(x: r.minX + 5, y: r.minY + 6, width: 3, height: r.height - 12), cornerRadius: 1.5), with: .color(e.category.color))
                    let fs: CGFloat = 10.5
                    let txt = truncate("\(monthDayText(e.start)) \(e.title)", maxWidth: w - 16, size: fs)
                    drawText(&ctx, txt, at: CGPoint(x: r.minX + 14, y: r.midY), anchor: .leading,
                             size: fs, weight: .semibold, color: Color.white.opacity(0.95))
                    hits.add(r, .event(e.id))
                    placed = true
                    break
                }
            }
            _ = placed
        }
    }

    // MARK: - Span bars

    static func drawSpanBars(_ ctx: inout GraphicsContext, _ plot: PlotArea, _ vp: Viewport, _ data: TimelineData, y: CGFloat, h: CGFloat) {
        let lo = vp.centerT - vp.span * 0.58
        let hi = vp.centerT + vp.span * 0.58
        let evs = data.eventsBetween(lo, hi)
        for e in evs where e.isSpan {
            guard let en = e.end else { continue }
            if en - e.start < 30 * 60 { continue }
            let x1 = plot.x(for: e.start, vp: vp)
            let x2 = plot.x(for: en, vp: vp)
            let xs = max(plot.left, x1)
            let xe = min(plot.right, x2)
            if xe <= xs { continue }
            let r = CGRect(x: xs, y: y, width: max(4, xe - xs), height: h)
            ctx.fill(Path(roundedRect: r, cornerRadius: h / 2), with: .color(e.category.color.opacity(0.85)))
        }
    }

    // MARK: - L2 · Month (横向：30 天)

    static func drawMonth(_ ctx: inout GraphicsContext, _ plot: PlotArea, _ vp: Viewport, _ data: TimelineData, _ hits: HitRegistry) {
        let lo = vp.centerT - vp.span * 0.6
        let hi = vp.centerT + vp.span * 0.6
        let space = LabelSpace()
        let todayStart = startOfDay(data.nowT)
        let axisY = plot.midY + 54
        let pxPerDay = plot.plotW / CGFloat(max(1, vp.span / 86400))
        let labelStep = max(1, Int(ceil(28.0 / max(1, pxPerDay))))

        var axis = Path()
        axis.move(to: CGPoint(x: plot.left, y: axisY))
        axis.addLine(to: CGPoint(x: plot.right, y: axisY))
        ctx.stroke(axis, with: .color(Color.white.opacity(0.20)), lineWidth: 1)

        // 日刻度 + 周分隔线
        var dayT = startOfDay(lo)
        var guardN = 0
        while dayT <= hi && guardN < 70 {
            guardN += 1
            let x = plot.x(for: dayT, vp: vp)
            let nextX = plot.x(for: dayT + 86400, vp: vp)
            let cx = (x + nextX) / 2
            if x >= plot.left - 2 && x <= plot.right + 2 {
                let wd = DateText.weekdayIndex(dayT + 12 * 3600)
                let isToday = abs(dayT - todayStart) < 1
                let isMonday = wd == 1
                var tp = Path()
                tp.move(to: CGPoint(x: x, y: axisY - 4))
                tp.addLine(to: CGPoint(x: x, y: axisY + 4))
                ctx.stroke(tp, with: .color(Color.white.opacity(isToday ? 0.85 : 0.26)), lineWidth: 1)
                if isMonday {
                    var gp = Path()
                    gp.move(to: CGPoint(x: x, y: plot.top + 80))
                    gp.addLine(to: CGPoint(x: x, y: axisY - 4))
                    ctx.stroke(gp, with: .color(Color.white.opacity(0.10)), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
                }
                if guardN % labelStep == 1 || isToday {
                    let dayNum = TimelineCal.cal.component(.day, from: Date(timeIntervalSince1970: dayT))
                    if cx > plot.left + 8 && cx < plot.right - 8 {
                        drawText(&ctx, "\(dayNum)", at: CGPoint(x: cx, y: axisY + 17), anchor: .center,
                                 size: 9.5, weight: isToday ? .bold : .medium, color: isToday ? Palette.cyan : Color.white.opacity(0.66))
                    }
                }
            }
            dayT += 86400
        }

        drawSpanBars(&ctx, plot, vp, data, y: axisY - 8, h: 4)

        let evs = data.eventsBetween(lo, hi)
        var groups: [Double: [TimelineEvent]] = [:]
        for e in evs {
            let day = startOfDay(e.start)
            groups[day, default: []].append(e)
        }
        for key in groups.keys.sorted() {
            let list = groups[key] ?? []
            let dayMid = key + 12 * 3600
            let bx = plot.x(for: dayMid, vp: vp)
            if bx < plot.left - 20 || bx > plot.right + 20 { continue }

            if list.count >= 5 {
                let cat = TimelineData.dominant(list)
                let r: CGFloat = 8 + min(6, CGFloat(Double(list.count).squareRoot()) * 1.0)
                let rect = CGRect(x: bx - r, y: axisY - r, width: r * 2, height: r * 2)
                ctx.fill(Path(ellipseIn: rect.insetBy(dx: -3.5, dy: -3.5)), with: .color(cat.color.opacity(0.16)))
                let g = Gradient(colors: [cat.color, cat.color.opacity(0.55)])
                ctx.fill(Path(ellipseIn: rect), with: .linearGradient(g, startPoint: CGPoint(x: rect.minX, y: rect.minY), endPoint: CGPoint(x: rect.maxX, y: rect.maxY)))
                ctx.stroke(Path(ellipseIn: rect), with: .color(Color.white.opacity(0.4)), lineWidth: 1)
                drawText(&ctx, "\(list.count)", at: CGPoint(x: rect.midX, y: rect.midY), anchor: .center, size: 10, weight: .bold, color: Color.white)
                hits.add(rect, .cluster(time: dayMid, span: 24 * 3600))
            } else {
                for e in list {
                    let x = plot.x(for: e.start, vp: vp)
                    if x < plot.left - 4 || x > plot.right + 4 { continue }
                    let dot = CGRect(x: x - 3.5, y: axisY - 3.5, width: 7, height: 7)
                    ctx.fill(Path(ellipseIn: dot), with: .color(e.category.color))
                    ctx.stroke(Path(ellipseIn: dot), with: .color(Color.white.opacity(0.35)), lineWidth: 0.6)
                }
            }

            for e in list where e.importance >= 2 {
                let px0 = plot.x(for: e.start, vp: vp)
                if px0 < plot.left - 10 || px0 > plot.right + 10 { continue }
                let px = min(max(px0, plot.left), plot.right)
                let fs: CGFloat = 11
                let star: CGFloat = e.importance >= 3 ? 11 : 0
                let label = truncate(e.title, maxWidth: 150, size: fs)
                let w = min(textWidth(label, size: fs) + 18 + star, 164)
                let x = clampX(px - w / 2, w, plot)
                var placed = false
                for lane in 0..<5 {
                    let r = CGRect(x: x, y: plot.top + 12 + CGFloat(lane) * 25, width: max(40, w), height: 22)
                    if space.claim(r) {
                        var lp = Path()
                        lp.move(to: CGPoint(x: px, y: r.maxY))
                        lp.addLine(to: CGPoint(x: px, y: axisY - 12))
                        ctx.stroke(lp, with: .color(e.category.color.opacity(0.42)), lineWidth: 0.8)
                        let rp = Path(roundedRect: r, cornerRadius: 11)
                        ctx.fill(rp, with: .color(Color(hex: 0x151A36).opacity(0.95)))
                        ctx.stroke(rp, with: .color(e.category.color.opacity(e.importance >= 3 ? 0.66 : 0.42)), lineWidth: 0.8)
                        if e.importance >= 3 {
                            drawText(&ctx, "★", at: CGPoint(x: r.minX + 11, y: r.midY), anchor: .center, size: 8.5, weight: .bold, color: e.category.color)
                            drawText(&ctx, label, at: CGPoint(x: r.minX + 19, y: r.midY), anchor: .leading, size: fs, weight: .semibold, color: Color.white.opacity(0.95))
                        } else {
                            drawText(&ctx, label, at: CGPoint(x: r.minX + 9, y: r.midY), anchor: .leading, size: fs, weight: .medium, color: Color.white.opacity(0.92))
                        }
                        hits.add(r, .event(e.id))
                        placed = true
                        break
                    }
                }
                _ = placed
            }
        }
    }

    // MARK: - L3 · Week (横向：7 日列)

    static func drawWeek(_ ctx: inout GraphicsContext, _ plot: PlotArea, _ vp: Viewport, _ data: TimelineData, _ hits: HitRegistry) {
        let lo = vp.centerT - vp.span * 0.6
        let hi = vp.centerT + vp.span * 0.6
        let todayStart = startOfDay(data.nowT)
        let top = plot.top + 4
        let bottom = plot.bottom
        let headerH: CGFloat = 64
        let chipH: CGFloat = 32
        let chipGap: CGFloat = 4

        var dayT = startOfDay(lo)
        var guardN = 0
        while dayT <= hi && guardN < 16 {
            guardN += 1
            let cur = dayT
            dayT += 86400

            let x1 = plot.x(for: cur, vp: vp)
            let x2 = plot.x(for: cur + 86400, vp: vp)
            let xs = max(plot.left, x1 + 1.5)
            let xe = min(plot.right, x2 - 1.5)
            let w = xe - xs
            if w < 22 { continue }

            let isToday = abs(cur - todayStart) < 1
            let colRect = CGRect(x: xs, y: top, width: w, height: bottom - top)
            if isToday {
                let bp = Path(roundedRect: colRect, cornerRadius: 14)
                ctx.fill(bp, with: .color(Palette.cyan.opacity(0.08)))
                ctx.stroke(bp, with: .color(Palette.cyan.opacity(0.26)), lineWidth: 0.9)
            } else {
                var lp = Path()
                lp.move(to: CGPoint(x: xs, y: top + 4))
                lp.addLine(to: CGPoint(x: xs, y: bottom - 4))
                ctx.stroke(lp, with: .color(Color.white.opacity(0.07)), lineWidth: 1)
            }

            let wd = DateText.weekdayIndex(cur + 12 * 3600)
            let dayNum = TimelineCal.cal.component(.day, from: Date(timeIntervalSince1970: cur))
            let monthNum = TimelineCal.cal.component(.month, from: Date(timeIntervalSince1970: cur))
            drawText(&ctx, isToday ? "今天" : DateText.shortWeekdays[wd], at: CGPoint(x: xs + 8, y: top + 15), anchor: .leading,
                     size: 10, weight: .semibold, color: isToday ? Palette.cyan : Color.white.opacity(0.55))
            drawText(&ctx, "\(dayNum)", at: CGPoint(x: xs + 8, y: top + 36), anchor: .leading,
                     size: 20, weight: .bold, color: isToday ? Palette.cyan : Color.white.opacity(0.94))
            if dayNum == 1 || guardN == 1 || w >= 40 {
                drawText(&ctx, "\(monthNum)月", at: CGPoint(x: xe - 6, y: top + 15), anchor: .trailing,
                         size: 8.5, weight: .medium, color: Color.white.opacity(0.36))
            }

            let list = data.eventsBetween(cur, cur + 86400 - 1).filter { $0.start >= cur }.sorted { $0.start < $1.start }
            if list.isEmpty {
                drawText(&ctx, "—", at: CGPoint(x: xs + w / 2, y: top + headerH + 10), anchor: .center,
                         size: 11, weight: .medium, color: Color.white.opacity(0.18))
                continue
            }

            let startY = top + headerH
            let avail = bottom - startY
            var maxRows = max(1, Int((avail + chipGap) / (chipH + chipGap)))
            if maxRows > list.count { maxRows = list.count }
            var rowY = startY
            for i in 0..<maxRows {
                let e = list[i]
                let r = CGRect(x: xs + 2, y: rowY, width: w - 4, height: chipH)
                drawWeekChip(&ctx, r, e)
                hits.add(r, .event(e.id))
                rowY += chipH + chipGap
            }
            if list.count > maxRows {
                drawText(&ctx, "+\(list.count - maxRows)", at: CGPoint(x: xs + w / 2, y: rowY + 6), anchor: .center,
                         size: 9.5, weight: .semibold, color: Color.white.opacity(0.45))
            }
        }
    }

    static func drawWeekChip(_ ctx: inout GraphicsContext, _ r: CGRect, _ e: TimelineEvent) {
        let rp = Path(roundedRect: r, cornerRadius: 8)
        ctx.fill(rp, with: .color(e.category.color.opacity(0.17)))
        ctx.stroke(rp, with: .color(e.category.color.opacity(0.40)), lineWidth: 0.7)
        ctx.fill(Path(roundedRect: CGRect(x: r.minX, y: r.minY + 5, width: 2.5, height: r.height - 10), cornerRadius: 1.25),
                 with: .color(e.category.color.opacity(0.9)))
        let tx = r.minX + 6
        let mw = r.width - 10
        drawText(&ctx, DateText.hm(e.start), at: CGPoint(x: tx, y: r.minY + 10), anchor: .leading,
                 size: 8, weight: .semibold, color: e.category.color.opacity(0.95))
        let title = truncate(e.title, maxWidth: mw, size: 9.2)
        drawText(&ctx, title, at: CGPoint(x: tx, y: r.minY + 22), anchor: .leading,
                 size: 9.2, weight: .semibold, color: Color.white.opacity(0.94))
    }

    // MARK: - L4 / L5 · Day / Hour (横向甘特式事件块)

    static func drawDay(_ ctx: inout GraphicsContext, _ plot: PlotArea, _ vp: Viewport, _ data: TimelineData, _ hits: HitRegistry, detailed: Bool) {
        let lo = vp.centerT - vp.span * 0.55
        let hi = vp.centerT + vp.span * 0.55
        let axisY = plot.top + 26
        let axisBottom = axisY + 26
        let step = tickStep(span: vp.span, length: plot.plotW)

        var axis = Path()
        axis.move(to: CGPoint(x: plot.left, y: axisY))
        axis.addLine(to: CGPoint(x: plot.right, y: axisY))
        ctx.stroke(axis, with: .color(Color.white.opacity(0.22)), lineWidth: 1)

        var tickT = ceil(lo / step) * step
        var guardN = 0
        while tickT <= hi && guardN < 60 {
            guardN += 1
            let x = plot.x(for: tickT, vp: vp)
            if x >= plot.left - 2 && x <= plot.right + 2 {
                var tp = Path()
                tp.move(to: CGPoint(x: x, y: axisY - 4))
                tp.addLine(to: CGPoint(x: x, y: axisY + 4))
                ctx.stroke(tp, with: .color(Color.white.opacity(0.32)), lineWidth: 1)
                var gp = Path()
                gp.move(to: CGPoint(x: x, y: axisBottom))
                gp.addLine(to: CGPoint(x: x, y: plot.bottom))
                ctx.stroke(gp, with: .color(Color.white.opacity(0.055)), lineWidth: 1)
                if x > plot.left + 6 && x < plot.right - 6 {
                    drawText(&ctx, DateText.hm(tickT), at: CGPoint(x: x, y: axisY + 17), anchor: .center,
                             size: 10, weight: .medium, color: Color.white.opacity(0.62))
                }
            }
            tickT += step
        }

        drawSpanBars(&ctx, plot, vp, data, y: axisY - 7, h: 4)

        let evs = data.eventsBetween(lo, hi).filter { $0.start >= lo - 86400 && $0.start <= hi + 600 }.sorted { $0.start < $1.start }
        let blockH: CGFloat = detailed ? 62 : 44
        let gap: CGFloat = 8
        let topY = axisY + 40
        var laneEnds: [CGFloat] = []
        var placed: [(e: TimelineEvent, rect: CGRect, xs0: CGFloat)] = []

        for e in evs {
            let xs0 = plot.x(for: e.start, vp: vp)
            let rawEnd = e.isSpan ? (e.end ?? (e.start + 1800)) : (e.start + 1800)
            let xe0 = plot.x(for: rawEnd, vp: vp)
            var xs = xs0
            let w = max(detailed ? 132 : 116, xe0 - xs0)
            if xs + w < plot.left - 8 { continue }
            if xs < plot.left { xs = plot.left }
            var xe = xs + w
            if xe > plot.right { xe = plot.right }
            let ww = xe - xs
            if ww < 34 { continue }

            var lane = -1
            for i in 0..<laneEnds.count {
                if laneEnds[i] + gap <= xs {
                    lane = i
                    break
                }
            }
            if lane < 0 {
                laneEnds.append(xe)
                lane = laneEnds.count - 1
            } else {
                laneEnds[lane] = xe
            }

            let y = topY + CGFloat(lane) * (blockH + gap)
            if y + blockH > plot.bottom + 2 { continue }
            placed.append((e, CGRect(x: xs, y: y, width: ww, height: blockH), xs0))
        }

        // 先画轴上标记与连接线，避免压住卡片文字
        for item in placed {
            let xs0 = item.xs0
            if xs0 >= plot.left - 2 && xs0 <= plot.right + 2 {
                let ax = min(max(xs0, plot.left), plot.right)
                var cp = Path()
                cp.move(to: CGPoint(x: ax, y: axisY + 4))
                cp.addLine(to: CGPoint(x: ax, y: item.rect.minY))
                ctx.stroke(cp, with: .color(item.e.category.color.opacity(0.5)), lineWidth: 1.2)
                ctx.fill(Path(ellipseIn: CGRect(x: ax - 3.5, y: axisY - 3.5, width: 7, height: 7)), with: .color(item.e.category.color))
            }
        }
        for item in placed {
            drawEventBlock(&ctx, item.rect, item.e, detailed: detailed)
            hits.add(item.rect, .event(item.e.id))
        }
    }

    static func drawEventBlock(_ ctx: inout GraphicsContext, _ r: CGRect, _ e: TimelineEvent, detailed: Bool) {
        let rp = Path(roundedRect: r, cornerRadius: 12)
        ctx.fill(rp, with: .color(e.category.color.opacity(0.17)))
        ctx.stroke(rp, with: .color(e.category.color.opacity(0.52)), lineWidth: 0.9)
        ctx.fill(Path(roundedRect: CGRect(x: r.minX + 2.5, y: r.minY + 5, width: 3.5, height: max(2, r.height - 10)), cornerRadius: 1.75),
                 with: .color(e.category.color))

        let tx = r.minX + 14
        let maxW = r.width - 24

        var timeStr = ""
        if let end = e.end, end > e.start {
            let dur = end - e.start
            if dur >= 86400 {
                timeStr = "\(DateText.hm(e.start)) · 持续 \(max(1, Int((dur / 86400).rounded()))) 天"
            } else {
                timeStr = "\(DateText.hm(e.start)) – \(DateText.hm(end))"
            }
        } else {
            timeStr = DateText.hm(e.start)
        }

        if !detailed {
            let title = truncate(e.title, maxWidth: maxW, size: 12)
            drawText(&ctx, title, at: CGPoint(x: tx, y: r.minY + 14), anchor: .leading,
                     size: 12, weight: .semibold, color: Color.white)
            let sub = truncate("\(timeStr) · \(e.category.name)", maxWidth: maxW, size: 9.5)
            drawText(&ctx, sub, at: CGPoint(x: tx, y: r.minY + 31), anchor: .leading,
                     size: 9.5, weight: .medium, color: Color.white.opacity(0.58))
            return
        }

        let emoji = e.category.emoji
        drawText(&ctx, emoji, at: CGPoint(x: tx + 7, y: r.minY + 17), anchor: .center, size: 13, weight: .regular, color: Color.white)
        let title = truncate(e.title, maxWidth: maxW - 20, size: 13)
        drawText(&ctx, title, at: CGPoint(x: tx + 18, y: r.minY + 17), anchor: .leading,
                 size: 13, weight: .semibold, color: Color.white)
        drawText(&ctx, truncate("\(timeStr) · \(e.category.name)", maxWidth: maxW, size: 9.5), at: CGPoint(x: tx, y: r.minY + 35), anchor: .leading,
                 size: 9.5, weight: .medium, color: Color.white.opacity(0.6))
        if !e.place.isEmpty && r.width >= 108 {
            drawText(&ctx, truncate("◦ \(e.place)", maxWidth: maxW, size: 9.5), at: CGPoint(x: tx, y: r.minY + 50), anchor: .leading,
                     size: 9.5, weight: .medium, color: Palette.cyan.opacity(0.9))
        }
    }
}