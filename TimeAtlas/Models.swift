import SwiftUI

enum TimelineCal {
    static let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? TimeZone(secondsFromGMT: 8 * 3600)!
        return c
    }()
}

enum EventCategory: String, CaseIterable {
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

struct TimelineEvent: Identifiable {
    let id: Int
    let title: String
    let start: Double
    let end: Double?
    let category: EventCategory
    let importance: Int
    let place: String?
    let note: String?
    let photoCount: Int

    var isSpan: Bool { end != nil }
}

struct LifeChapter: Identifiable {
    let id: Int
    let title: String
    let start: Double
    let end: Double
    let colorHex: UInt32

    var color: Color { Color(hex: colorHex) }
}

enum DateText {
    static let weekdays = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]

    static func weekday(_ t: Double) -> String {
        let wd = TimelineCal.cal.component(.weekday, from: Date(timeIntervalSince1970: t))
        let idx = (wd - 1 + 7) % 7
        return weekdays[idx]
    }

    static func hm(_ t: Double) -> String {
        let c = TimelineCal.cal.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: t))
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
}
