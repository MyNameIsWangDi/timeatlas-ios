import Foundation

struct SeededRNG {
    private var state: UInt64

    init(seed: UInt64) { self.state = seed }

    mutating func next() -> UInt64 {
        state = state &+ 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }

    mutating func double() -> Double { Double(next() >> 11) / 9007199254740992.0 }

    mutating func int(_ upper: Int) -> Int { Int(next() % UInt64(max(1, upper))) }

    mutating func chance(_ p: Double) -> Bool { double() < p }

    mutating func pick<T>(_ arr: [T]) -> T { arr[int(arr.count)] }
}

final class EventCollector {
    var events: [TimelineEvent] = []
    private var nextID = 1

    func add(_ title: String, _ start: Double, _ end: Double?, _ cat: EventCategory, _ imp: Int,
             place: String? = nil, note: String? = nil, photos: Int = 0) {
        let e = TimelineEvent(id: nextID, title: title, start: start, end: end, category: cat,
                              importance: imp, place: place, note: note, photoCount: photos)
        events.append(e)
        nextID += 1
    }
}

enum SeedData {

    static func ts(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ mi: Int = 0, _ s: Int = 0) -> Double {
        var dc = DateComponents()
        dc.year = y
        dc.month = m
        dc.day = d
        dc.hour = h
        dc.minute = mi
        dc.second = s
        if let date = TimelineCal.cal.date(from: dc) {
            return date.timeIntervalSince1970
        }
        return 0
    }

    static let birthT: Double = ts(1999, 6, 1, 8)
    static let nowT: Double = ts(2026, 12, 19, 21)

