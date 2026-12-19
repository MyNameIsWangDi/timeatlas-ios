import Foundation

struct MonthPoint {
    let t: Double
    let count: Int
}

final class TimelineData {
    static let shared = TimelineData()

    let birthT: Double
    let nowT: Double
    var events: [TimelineEvent] = []
    let chapters: [LifeChapter]

    private(set) var monthCount: [Int: Int] = [:]
    private(set) var monthTopCategory: [Int: EventCategory] = [:]
    private(set) var monthlySeries: [MonthPoint] = []
    private(set) var maxMonthCount: Int = 1
    private(set) var minimapBins: [Double] = []

    private init() {
        let seed = SeedData.generate()
        self.chapters = seed.chapters
        self.events = seed.events
        self.birthT = SeedData.birthT
        self.nowT = SeedData.nowT

        var mc: [Int: Int] = [:]
        var mcat: [Int: [EventCategory: Int]] = [:]
        let cal = TimelineCal.cal
        for e in events {
            let key = TimelineData.monthKey(e.start)
            mc[key, default: 0] += 1
            mcat[key, default: [:]][e.category, default: 0] += 1
        }
        self.monthCount = mc
        var topCat: [Int: EventCategory] = [:]
        for (k, counts) in mcat {
            if let best = counts.max(by: { $0.value < $1.value }) {
                topCat[k] = best.key
            }
        }
        self.monthTopCategory = topCat

        // Monthly series from birth month to now month
        var series: [MonthPoint] = []
        let birthDate = Date(timeIntervalSince1970: birthT)
        let startComps = cal.dateComponents([.year, .month], from: birthDate)
        var cursor = cal.date(from: startComps)?.timeIntervalSince1970 ?? birthT
        var guardN = 0
        while cursor < nowT && guardN < 600 {
            guardN += 1
            let key = TimelineData.monthKey(cursor)
            series.append(MonthPoint(t: cursor, count: mc[key] ?? 0))
            let d = Date(timeIntervalSince1970: cursor)
            if let next = cal.date(byAdding: .month, value: 1, to: d) {
                cursor = next.timeIntervalSince1970
            } else {
                break
            }
        }
        self.monthlySeries = series
        self.maxMonthCount = max(1, series.map { $0.count }.max() ?? 1)

        // Minimap density bins
        let n = 220
        var bins = [Double](repeating: 0, count: n)
        let total = max(1, nowT - birthT)
        for e in events {
            let f = (e.start - birthT) / total
            let i = Int(f * Double(n))
            if i >= 0 && i < n { bins[i] += 1 }
        }
        let maxB = max(1.0, bins.max() ?? 1)
        self.minimapBins = bins.map { min(1.0, ($0 / maxB).squareRoot()) }
    }

    static func monthKey(_ t: Double) -> Int {
        let c = TimelineCal.cal.dateComponents([.year, .month], from: Date(timeIntervalSince1970: t))
        return (c.year ?? 0) * 12 + ((c.month ?? 1) - 1)
    }

    func eventsBetween(_ lo: Double, _ hi: Double) -> [TimelineEvent] {
        guard !events.isEmpty, lo <= hi else { return [] }
        var l = 0
        var r = events.count
        while l < r {
            let m = (l + r) / 2
            if events[m].start < lo { l = m + 1 } else { r = m }
        }
        var res: [TimelineEvent] = []
        var i = l
        while i < events.count && events[i].start <= hi {
            res.append(events[i])
            i += 1
        }
        return res
    }

    func addEvent(title: String, category: EventCategory = .life) {
        let id = (events.map { $0.id }.max() ?? 0) + 1
        let e = TimelineEvent(id: id, title: title, start: nowT, end: nil, category: category,
                              importance: 1, place: nil, note: nil, photoCount: 0)
        var l = 0
        var r = events.count
        while l < r {
            let m = (l + r) / 2
            if events[m].start <= e.start { l = m + 1 } else { r = m }
        }
        events.insert(e, at: l)
        let key = TimelineData.monthKey(e.start)
        monthCount[key, default: 0] += 1
        if monthTopCategory[key] == nil { monthTopCategory[key] = category }
        if let last = monthlySeries.last, TimelineData.monthKey(last.t) == key {
            let newCount = monthCount[key] ?? 0
            monthlySeries[monthlySeries.count - 1] = MonthPoint(t: last.t, count: newCount)
            maxMonthCount = max(maxMonthCount, newCount)
        }
    }
}
