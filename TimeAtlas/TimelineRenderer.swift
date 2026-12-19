import SwiftUI

final class HitRegistry {
    enum Kind {
        case event(Int)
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

    // MARK: - Entry

    static func draw(_ ctx: inout GraphicsContext, size: CGSize, vp: Viewport, data: TimelineData, hits: HitRegistry) {
        let plot = PlotArea(width: size.width, height: size.height)
        hits.reset()
        drawAxis(&ctx, plot)
        let lod = LOD.forSpan(vp.span)
        switch lod {
        case .life:
            drawLife(&ctx, plot, vp, data, hits)
        case .year:
            drawYear(&ctx, plot, vp, data, hits)
        case .month:
            drawMonth(&ctx, plot, vp, data, hits)
        case .week:
            drawWeek(&ctx, plot, vp, data, hits)
        case .day:
            drawDay(&ctx, plot, vp, data, hits, detailed: false)
        case .hour:
            drawDay(&ctx, plot, vp, data, hits, detailed: true)
        }
        drawNow(&ctx, plot, vp, data)
        drawMinimap(&ctx, plot, vp, data)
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

    static func dominantCategory(_ list: [TimelineEvent]) -> EventCategory {
        var counts: [EventCategory: Int] = [:]
        for e in list { counts[e.category, default: 0] += 1 }
        return counts.max(by: { $0.value < $1.value })?.key ?? .life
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
        ctx.stroke(p, with: .color(Palette.cyan.opacity(0.10)), style: StrokeStyle(lineWidth: 16, lineCap: .round))
        ctx.stroke(p, with: .color(Palette.cyan.opacity(0.20)), style: StrokeStyle(lineWidth: 6, lineCap: .round))
        let g = Gradient(colors: [Palette.violet, Palette.cyan])
        ctx.stroke(p, with: .linearGradient(g, startPoint: CGPoint(x: x, y: plot.top), endPoint: CGPoint(x: x, y: plot.bottom)),
                   style: StrokeStyle(lineWidth: 2, lineCap: .round))
    }

    static func drawNow(_ ctx: inout GraphicsContext, _ plot: PlotArea, _ vp: Viewport, _ data: TimelineData) {
        let y = plot.y(for: data.nowT, vp: vp)
        if y < plot.top - 6 || y > plot.bottom + 6 { return }
        var p = Path()
        p.move(to: CGPoint(x: plot.axisX, y: y))
        p.addLine(to: CGPoint(x: plot.width - 48, y: y))
        ctx.stroke(p, with: .color(Color.white.opacity(0.35)), style: StrokeStyle(lineWidth: 1, dash: [3, 5]))

        let label = "今天"
        let w = textWidth(label, size: 11) + 18
        let r = CGRect(x: plot.width - 46 - w, y: y - 10, width: w, height: 20)
        ctx.fill(Path(roundedRect: r, cornerRadius: 10), with: .color(Palette.cyan.opacity(0.95)))
        drawText(&ctx, label, at: CGPoint(x: r.midX, y: r.midY), anchor: .center, size: 11, weight: .bold, color: Color(hex: 0x05202B))
    }

    static func drawMinimap(_ ctx: inout GraphicsContext, _ plot: PlotArea, _ vp: Viewport, _ data: TimelineData) {
        let w: CGFloat = 14
        let x = plot.width - 34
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

        // Chapters
        for ch in data.chapters {
            if ch.end < lo || ch.start > hi { continue }
            let yTop = max(plot.top, plot.y(for: ch.end, vp: vp))
            let yBot = min(plot.bottom, plot.y(for: ch.start, vp: vp))
            if yBot - yTop < 8 { continue }
            let rect = CGRect(x: 30, y: yTop, width: plot.width - 30 - 48, height: yBot - yTop)
            let rp = Path(roundedRect: rect, cornerRadius: 12)
            ctx.fill(rp, with: .color(ch.color.opacity(0.10)))
            ctx.stroke(rp, with: .color(ch.color.opacity(0.28)), lineWidth: 0.8)
            let accent = Path(roundedRect: CGRect(x: 30, y: yTop + 3, width: 3.5, height: max(2, yBot - yTop - 6)), cornerRadius: 1.75)
            ctx.fill(accent, with: .color(ch.color.opacity(0.9)))

            if yBot - yTop > 40 {
                drawText(&ctx, ch.title, at: CGPoint(x: plot.axisX + 14, y: yTop + 17), anchor: .leading,
                         size: 13, weight: .semibold, color: Color.white.opacity(0.92))
                let range = "\(yearText(ch.start)) – \(yearText(ch.end))"
                drawText(&ctx, range, at: CGPoint(x: plot.axisX + 14, y: yTop + 33), anchor: .leading,
                         size: 10, weight: .medium, color: Color.white.opacity(0.5))
                space.reserve(CGRect(x: plot.axisX + 12, y: yTop + 4, width: 176, height: 36))
            }
        }

        // Skyline (monthly activity)
        let pts = data.monthlySeries.filter { $0.t >= lo - 40 * 86400 && $0.t <= hi + 40 * 86400 }
        if pts.count >= 2 {
            let maxW: CGFloat = 104
            let baseX: CGFloat = plot.width - 48 - maxW - 6
            let maxCount = Double(max(1, data.maxMonthCount))
            var area = Path()
            var line = Path()
            var lastY: CGFloat = 0
            for (i, m) in pts.enumerated() {
                let y = plot.y(for: m.t, vp: vp)
                let ratio = Double(m.count) / maxCount
                let w = maxW * CGFloat(pow(max(0, ratio), 0.55))
                let pt = CGPoint(x: baseX + w, y: y)
                if i == 0 {
                    area.move(to: CGPoint(x: baseX, y: y))
                    area.addLine(to: pt)
                    line.move(to: pt)
                } else {
                    area.addLine(to: pt)
                    line.addLine(to: pt)
                }
                lastY = y
            }
            area.addLine(to: CGPoint(x: baseX, y: lastY))
            area.closeSubpath()
            let fillG = Gradient(colors: [Palette.cyan.opacity(0.34), Palette.violet.opacity(0.06)])
            ctx.fill(area, with: .linearGradient(fillG, startPoint: CGPoint(x: baseX, y: 0), endPoint: CGPoint(x: baseX + maxW, y: 0)))
            let lineG = Gradient(colors: [Palette.cyan.opacity(0.9), Palette.violet.opacity(0.9)])
            ctx.stroke(line, with: .linearGradient(lineG, startPoint: CGPoint(x: baseX, y: plot.top), endPoint: CGPoint(x: baseX, y: plot.bottom)),
                       style: StrokeStyle(lineWidth: 1.4, lineJoin: .round))
        }

        // Milestones (major milestones claim labels before trips do)
        let raw = data.eventsBetween(lo, hi).filter { $0.importance >= 3 }
        let ms = raw.sorted { a, b in
            let pa = a.category == .travel ? 1 : 0
            let pb = b.category == .travel ? 1 : 0
            if pa != pb { return pa < pb }
            return a.start < b.start
        }
        for e in ms {
            let y = plot.y(for: e.start, vp: vp)
            if y < plot.top - 16 || y > plot.bottom + 16 { continue }
            let ax = plot.axisX
            ctx.fill(Path(ellipseIn: CGRect(x: ax - 11, y: y - 11, width: 22, height: 22)), with: .color(e.category.color.opacity(0.22)))
            ctx.fill(Path(ellipseIn: CGRect(x: ax - 6, y: y - 6, width: 12, height: 12)), with: .color(e.category.color))
            ctx.fill(Path(ellipseIn: CGRect(x: ax - 2.5, y: y - 2.5, width: 5, height: 5)), with: .color(Color.white))

            let label = "\(yearText(e.start)) · \(e.title)"
            let fs: CGFloat = 12
            let tw = textWidth(label, size: fs)
            let w = min(tw + 22, plot.width - ax - 24 - 52)
            let r = CGRect(x: ax + 24, y: y - 12.5, width: max(40, w), height: 25)
            if space.claim(r) {
                var lp = Path()
                lp.move(to: CGPoint(x: ax + 6, y: y))
                lp.addLine(to: CGPoint(x: r.minX, y: y))
                ctx.stroke(lp, with: .color(e.category.color.opacity(0.75)), lineWidth: 1)
                let rp = Path(roundedRect: r, cornerRadius: 12.5)
                ctx.fill(rp, with: .color(Color(hex: 0x151A36).opacity(0.92)))
                ctx.stroke(rp, with: .color(e.category.color.opacity(0.55)), lineWidth: 0.8)
                drawText(&ctx, label, at: CGPoint(x: r.minX + 11, y: r.midY), anchor: .leading,
                         size: fs, weight: .semibold, color: Color.white.opacity(0.95))
                hits.add(r, .event(e.id))
            }
        }
    }

    // MARK: - L1 · Year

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
            tp.move(to: CGPoint(x: plot.axisX - 12, y: y))
            tp.addLine(to: CGPoint(x: plot.axisX - 2, y: y))
            ctx.stroke(tp, with: .color(Color.white.opacity(0.4)), lineWidth: 1)
            drawText(&ctx, "\(month) 月", at: CGPoint(x: plot.axisX - 18, y: y), anchor: .trailing,
                     size: 12, weight: .semibold, color: Color.white.opacity(0.82))

            let key = year * 12 + (month - 1)
            let count = data.monthCount[key] ?? 0
            if count > 0 {
                let mid = cursor + 15 * 86400
                let my = plot.y(for: mid, vp: vp)
                if my > plot.top - 24 && my < plot.bottom + 24 {
                    let r = 11 + min(12, CGFloat(Double(count).squareRoot()) * 1.7)
                    let cat = data.monthTopCategory[key] ?? .life
                    let rect = CGRect(x: plot.axisX - r, y: my - r, width: r * 2, height: r * 2)
                    ctx.fill(Path(ellipseIn: rect.insetBy(dx: -5, dy: -5)), with: .color(cat.color.opacity(0.16)))
                    let g = Gradient(colors: [cat.color, cat.color.opacity(0.5)])
                    ctx.fill(Path(ellipseIn: rect), with: .linearGradient(g, startPoint: CGPoint(x: rect.minX, y: rect.minY), endPoint: CGPoint(x: rect.maxX, y: rect.maxY)))
                    ctx.stroke(Path(ellipseIn: rect), with: .color(Color.white.opacity(0.4)), lineWidth: 1)
                    drawText(&ctx, "\(count)", at: CGPoint(x: rect.midX, y: rect.midY), anchor: .center, size: 12, weight: .bold, color: Color.white)
                    hits.add(rect, .cluster(time: mid, span: 31 * 86400))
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
            let w: CGFloat = min(184, plot.width - plot.axisX - 30 - 48)
            let r = CGRect(x: plot.axisX + 34, y: y - h / 2, width: w, height: h)
            if !space.claim(r) { continue }
            var lp = Path()
            lp.move(to: CGPoint(x: plot.axisX + 20, y: y))
            lp.addLine(to: CGPoint(x: r.minX, y: y))
            ctx.stroke(lp, with: .color(e.category.color.opacity(0.7)), lineWidth: 1)
            let rp = Path(roundedRect: r, cornerRadius: 11)
            ctx.fill(rp, with: .color(Color(hex: 0x161B36).opacity(0.93)))
            ctx.stroke(rp, with: .color(e.category.color.opacity(0.5)), lineWidth: 0.8)
            ctx.fill(Path(roundedRect: CGRect(x: r.minX + 5, y: r.minY + 7, width: 3, height: h - 14), cornerRadius: 1.5), with: .color(e.category.color))
            drawText(&ctx, e.title, at: CGPoint(x: r.minX + 15, y: r.minY + 13), anchor: .leading, size: 12.5, weight: .semibold, color: Color.white)
            let sub = "\(monthDayText(e.start)) · \(e.category.name)"
            drawText(&ctx, sub, at: CGPoint(x: r.minX + 15, y: r.minY + 28), anchor: .leading, size: 9.5, weight: .medium, color: Color.white.opacity(0.55))
            hits.add(r, .event(e.id))
        }
    }

    // MARK: - L2 · Month

    static func drawMonth(_ ctx: inout GraphicsContext, _ plot: PlotArea, _ vp: Viewport, _ data: TimelineData, _ hits: HitRegistry) {
        let lo = vp.centerT - vp.span * 0.6
        let hi = vp.centerT + vp.span * 0.6
        let space = LabelSpace()

        var dayT = startOfDay(lo)
        var guardN = 0
        while dayT <= hi && guardN < 80 {
            guardN += 1
            let y = plot.y(for: dayT, vp: vp)
            if y >= plot.top - 12 && y <= plot.bottom + 12 {
                var tp = Path()
                tp.move(to: CGPoint(x: plot.axisX - 10, y: y))
                tp.addLine(to: CGPoint(x: plot.axisX - 2, y: y))
                ctx.stroke(tp, with: .color(Color.white.opacity(0.32)), lineWidth: 1)
                drawText(&ctx, monthDayShort(dayT), at: CGPoint(x: plot.axisX - 15, y: y), anchor: .trailing, size: 10, weight: .medium, color: Color.white.opacity(0.62))
            }
            dayT += 86400
        }

        let evs = data.eventsBetween(lo, hi)
        var groups: [Double: [TimelineEvent]] = [:]
        for e in evs {
            groups[startOfDay(e.start), default: []].append(e)
        }
        for key in groups.keys.sorted() {
            let list = groups[key] ?? []
            let dayMid = key + 12 * 3600
            let dy = plot.y(for: dayMid, vp: vp)
            if dy < plot.top - 30 || dy > plot.bottom + 30 { continue }

            if list.count >= 5 {
                let r: CGFloat = 10 + min(8, CGFloat(Double(list.count).squareRoot()) * 1.2)
                let cat = dominantCategory(list)
                let rect = CGRect(x: plot.axisX - r, y: dy - r, width: r * 2, height: r * 2)
                ctx.fill(Path(ellipseIn: rect), with: .color(cat.color.opacity(0.9)))
                ctx.stroke(Path(ellipseIn: rect), with: .color(Color.white.opacity(0.4)), lineWidth: 1)
                drawText(&ctx, "\(list.count)", at: CGPoint(x: rect.midX, y: rect.midY), anchor: .center, size: 11, weight: .bold, color: Color.white)
                hits.add(rect, .cluster(time: dayMid, span: 24 * 3600))
            } else {
                for e in list {
                    let y = plot.y(for: e.start, vp: vp)
                    if y < plot.top - 6 || y > plot.bottom + 6 { continue }
                    let dot = CGRect(x: plot.axisX + 6, y: y - 3, width: 6, height: 6)
                    ctx.fill(Path(ellipseIn: dot), with: .color(e.category.color))
                }
            }

            for e in list where e.importance >= 3 {
                let y = plot.y(for: e.start, vp: vp)
                let label = e.title
                let fs: CGFloat = 11.5
                let w = min(textWidth(label, size: fs) + 20, plot.width - plot.axisX - 26 - 50)
                let r = CGRect(x: plot.axisX + 20, y: y - 11, width: max(40, w), height: 22)
                if space.claim(r) {
                    let rp = Path(roundedRect: r, cornerRadius: 11)
                    ctx.fill(rp, with: .color(Color(hex: 0x151A36).opacity(0.92)))
                    ctx.stroke(rp, with: .color(e.category.color.opacity(0.6)), lineWidth: 0.8)
                    drawText(&ctx, label, at: CGPoint(x: r.minX + 10, y: r.midY), anchor: .leading, size: fs, weight: .semibold, color: Color.white.opacity(0.95))
                    hits.add(r, .event(e.id))
                }
            }
        }
    }

    // MARK: - L3 · Week

    static func drawWeek(_ ctx: inout GraphicsContext, _ plot: PlotArea, _ vp: Viewport, _ data: TimelineData, _ hits: HitRegistry) {
        let lo = vp.centerT - vp.span * 0.6
        let hi = vp.centerT + vp.span * 0.6
        var dayT = startOfDay(lo)
        var guardN = 0
        while dayT <= hi && guardN < 14 {
            guardN += 1
            let cur = dayT
            dayT += 86400

            let yTop = plot.y(for: cur + 86400, vp: vp)
            let yBot = plot.y(for: cur, vp: vp)
            let topC = max(plot.top, yTop)
            let botC = min(plot.bottom, yBot)
            if botC - topC < 28 { continue }

            let header = "\(monthDayText(cur)) · \(DateText.weekday(cur + 12 * 3600))"
            drawText(&ctx, header, at: CGPoint(x: plot.axisX + 12, y: topC + 10), anchor: .leading, size: 11.5, weight: .bold, color: Color.white.opacity(0.9))
            var lineP = Path()
            lineP.move(to: CGPoint(x: plot.axisX, y: topC + 1))
            lineP.addLine(to: CGPoint(x: plot.width - 48, y: topC + 1))
            ctx.stroke(lineP, with: .color(Color.white.opacity(0.14)), lineWidth: 1)

            let midY = plot.y(for: cur + 12 * 3600, vp: vp)
            if midY > plot.top && midY < plot.bottom {
                ctx.fill(Path(ellipseIn: CGRect(x: plot.axisX - 4, y: midY - 4, width: 8, height: 8)), with: .color(Color.white.opacity(0.75)))
            }

            let list = data.eventsBetween(cur, cur + 86400 - 1).sorted { $0.start > $1.start }
            var rowY = topC + 19
            var drawn = 0
            let rowH: CGFloat = 24
            for e in list {
                if rowY + 22 > botC - 2 { break }
                if drawn >= 2 { break }
                let r = CGRect(x: plot.axisX + 12, y: rowY, width: plot.width - plot.axisX - 12 - 46, height: 22)
                drawEventRow(&ctx, r, e)
                hits.add(r, .event(e.id))
                rowY += rowH
                drawn += 1
            }
            if drawn < list.count {
                let more = "还有 \(list.count - drawn) 件"
                drawText(&ctx, more, at: CGPoint(x: plot.axisX + 16, y: rowY + 4), anchor: .leading, size: 9.5, weight: .medium, color: Palette.cyan.opacity(0.85))
            }
        }
    }

    static func drawEventRow(_ ctx: inout GraphicsContext, _ r: CGRect, _ e: TimelineEvent) {
        let rp = Path(roundedRect: r, cornerRadius: 8)
        ctx.fill(rp, with: .color(e.category.color.opacity(0.14)))
        ctx.stroke(rp, with: .color(e.category.color.opacity(0.34)), lineWidth: 0.7)

        let ts: CGFloat = min(18, max(12, r.height - 5))
        let tr = CGRect(x: r.minX + 3, y: r.midY - ts / 2, width: ts, height: ts)
        let g = Gradient(colors: [e.category.color, e.category.color.opacity(0.45)])
        ctx.fill(Path(roundedRect: tr, cornerRadius: 5.5), with: .linearGradient(g, startPoint: CGPoint(x: tr.minX, y: tr.minY), endPoint: CGPoint(x: tr.maxX, y: tr.maxY)))
        drawText(&ctx, e.category.emoji, at: CGPoint(x: tr.midX, y: tr.midY), anchor: .center, size: ts * 0.52, weight: .regular, color: Color.white)

        drawText(&ctx, e.title, at: CGPoint(x: tr.maxX + 6, y: r.midY), anchor: .leading, size: 11.5, weight: .semibold, color: Color.white.opacity(0.94))
        drawText(&ctx, DateText.hm(e.start), at: CGPoint(x: r.maxX - 7, y: r.midY), anchor: .trailing, size: 9, weight: .medium, color: Color.white.opacity(0.5))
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
                tp.addLine(to: CGPoint(x: plot.axisX - 2, y: y))
                ctx.stroke(tp, with: .color(Color.white.opacity(0.3)), lineWidth: 1)
                var gp = Path()
                gp.move(to: CGPoint(x: plot.axisX + 4, y: y))
                gp.addLine(to: CGPoint(x: plot.width - 46, y: y))
                ctx.stroke(gp, with: .color(Color.white.opacity(0.05)), lineWidth: 1)
                drawText(&ctx, DateText.hm(tickT), at: CGPoint(x: plot.axisX - 15, y: y), anchor: .trailing, size: 10, weight: .medium, color: Color.white.opacity(0.62))
            }
            tickT += step
        }

