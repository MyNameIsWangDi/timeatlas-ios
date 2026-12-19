import Foundation
import SwiftUI

struct MonthPoint {
    let t: Double
    let count: Int
}

struct YearStat {
    let count: Int
    let topCategory: EventCategory
    let milestone: TimelineEvent?
}

private struct AtlasSnapshot: Codable {
    var profile: UserProfile
    var events: [TimelineEvent]
}

/// 全局数据仓库：事件、档案、本地持久化（Documents/timeatlas-data.json）。
final class TimelineData: ObservableObject {
    static let shared = TimelineData()

    @Published var profile: UserProfile {
        didSet { save() }
    }
    @Published private(set) var events: [TimelineEvent] = []

    /// 应用启动时刻（作为时间线上的「现在」）。
    let nowT: Double

    // 派生索引（reindex 时重建）
    private(set) var monthCount: [Int: Int] = [:]
    private(set) var monthTopCategory: [Int: EventCategory] = [:]
    private(set) var monthCategoryCounts: [Int: [EventCategory: Int]] = [:]
    private(set) var monthlySeries: [MonthPoint] = []
    private(set) var maxMonthCount: Int = 1
    private(set) var minimapBins: [Double] = []
    private(set) var yearStats: [Int: YearStat] = [:]

    private let storeURL: URL

    var birthT: Double { profile.birth }

    var sampleCount: Int { events.filter { $0.isSample }.count }

    private init() {
        self.nowT = max(SeedData.nowT, Date().timeIntervalSince1970)
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        self.storeURL = dir.appendingPathComponent("timeatlas-data.json")

        if let raw = try? Data(contentsOf: storeURL),
           let snap = try? JSONDecoder().decode(AtlasSnapshot.self, from: raw) {
            self.profile = snap.profile
            self.events = snap.events.sorted { $0.start < $1.start }
        } else {
            self.profile = UserProfile()
            self.events = []
        }
        reindex()
    }

    // MARK: - Persistence

    private func save() {
        let snap = AtlasSnapshot(profile: profile, events: events)
        if let data = try? JSONEncoder().encode(snap) {
            try? data.write(to: storeURL, options: .atomic)
        }
    }

    // MARK: - CRUD

    func add(_ e: TimelineEvent) {
        guard !e.trimmedTitle.isEmpty else { return }
        events.append(e)
        events.sort { $0.start < $1.start }
        reindex()
        save()
    }

    func update(_ e: TimelineEvent) {
        guard let i = events.firstIndex(where: { $0.id == e.id }) else {
            add(e)
            return
        }
        guard !e.trimmedTitle.isEmpty else { return }
        events[i] = e
        events.sort { $0.start < $1.start }
        reindex()
        save()
    }

    func delete(id: UUID) {
        events.removeAll { $0.id == id }
        reindex()
        save()
    }

    // MARK: - Sample data

    func loadSampleData() {
        let sample = SeedData.generate()
        let mine = events.filter { !$0.isSample }
        events = (sample + mine).sorted { $0.start < $1.start }
        reindex()
        save()
    }

    func clearSampleData() {
        events.removeAll { $0.isSample }
        reindex()
        save()
    }

    // MARK: - Onboarding / automation

    func completeOnboarding(name: String, birth: Date, useSample: Bool) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        profile.name = n
        if useSample {
            // 示例人生从 1999-06-01 开始，统一用示例生日，才能看到完整的 27 年。
            profile.birth = SeedData.birthT
            loadSampleData()
        } else {
            profile.birth = birth.timeIntervalSince1970
        }
        profile.onboarded = true
    }

    /// CI 截图 / 录屏时通过启动参数调用：跳过引导、确保有示例数据。
    func prepareForAutomation() {
        if !profile.onboarded {
            profile.name = ""
            profile.birth = SeedData.birthT
            profile.onboarded = true
        }
        if sampleCount == 0 {
            loadSampleData()
        }
    }

    // MARK: - Derived index

    static func monthKey(_ t: Double) -> Int {
        let c = TimelineCal.cal.dateComponents([.year, .month], from: Date(timeIntervalSince1970: t))
        return (c.year ?? 0) * 12 + ((c.month ?? 1) - 1)
    }

    static func dominant(_ list: [TimelineEvent]) -> EventCategory {
        var counts: [EventCategory: Int] = [:]
        for e in list { counts[e.category, default: 0] += 1 }
        return counts.max(by: { $0.value < $1.value })?.key ?? .life
    }

    private func reindex() {
        let cal = TimelineCal.cal
        var mc: [Int: Int] = [:]
        var mcat: [Int: [EventCategory: Int]] = [:]
        var byYear: [Int: [TimelineEvent]] = [:]
        for e in events {
            let key = TimelineData.monthKey(e.start)
            mc[key, default: 0] += 1
            mcat[key, default: [:]][e.category, default: 0] += 1
            let y = cal.component(.year, from: Date(timeIntervalSince1970: e.start))
            byYear[y, default: []].append(e)
        }
        monthCount = mc
        monthCategoryCounts = mcat
        var topCat: [Int: EventCategory] = [:]
        for (k, counts) in mcat {
            if let best = counts.max(by: { $0.value < $1.value }) { topCat[k] = best.key }
        }
        monthTopCategory = topCat

        var stats: [Int: YearStat] = [:]
        for (y, list) in byYear {
            let cat = TimelineData.dominant(list)
            let ms = list.filter { $0.importance >= 3 }.sorted { $0.start < $1.start }.first
            stats[y] = YearStat(count: list.count, topCategory: cat, milestone: ms)
        }
        yearStats = stats

        // Monthly series from birth month to now month
        var series: [MonthPoint] = []
        let startComps = cal.dateComponents([.year, .month], from: Date(timeIntervalSince1970: birthT))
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
        monthlySeries = series
        maxMonthCount = max(1, series.map { $0.count }.max() ?? 1)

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
        minimapBins = bins.map { min(1.0, ($0 / maxB).squareRoot()) }
    }

    // MARK: - Query

    /// 返回与 [lo, hi] 有交集的事件（含跨入窗口的时段事件），按 start 升序。
    func eventsBetween(_ lo: Double, _ hi: Double) -> [TimelineEvent] {
        guard !events.isEmpty, lo <= hi else { return [] }
        var l = 0
        var r = events.count
        while l < r {
            let m = (l + r) / 2
            if events[m].start < lo { l = m + 1 } else { r = m }
        }
        var res: [TimelineEvent] = []
        var j = l - 1
        let backWindow = lo - 60 * 86400
        while j >= 0 && events[j].start >= backWindow {
            if let e = events[j].end, e >= lo { res.append(events[j]) }
            j -= 1
        }
        var i = l
        while i < events.count && events[i].start <= hi {
            res.append(events[i])
            i += 1
        }
        res.sort { $0.start < $1.start }
        return res
    }

    func countBetween(_ lo: Double, _ hi: Double) -> Int {
        guard !events.isEmpty, lo <= hi else { return 0 }
        var l = 0
        var r = events.count
        while l < r {
            let m = (l + r) / 2
            if events[m].start < lo { l = m + 1 } else { r = m }
        }
        var count = 0
        var j = l - 1
        let backWindow = lo - 60 * 86400
        while j >= 0 && events[j].start >= backWindow {
            if let e = events[j].end, e >= lo { count += 1 }
            j -= 1
        }
        var i = l
        while i < events.count && events[i].start <= hi {
            count += 1
            i += 1
        }
        return count
    }
}