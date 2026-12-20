import Foundation
import CoreGraphics

struct Viewport {
    var centerT: Double
    var span: Double

    static let minSpan: Double = 3600          // 1 小时
    static let maxSpan: Double = 70 * 365.25 * 86400
}

enum LOD: Int, CaseIterable {
    case hour = 0, day, week, month, year, life

    /// 从大到小的展示顺序
    static let ordered: [LOD] = [.life, .year, .month, .week, .day, .hour]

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

    /// 各层之间的分界（秒）。时间画布在分界附近会做交叉淡入淡出。
    static let bLifeYear: Double = 5.2 * 365.25 * 86400
    static let bYearMonth: Double = 62 * 86400
    static let bMonthWeek: Double = 17 * 86400
    static let bWeekDay: Double = 3.6 * 86400
    static let bDayHour: Double = 8 * 3600

    static func forSpan(_ span: Double) -> LOD {
        if span > bLifeYear { return .life }
        if span > bYearMonth { return .year }
        if span > bMonthWeek { return .month }
        if span > bWeekDay { return .week }
        if span > bDayHour { return .day }
        return .hour
    }

    /// 给定缩放级别对应的典型跨度
    var typicalSpan: Double {
        switch self {
        case .life: return 30 * 365.25 * 86400
        case .year: return 366 * 86400
        case .month: return 30 * 86400
        case .week: return 7 * 86400
        case .day: return 24 * 3600
        case .hour: return 5 * 3600
        }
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
    let width: CGFloat
    let height: CGFloat
    /// 画布左右边界
    let left: CGFloat
    let right: CGFloat
    let top: CGFloat
    let bottom: CGFloat
    /// 底部横向缩略时间轴所在高度
    let minimapY: CGFloat

    init(width: CGFloat, height: CGFloat) {
        self.width = width
        self.height = height
        self.top = 96
        let dockTop = height - 118
        self.minimapY = dockTop - 22
        self.bottom = minimapY - 14
        self.left = 18
        self.right = width - 18
    }

    var plotW: CGFloat { max(1, right - left) }
    var midX: CGFloat { (left + right) / 2 }
    var plotH: CGFloat { max(1, bottom - top) }
    var midY: CGFloat { (top + bottom) / 2 }

    /// 时间从左往右：t 越大 x 越大
    func x(for t: Double, vp: Viewport) -> CGFloat {
        midX + CGFloat((t - vp.centerT) / vp.span) * plotW
    }

    func t(atX x: CGFloat, vp: Viewport) -> Double {
        vp.centerT + Double((x - midX) / plotW) * vp.span
    }

    /// 缩略轴用：从生日到现在的全量映射
    func mapX(for t: Double, birth: Double, now: Double) -> CGFloat {
        let total = max(1, now - birth)
        let f = min(max((t - birth) / total, 0), 1)
        return left + CGFloat(f) * plotW
    }
}

/// 带缓动的时间视口控制器：所有缩放/跳转都在 log(span) 与 centerT 上做指数趋近，
/// 让画布像地图一样平滑滑动、连续缩放（Canvas 本身不受 withAnimation 驱动）。
final class VPCtl: ObservableObject {
    @Published var vp: Viewport

    private var targetCenter: Double
    private var targetLogSpan: Double
    private var timer: Timer?
    private var lastTick: TimeInterval = 0
    private let tau: Double = 0.10

    init(_ vp: Viewport) {
        self.vp = vp
        self.targetCenter = vp.centerT
        self.targetLogSpan = log(vp.span)
    }

    deinit {
        timer?.invalidate()
    }

    /// 手势进行中：立即生效，停掉缓动
    func setDirect(center: Double, span: Double) {
        timer?.invalidate()
        timer = nil
        let s = min(max(span, Viewport.minSpan), Viewport.maxSpan)
        vp = Viewport(centerT: center, span: s)
        targetCenter = center
        targetLogSpan = log(s)
    }

    /// 手势开始时冻结当前动画
    func stop() {
        timer?.invalidate()
        timer = nil
        targetCenter = vp.centerT
        targetLogSpan = log(vp.span)
    }

    func animate(to target: Viewport) {
        animate(center: target.centerT, span: target.span)
    }

    func animate(center: Double? = nil, span: Double? = nil) {
        if let c = center { targetCenter = c }
        if let s = span {
            let clamped = min(max(s, Viewport.minSpan), Viewport.maxSpan)
            targetLogSpan = log(clamped)
        }
        ensureTimer()
    }

    private func ensureTimer() {
        guard timer == nil else { return }
        lastTick = ProcessInfo.processInfo.systemUptime
        let t = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        let now = ProcessInfo.processInfo.systemUptime
        let dt = min(0.05, max(0.001, now - lastTick))
        lastTick = now
        let k = 1.0 - exp(-dt / tau)
        let curLog = log(vp.span)
        let nc = vp.centerT + (targetCenter - vp.centerT) * k
        let nl = curLog + (targetLogSpan - curLog) * k

        let targetSpan = exp(targetLogSpan)
        let doneC = abs(targetCenter - nc) < 0.0004 * targetSpan
        let doneS = abs(targetLogSpan - nl) < 0.0012
        if doneC && doneS {
            vp = Viewport(centerT: targetCenter, span: targetSpan)
            timer?.invalidate()
            timer = nil
        } else {
            vp = Viewport(centerT: nc, span: exp(nl))
        }
    }
}