        let evs = data.eventsBetween(lo - 86400, hi + 86400).sorted { $0.start > $1.start }
        var cursor = plot.top - 6
        for e in evs {
            let ys = plot.y(for: e.start, vp: vp)
            let rawEnd = e.end ?? (e.start + 30 * 60)
            let ye = plot.y(for: rawEnd, vp: vp)
            if ys < plot.top - 10 { continue }
            var top = ye
            if top < cursor { top = cursor }
            if top > plot.bottom - 20 { break }
            var h = ys - top
            if h < 26 { h = 26 }
            if h > 160 { h = 160 }
            let x = plot.axisX + 18
            let w = plot.width - x - 46
            let r = CGRect(x: x, y: top, width: w, height: h)
            drawEventCard(&ctx, r, e, detailed: detailed)
            hits.add(r, .event(e.id))
            cursor = top + h + 4
        }
    }

    static func drawEventCard(_ ctx: inout GraphicsContext, _ r: CGRect, _ e: TimelineEvent, detailed: Bool) {
        let rp = Path(roundedRect: r, cornerRadius: 12)
        ctx.fill(rp, with: .color(e.category.color.opacity(0.17)))
        ctx.stroke(rp, with: .color(e.category.color.opacity(0.5)), lineWidth: 0.9)
        ctx.fill(Path(roundedRect: CGRect(x: r.minX, y: r.minY + 4, width: 3.5, height: max(2, r.height - 8)), cornerRadius: 1.75), with: .color(e.category.color))

        if r.height < 46 {
            drawText(&ctx, e.category.emoji, at: CGPoint(x: r.minX + 18, y: r.midY), anchor: .center, size: 12, weight: .regular, color: Color.white)
            drawText(&ctx, e.title, at: CGPoint(x: r.minX + 32, y: r.midY), anchor: .leading, size: 12.5, weight: .semibold, color: Color.white)
            drawText(&ctx, DateText.hm(e.start), at: CGPoint(x: r.maxX - 10, y: r.midY), anchor: .trailing, size: 10, weight: .medium, color: Color.white.opacity(0.55))
            return
        }

        let th = min(CGFloat(40), r.height - 10)
        let tr = CGRect(x: r.minX + 9, y: r.minY + 10, width: th, height: th)
        let g = Gradient(colors: [e.category.color, e.category.color.opacity(0.4)])
        ctx.fill(Path(roundedRect: tr, cornerRadius: 9), with: .linearGradient(g, startPoint: CGPoint(x: tr.minX, y: tr.minY), endPoint: CGPoint(x: tr.maxX, y: tr.maxY)))
        drawText(&ctx, e.category.emoji, at: CGPoint(x: tr.midX, y: tr.midY), anchor: .center, size: th * 0.46, weight: .regular, color: Color.white)

        if e.photoCount > 0 {
            let badge = "\(e.photoCount) 张"
            let bw = textWidth(badge, size: 8.5) + 8
            let br = CGRect(x: tr.maxX - bw + 4, y: tr.maxY - 13, width: bw, height: 13)
            ctx.fill(Path(roundedRect: br, cornerRadius: 6.5), with: .color(Color.black.opacity(0.55)))
            drawText(&ctx, badge, at: CGPoint(x: br.midX, y: br.midY), anchor: .center, size: 8.5, weight: .semibold, color: Color.white)
        }

        let tx = tr.maxX + 9
        drawText(&ctx, e.title, at: CGPoint(x: tx, y: r.minY + 16), anchor: .leading, size: 13.5, weight: .semibold, color: Color.white)

        var timeStr = "\(DateText.hm(e.start)) · \(e.category.name)"
        if let end = e.end {
            timeStr = "\(DateText.hm(e.start)) – \(DateText.hm(end)) · \(e.category.name)"
        }
        drawText(&ctx, timeStr, at: CGPoint(x: tx, y: r.minY + 33), anchor: .leading, size: 10, weight: .medium, color: Color.white.opacity(0.6))

        if detailed && r.height >= 72 {
            if let p = e.place {
                drawText(&ctx, "◦ \(p)", at: CGPoint(x: tx, y: r.minY + 50), anchor: .leading, size: 10.5, weight: .medium, color: Palette.cyan.opacity(0.9))
            }
            if r.height >= 96, let n = e.note {
                drawText(&ctx, n, at: CGPoint(x: tx, y: r.minY + 68), anchor: .leading, size: 10.5, weight: .regular, color: Color.white.opacity(0.62))
            }
        }
    }
}
