import SwiftUI

enum TimelineCal {
    static let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? TimeZone(secondsFromGMT: 8 * 3600)!
        return c
    }()
}

enum EventCategory: String, Codable, CaseIterable {
    case life, work, study, sport, health, travel, social, fun, create, mood

    var name: String {
        switch self {
        case .life: return "生活"
        case .work: return "工作"
        case .study: return "学习"
        case .sport: return "运动"
        case .health: return "健康"
        case .travel: return "出行"
        case .social: return "社交"
        case .fun: return "娱乐"
        case .create: return "创作"
        case .mood: return "心情"
        }
    }

    var color: Color {
        switch self {
        case .life: return Color(hex: 0xFFB84D)
        case .work: return Color(hex: 0x4E9BFF)
        case .study: return Color(hex: 0xB388FF)
        case .sport: return Color(hex: 0x3DDC97)
        case .health: return Color(hex: 0x5FE0D0)
        case .travel: return Color(hex: 0x2ED3F7)
        case .social: return Color(hex: 0xFF7AB6)
        case .fun: return Color(hex: 0x7C7CFF)
        case .create: return Color(hex: 0xFF9F43)
        case .mood: return Color(hex: 0xFF5C7A)
        }
    }

    var emoji: String {
        switch self {
        case .life: return "🏠"
        case .work: return "💼"
        case .study: return "📚"
        case .sport: return "🏃"
        case .health: return "💚"
        case .travel: return "✈️"
        case .social: return "🥂"
        case .fun: return "🎮"
        case .create: return "📷"
        case .mood: return "✨"
        }
    }
}

/// 一条时间线事件。`start` / `end` 是 Unix 时间戳（秒）。
struct TimelineEvent: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var title: String
    var category: EventCategory
    var start: Double
    var end: Double? = nil
    /// 0 日常 · 1 小记 · 2 重要 · 3 里程碑
    var importance: Int = 0
    var place: String = ""
    var note: String = ""
    var photoCount: Int = 0
    var isSample: Bool = false

    var isSpan: Bool {
        if let e = end { return e > start }
        return false
    }

    var trimmedTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct UserProfile: Codable, Equatable {
    var name: String = ""
    var birth: Double = SeedData.birthT
    var onboarded: Bool = false
}

enum DateText {
    static let weekdays = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]
    static let shortWeekdays = ["日", "一", "二", "三", "四", "五", "六"]

    static func weekdayIndex(_ t: Double) -> Int {
        let wd = TimelineCal.cal.component(.weekday, from: Date(timeIntervalSince1970: t))
        return (wd - 1 + 7) % 7
    }

    static func weekday(_ t: Double) -> String {
        weekdays[weekdayIndex(t)]
    }

    static func weekdayShort(_ t: Double) -> String {
        shortWeekdays[weekdayIndex(t)]
    }

    static func hm(_ t: Double) -> String {
        let c = TimelineCal.cal.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: t))
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    static func date(_ t: Double) -> String {
        let c = TimelineCal.cal.dateComponents([.year, .month, .day], from: Date(timeIntervalSince1970: t))
        return "\(c.year ?? 0) 年 \(c.month ?? 1) 月 \(c.day ?? 1) 日"
    }

    static func age(at t: Double, birth: Double) -> Int {
        let c = TimelineCal.cal.dateComponents([.year], from: Date(timeIntervalSince1970: birth), to: Date(timeIntervalSince1970: t))
        return max(0, c.year ?? 0)
    }
}