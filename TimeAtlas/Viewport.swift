import Foundation
import CoreGraphics

struct Viewport {
    var centerT: Double
    var span: Double
}

enum LOD: Int, CaseIterable {
    case hour = 0, day, week, month, year, life

    var name: String {
        switch self {
        case .hour: return "时"
        case .day: return "日"
        case .week: return "周"
        case .month: return "月"
        case .year: return "年"
        case .life: return "一生"
        }
    }

    static func forSpan(_ span: Double) -> LOD {
        let h = 3600.0
        let d = 86400.0
        if span <= 8 * h { return .hour }
        if span <= 2.5 * d { return .day }
        if span <= 12 * d { return .week }
        if span <= 70 * d { return .month }
        if span <= 3.3 * 365.25 * d { return .year }
        return .life
    }
}

enum Preset: String, CaseIterable {
    case life, year, month, week, day, hour

    var lod: LOD {
        switch self {
        case .life: return .life
        case .year: return .year
        case .month: return .month
        case .week: return .week
        case .day: return .day
        case .hour: return .hour
        }
    }

    func viewport(data: TimelineData) -> Viewport {
        switch self {
        case .life:
            let total = data.nowT - data.birthT
            return Viewport(centerT: (data.birthT + data.nowT) / 2, span: total * 1.10)
        case .year:
            return Viewport(centerT: SeedData.ts(2024, 7, 2, 12), span: 366 * 86400)
        case .month:
            return Viewport(centerT: SeedData.ts(2024, 6, 16, 12), span: 30 * 86400)
        case .week:
            return Viewport(centerT: SeedData.ts(2024, 6, 13, 12), span: 7 * 86400)
        case .day:
            return Viewport(centerT: SeedData.ts(2024, 6, 14, 12), span: 24 * 3600)
        case .hour:
            return Viewport(centerT: SeedData.ts(2024, 6, 14, 10, 30), span: 5 * 3600)
        }
    }
}

struct PlotArea {
    let top: CGFloat
    let bottom: CGFloat
    let width: CGFloat
    let axisX: CGFloat

    init(width: CGFloat, height: CGFloat) {
        self.width = width
        self.top = 132
        self.bottom = max(220, height - 104)
        self.axisX = 74
    }

    var height: CGFloat { max(1, bottom - top) }
    var midY: CGFloat { (top + bottom) / 2 }

    func y(for t: Double, vp: Viewport) -> CGFloat {
        midY - CGFloat((t - vp.centerT) / vp.span) * height
    }

    func t(atY y: CGFloat, vp: Viewport) -> Double {
        vp.centerT + Double((midY - y) / height) * vp.span
    }
}