    static func generate() -> (events: [TimelineEvent], chapters: [LifeChapter]) {
        var rng = SeededRNG(seed: 20261219)
        let col = EventCollector()

        // 1. Milestones
        let milestones: [(String, Double, EventCategory, String, String)] = [
            ("出生", ts(1999, 6, 1, 8), .life, "老家", "人生的第一天。"),
            ("上小学", ts(2005, 9, 1, 8), .study, "镇中心小学", "背着新书包，走了 20 分钟的路。"),
            ("升入初中", ts(2011, 9, 1, 8), .study, "县第一中学", "开始住校。"),
            ("考上高中", ts(2014, 9, 1, 8), .study, "市第一中学", "第一次离开县城生活。"),
            ("高考结束", ts(2017, 6, 8, 17), .study, "市一中考点", "走出考场的那一刻，天很蓝。"),
            ("大学报到 · 武汉", ts(2017, 9, 3, 9), .study, "武汉", "第一次坐高铁，第一次看到长江。"),
            ("第一次做社团负责人", ts(2018, 3, 15, 19), .social, "学校活动中心", ""),
            ("第一次独自旅行", ts(2018, 10, 1, 8), .travel, "凤凰古城", ""),
            ("恋爱了", ts(2019, 5, 20, 20), .mood, "东湖栈道", "晚风很好。"),
            ("开始学编程", ts(2020, 2, 10, 21), .study, "家里", "第一行 Hello World。"),
            ("大学毕业", ts(2021, 6, 20, 10), .study, "武汉", ""),
            ("入职第一份工作", ts(2021, 7, 5, 9), .work, "杭州", "工牌是蓝色的。"),
            ("第一次跑完半马", ts(2022, 4, 9, 8), .sport, "杭州马拉松", "2 小时 08 分。"),
            ("搬进自己的小窝", ts(2023, 3, 18, 14), .life, "杭州 · 拱墅区", ""),
            ("带爸妈去北京", ts(2023, 10, 1, 8), .travel, "北京", "爸妈第一次坐飞机。"),
            ("搬来上海 · 新起点", ts(2024, 6, 14, 19, 30), .life, "上海", "新城市，新工作，新开始。"),
            ("升职 · 高级工程师", ts(2024, 11, 2, 15), .work, "上海", ""),
            ("求婚成功", ts(2025, 5, 3, 19), .mood, "外滩", "她说好。"),
            ("开始筹备婚礼", ts(2025, 9, 20, 10), .life, "上海", ""),
            ("结婚", ts(2026, 4, 12, 11), .mood, "上海", "人生大事。"),
            ("新房交付", ts(2026, 8, 8, 10), .life, "上海 · 浦东", "")
        ]
        for m in milestones {
            col.add(m.0, m.1, nil, m.2, 3, place: m.3, note: m.4.isEmpty ? nil : m.4)
        }

        // 2. Trips (span events)
        let trips: [(String, Int, Int, Int, Int, String)] = [
            ("凤凰古城", 2018, 10, 1, 3, "湖南 · 凤凰"),
            ("厦门 · 鼓浪屿", 2019, 5, 1, 3, "福建 · 厦门"),
            ("大理 · 洱海", 2019, 8, 10, 5, "云南 · 大理"),
            ("成都 · 街头小吃", 2020, 10, 2, 4, "四川 · 成都"),
            ("长沙 · 茶颜悦色", 2021, 5, 1, 3, "湖南 · 长沙"),
            ("喀纳斯 · 北疆", 2021, 10, 1, 5, "新疆 · 阿勒泰"),
            ("青岛 · 海边", 2022, 10, 1, 4, "山东 · 青岛"),
            ("哈尔滨 · 冰雪", 2023, 1, 20, 5, "黑龙江 · 哈尔滨"),
            ("北京 · 带爸妈", 2023, 10, 1, 6, "北京"),
            ("杭州 · 西湖", 2024, 5, 1, 3, "浙江 · 杭州"),
            ("京都 · 日本", 2024, 10, 2, 5, "日本 · 京都"),
            ("稻城亚丁 · 川西", 2025, 5, 1, 4, "四川 · 甘孜"),
            ("伊斯坦布尔 · 土耳其", 2025, 10, 1, 5, "土耳其 · 伊斯坦布尔"),
            ("三亚 · 海边度假", 2026, 5, 1, 3, "海南 · 三亚")
        ]
        for t in trips {
            let s = ts(t.1, t.2, t.3, 8)
            let e = s + Double(t.4) * 86400 - 4 * 3600
            col.add("旅行 · \(t.0)", s, e, .travel, 3, place: t.5, note: "\(t.4) 天 \(t.4 - 1) 晚", photos: t.4 * 9)
        }

        // 3. Handcrafted day: 2024-06-14 (Fri)
        col.add("晨跑 5 公里", ts(2024, 6, 14, 6, 30), ts(2024, 6, 14, 7, 30), .sport, 1, place: "世纪公园", note: "配速 5 分 42 秒，状态不错。")
        col.add("早餐 · 手冲咖啡", ts(2024, 6, 14, 7, 40), ts(2024, 6, 14, 8, 0), .life, 0)
        col.add("地铁通勤", ts(2024, 6, 14, 8, 10), ts(2024, 6, 14, 8, 40), .travel, 0)
        col.add("站会", ts(2024, 6, 14, 9, 30), ts(2024, 6, 14, 9, 45), .work, 0)
        col.add("产品评审会", ts(2024, 6, 14, 10, 0), ts(2024, 6, 14, 11, 30), .work, 2, place: "会议室 A", note: "过了一遍 2.0 方案，下周三前出终稿。")
        col.add("午饭 · 楼下小馆", ts(2024, 6, 14, 12, 0), ts(2024, 6, 14, 12, 40), .life, 0)
        col.add("需求对齐", ts(2024, 6, 14, 14, 30), ts(2024, 6, 14, 15, 30), .work, 1)
        col.add("城市日落 · 拍照", ts(2024, 6, 14, 18, 40), ts(2024, 6, 14, 19, 20), .create, 2, note: "晚霞烧了半边天。", photos: 5)
        col.add("和老友聚餐", ts(2024, 6, 14, 20, 0), ts(2024, 6, 14, 21, 30), .social, 2, place: "静安 · 小酒馆", photos: 2)
        col.add("睡前读书", ts(2024, 6, 14, 22, 30), ts(2024, 6, 14, 23, 10), .study, 0)

        // 3b. Events around that week
        col.add("项目启动会", ts(2024, 6, 10, 9, 0), ts(2024, 6, 10, 10, 0), .work, 1)
        col.add("读书笔记", ts(2024, 6, 10, 21, 0), ts(2024, 6, 10, 21, 40), .study, 0)
        col.add("看电影", ts(2024, 6, 11, 20, 0), ts(2024, 6, 11, 22, 0), .fun, 0)
        col.add("午饭 · 楼下小馆", ts(2024, 6, 12, 12, 0), ts(2024, 6, 12, 12, 40), .life, 0)
        col.add("夜跑 3 公里", ts(2024, 6, 12, 19, 0), ts(2024, 6, 12, 19, 45), .sport, 0)
        col.add("需求评审", ts(2024, 6, 13, 9, 0), ts(2024, 6, 13, 10, 0), .work, 0)
        col.add("和同事午饭", ts(2024, 6, 13, 12, 30), ts(2024, 6, 13, 13, 30), .social, 0)
        col.add("咖啡馆写代码", ts(2024, 6, 15, 14, 0), ts(2024, 6, 15, 17, 0), .create, 1, place: "安福路 · 咖啡馆", photos: 3)
        col.add("体检", ts(2024, 6, 16, 9, 0), ts(2024, 6, 16, 10, 30), .health, 2, place: "瑞金医院")
        col.add("家庭晚饭", ts(2024, 6, 16, 19, 30), ts(2024, 6, 16, 20, 30), .life, 0)

        // 4. Morning runs (2022 → now: Tue / Thu / Sat)
        var dayRun = ts(2022, 1, 4)
        while dayRun < nowT - 86400 {
            let wd = TimelineCal.cal.component(.weekday, from: Date(timeIntervalSince1970: dayRun))
            if (wd == 3 || wd == 5 || wd == 7) && rng.chance(0.82) {
                let s = dayRun + 6 * 3600 + 40 * 60
                let dist = rng.chance(0.3) ? "6 公里" : "5 公里"
                col.add("晨跑 \(dist)", s, s + 45 * 60, .sport, 1, place: "世纪公园")
            }
            dayRun += 86400
        }

        // 5. Work events (2021-07 → now, weekdays)
        let workTitles: [(String, Int)] = [
            ("产品评审会", 1), ("需求对齐", 0), ("代码评审", 0), ("项目周报", 0),
            ("版本发布", 2), ("项目复盘", 1), ("设计走查", 0), ("技术分享", 1),
            ("面试候选人", 0), ("客户沟通", 0), ("1:1 沟通", 0), ("排期会", 0)
        ]
        var dayWork = ts(2021, 7, 5)
        while dayWork < nowT - 86400 {
            let wd = TimelineCal.cal.component(.weekday, from: Date(timeIntervalSince1970: dayWork))
            let isWorkday = wd >= 2 && wd <= 6
            if isWorkday && rng.chance(0.40) {
                let pick = rng.pick(workTitles)
                let hour = rng.pick([10, 14, 16, 10, 14, 15])
                let s = dayWork + Double(hour) * 3600 + Double(rng.pick([0, 30])) * 60
                let dur = Double(rng.pick([60, 90])) * 60
                col.add(pick.0, s, s + dur, .work, pick.1)
            }
            dayWork += 86400
        }

        // 6. University life (2017-09 → 2021-06)
        let uniTitles: [(String, EventCategory, Int)] = [
            ("数据结构课", .study, 0), ("高数课", .study, 0), ("英语课", .study, 0),
            ("社团例会", .social, 0), ("图书馆自习", .study, 0), ("打篮球", .sport, 0),
            ("宿舍开黑", .fun, 0), ("实验室项目", .study, 1), ("选修课 · 电影赏析", .study, 0),
            ("通宵赶大作业", .study, 1), ("校园歌手大赛", .fun, 1), ("和室友夜聊", .social, 0)
        ]
        var dayUni = ts(2017, 9, 3)
        let uniEnd = ts(2021, 6, 21)
        while dayUni < uniEnd {
            let wd = TimelineCal.cal.component(.weekday, from: Date(timeIntervalSince1970: dayUni))
            let isWorkday = wd >= 2 && wd <= 6
            let p = isWorkday ? 0.28 : 0.10
            if rng.chance(p) {
                let pick = rng.pick(uniTitles)
                let hour = rng.pick([9, 10, 14, 16, 19, 20, 21])
                let s = dayUni + Double(hour) * 3600 + Double(rng.pick([0, 15, 30, 40])) * 60
                col.add(pick.0, s, s + 90 * 60, pick.1, pick.2)
            }
            dayUni += 86400
        }

        // 7. School days (2005-09 → 2017-06)
        let schoolTitles: [(String, Int)] = [
            ("月考", 2), ("期中考试", 2), ("期末考试", 2), ("晚自习", 0),
            ("数学竞赛", 1), ("操场打球", 0), ("英语听写", 0), ("出黑板报", 0), ("运动会", 1)
        ]
        var daySchool = ts(2005, 9, 1)
        let schoolEnd = ts(2017, 6, 12)
        while daySchool < schoolEnd {
            let wd = TimelineCal.cal.component(.weekday, from: Date(timeIntervalSince1970: daySchool))
            if wd >= 2 && wd <= 6 && rng.chance(0.075) {
                let pick = rng.pick(schoolTitles)
                let hour = rng.pick([8, 9, 10, 15, 19])
                let s = daySchool + Double(hour) * 3600 + 15 * 60
                col.add(pick.0, s, s + 60 * 60, .study, pick.1)
            }
            daySchool += 86400
        }

        // 8. Everyday life (whole life)
        let daily: [(String, EventCategory, Int, Int)] = [
            ("和朋友聚餐", .social, 19, 1),
            ("家庭晚饭", .life, 18, 0),
            ("看电影", .fun, 20, 0),
            ("读书笔记", .study, 22, 0),
            ("扫街拍照", .create, 16, 1),
            ("大扫除", .life, 10, 0),
            ("逛超市", .life, 19, 0),
            ("给爸妈打电话", .life, 20, 0),
            ("咖啡馆写代码", .create, 15, 1),
            ("理发", .life, 11, 0),
            ("感冒了", .health, 9, 1),
            ("失眠", .health, 2, 0),
            ("心情很好的一天", .mood, 12, 0),
            ("打游戏", .fun, 21, 0),
            ("学做菜", .life, 18, 0),
            ("周末爬山", .sport, 9, 1),
            ("去健身房", .sport, 19, 0),
            ("逛展 · 美术馆", .create, 14, 1),
            ("老朋友来电话", .social, 21, 0),
            ("加班到深夜", .work, 22, 1),
            ("写日记", .life, 23, 0),
            ("和喜欢的人散步", .mood, 20, 1),
            ("篮球局", .sport, 16, 0),
            ("做一顿大餐", .life, 12, 0),
            ("看球赛", .fun, 20, 0),
            ("拆快递", .life, 15, 0),
            ("冥想 10 分钟", .health, 7, 0),
            ("周末早午餐", .life, 11, 0),
            ("去花市", .life, 10, 0)
        ]
        var dayLife = TimelineCal.cal.startOfDay(for: Date(timeIntervalSince1970: birthT)).timeIntervalSince1970
        while dayLife < nowT - 86400 {
            if rng.chance(0.105) {
                let p = rng.pick(daily)
                let s = dayLife + Double(p.2) * 3600 + Double(rng.pick([0, 10, 20, 30, 45])) * 60
                col.add(p.0, s, s + 60 * 60, p.1, p.3)
            }
            dayLife += 86400
        }

        // 9. Photo moments
        let photoTitles = ["周末的猫", "晚霞", "朋友合影", "窗台的光", "街角", "咖啡馆一角", "雨后", "夜灯", "书桌", "一束花", "球场", "早餐", "落叶", "宿舍日常", "黄昏", "烟花", "初雪", "路上的云"]
        var dayPhoto = TimelineCal.cal.startOfDay(for: Date(timeIntervalSince1970: birthT)).timeIntervalSince1970
        while dayPhoto < nowT - 86400 {
            if rng.chance(0.055) {
                let title = "照片 · \(rng.pick(photoTitles))"
                let s = dayPhoto + Double(rng.pick([8, 12, 16, 17, 18, 19, 21])) * 3600 + Double(rng.pick([5, 15, 25, 40, 50])) * 60
                let cat: EventCategory = rng.chance(0.5) ? .create : .life
                col.add(title, s, nil, cat, 0, photos: 1 + rng.int(6))
            }
            dayPhoto += 86400
        }

        // 10. Birthdays
        for y in 2000...2025 {
            col.add("生日", ts(y, 6, 1, 19), nil, .life, 2)
        }

        let chapters: [LifeChapter] = [
            LifeChapter(id: 0, title: "童年 · 小镇", start: ts(1999, 6, 1), end: ts(2005, 9, 1), colorHex: 0xFFB84D),
            LifeChapter(id: 1, title: "小学", start: ts(2005, 9, 1), end: ts(2011, 7, 1), colorHex: 0x6FD3FF),
            LifeChapter(id: 2, title: "初中", start: ts(2011, 9, 1), end: ts(2014, 7, 1), colorHex: 0x9B8CFF),
            LifeChapter(id: 3, title: "高中", start: ts(2014, 9, 1), end: ts(2017, 6, 15), colorHex: 0xFF8FB1),
            LifeChapter(id: 4, title: "大学 · 武汉", start: ts(2017, 9, 1), end: ts(2021, 7, 1), colorHex: 0x5CE1E6),
            LifeChapter(id: 5, title: "第一份工作 · 杭州", start: ts(2021, 7, 5), end: ts(2024, 6, 10), colorHex: 0x7C9CFF),
            LifeChapter(id: 6, title: "新起点 · 上海", start: ts(2024, 6, 14), end: ts(2026, 12, 20), colorHex: 0xC08BFF)
        ]

        col.events.sort { $0.start < $1.start }
        return (col.events, chapters)
    }
}
