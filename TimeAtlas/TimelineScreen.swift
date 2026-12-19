import SwiftUI

struct TimelineScreen: View {
    private let data = TimelineData.shared

    @State private var hits = HitRegistry()
    @State private var vp: Viewport
    @State private var selectedEvent: TimelineEvent?
    @State private var showQuickAdd = false
    @State private var draft = ""
    @State private var dataVersion = 0

    @State private var dragStartCenter: Double?
    @State private var pinchStartSpan: Double?
    @State private var pinchAnchorT: Double = 0
    @State private var pinchAnchorY: CGFloat = 0

    @State private var tourActive = false

    init() {
        let args = ProcessInfo.processInfo.arguments
        var preset: Preset = .life
        if let i = args.firstIndex(of: "-preset"), i + 1 < args.count, let p = Preset(rawValue: args[i + 1]) {
            preset = p
        }
        _vp = State(initialValue: preset.viewport(data: TimelineData.shared))
        _tourActive = State(initialValue: args.contains("-tour"))
    }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack(alignment: .top) {
                backgroundView
                canvasView(size: size)
                VStack(spacing: 0) {
                    headerView
                    Spacer(minLength: 0)
                    bottomBarView
                }
                if showQuickAdd {
                    quickAddOverlay
                }
                if let e = selectedEvent {
                    detailOverlay(e)
                }
            }
            .frame(width: size.width, height: size.height)
        }
        .background(Palette.bgBottom.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .task {
            await runTour()
        }
    }

    // MARK: - Canvas

    private func canvasView(size: CGSize) -> some View {
        Canvas { context, canvasSize in
            let _ = dataVersion
            TimelineRenderer.draw(&context, size: canvasSize, vp: vp, data: data, hits: hits)
        }
        .contentShape(Rectangle())
        .gesture(dragGesture(height: size.height))
        .simultaneousGesture(magnifyGesture(height: size.height))
        .onTapGesture(coordinateSpace: .local) { location in
            handleTap(location)
        }
    }

    private var backgroundView: some View {
        ZStack {
            LinearGradient(colors: [Palette.bgTop, Palette.bgMid, Palette.bgBottom], startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [Palette.violet.opacity(0.20), Color.clear], center: UnitPoint(x: 0.88, y: 0.20), startRadius: 0, endRadius: 420)
            RadialGradient(colors: [Palette.cyan.opacity(0.13), Color.clear], center: UnitPoint(x: 0.12, y: 0.78), startRadius: 0, endRadius: 380)
        }
        .ignoresSafeArea()
    }

    // MARK: - Header

    private var headerView: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(headerTitle)
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                    Text(subtitleText)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.5))
                }
                Spacer()
                Text("时间地图")
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(3)
                    .foregroundStyle(Palette.cyan.opacity(0.85))
                    .padding(.top, 8)
            }
            HStack(spacing: 4) {
                ForEach(Preset.allCases, id: \.rawValue) { p in
                    Button {
                        jump(to: p)
                    } label: {
                        Text(p.lod.name)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(isActive(p) ? Color(hex: 0x0B1020) : Color.white.opacity(0.72))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(isActive(p) ? Color.white.opacity(0.92) : Color.white.opacity(0.08)))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func isActive(_ p: Preset) -> Bool {
        LOD.forSpan(vp.span) == p.lod
    }

    private var headerTitle: String {
        let lod = LOD.forSpan(vp.span)
        let cal = TimelineCal.cal
        let d = Date(timeIntervalSince1970: vp.centerT)
        let y = cal.component(.year, from: d)
        let m = cal.component(.month, from: d)
        let day = cal.component(.day, from: d)
        switch lod {
        case .life:
            let years = Int(((data.nowT - data.birthT) / (365.25 * 86400)).rounded())
            return "一生 · \(years) 年"
        case .year:
            return "\(y) 年"
        case .month:
            return "\(y) 年 \(m) 月"
        case .week:
            let s = Date(timeIntervalSince1970: vp.centerT - vp.span / 2)
            let e = Date(timeIntervalSince1970: vp.centerT + vp.span / 2)
            let sm = cal.component(.month, from: s)
            let sd = cal.component(.day, from: s)
            let em = cal.component(.month, from: e)
            let ed = cal.component(.day, from: e)
            if sm == em { return "\(sm) 月 \(sd) 日 – \(ed) 日" }
            return "\(sm) 月 \(sd) 日 – \(em) 月 \(ed) 日"
        case .day:
            return "\(m) 月 \(day) 日 · \(DateText.weekday(vp.centerT))"
        case .hour:
            return "\(m) 月 \(day) 日 · \(DateText.hm(vp.centerT))"
        }
    }

    private var subtitleText: String {
        let lod = LOD.forSpan(vp.span)
        let lo = vp.centerT - vp.span / 2
        let hi = vp.centerT + vp.span / 2
        let count = data.eventsBetween(lo, hi).count
        switch lod {
        case .life:
            return "1999 – 2026 · 共 \(data.events.count) 件事"
        case .year:
            return "这一年 \(count) 件事 · 12 个月"
        case .month:
            return "这个月 \(count) 件事"
        case .week:
            return "这一周 \(count) 件事"
        case .day:
            return "这一天 \(count) 件事"
        case .hour:
            return "这几小时 \(count) 件事"
        }
    }

    // MARK: - Bottom bar

    private var bottomBarView: some View {
        HStack(alignment: .center, spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: "ruler")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Palette.cyan.opacity(0.9))
                Text(scaleText(vp.span))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.88))
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 8)
            .background(Capsule().fill(Color.white.opacity(0.08)))
            .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 0.8))

            Spacer()

            Button {
                showQuickAdd = true
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Color(hex: 0x05202B))
                    .frame(width: 42, height: 42)
                    .background(Circle().fill(Palette.cyan.opacity(0.92)))
            }
            .buttonStyle(.plain)

            Button {
                backToToday()
            } label: {
                Text("今天")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .frame(width: 42, height: 42)
                    .background(Circle().fill(Color.white.opacity(0.10)))
                    .overlay(Circle().stroke(Color.white.opacity(0.16), lineWidth: 0.8))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
    }

    private func scaleText(_ span: Double) -> String {
        let day = 86400.0
        if span >= 300 * day {
            let yrs = span / (365.25 * day)
            if yrs >= 10 { return "1 屏 ≈ \(Int(yrs.rounded())) 年" }
            return String(format: "1 屏 ≈ %.1f 年", yrs)
        }
        if span >= 28 * day {
            return "1 屏 ≈ \(Int((span / (30.44 * day)).rounded())) 个月"
        }
        if span >= 2 * day {
            return "1 屏 ≈ \(Int((span / day).rounded())) 天"
        }
        if span >= 3600 {
            let h = span / 3600
            if h >= 10 { return "1 屏 ≈ \(Int(h.rounded())) 小时" }
            return String(format: "1 屏 ≈ %.1f 小时", h)
        }
        return "1 屏 ≈ \(Int((span / 60).rounded())) 分钟"
    }

    // MARK: - Detail / Quick add

    private func detailOverlay(_ e: TimelineEvent) -> some View {
        VStack {
            Spacer()
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    HStack(spacing: 6) {
                        Text(e.category.emoji).font(.system(size: 13))
                        Text(e.category.name)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(e.category.color)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(e.category.color.opacity(0.18)))
                    Spacer()
                    Button {
                        selectedEvent = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white.opacity(0.7))
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(Color.white.opacity(0.1)))
                    }
                    .buttonStyle(.plain)
                }
                Text(e.title)
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Text(timeLine(e))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.65))
                if let p = e.place {
                    Text("◦ \(p)")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Palette.cyan.opacity(0.9))
                }
                if let n = e.note {
                    Text(n)
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.72))
                }
                if e.photoCount > 0 {
                    Text("📷 包含 \(e.photoCount) 张照片")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color(hex: 0x141A38).opacity(0.97)))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Color.white.opacity(0.12), lineWidth: 1))
            .padding(.horizontal, 14)
            .padding(.bottom, 10)
        }
    }

    private func timeLine(_ e: TimelineEvent) -> String {
        let cal = TimelineCal.cal
        let d = Date(timeIntervalSince1970: e.start)
        let y = cal.component(.year, from: d)
        let m = cal.component(.month, from: d)
        let day = cal.component(.day, from: d)
        let wd = DateText.weekday(e.start)
        if let end = e.end {
            return "\(y) 年 \(m) 月 \(day) 日 \(wd) · \(DateText.hm(e.start)) – \(DateText.hm(end))"
        }
        return "\(y) 年 \(m) 月 \(day) 日 \(wd) · \(DateText.hm(e.start))"
    }

    private var quickAddOverlay: some View {
        VStack {
            Spacer()
            VStack(alignment: .leading, spacing: 12) {
                Text("记录此刻")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                TextField("此刻在做什么？", text: $draft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.08)))
                HStack {
                    Spacer()
                    Button("取消") {
                        showQuickAdd = false
                        draft = ""
                    }
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white.opacity(0.6))
                    .buttonStyle(.plain)

                    Button("记录") {
                        submitDraft()
                    }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color(hex: 0x05202B))
                    .padding(.horizontal, 18)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(Palette.cyan.opacity(0.95)))
                    .buttonStyle(.plain)
                }
            }
            .padding(20)
            .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color(hex: 0x141A38).opacity(0.97)))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Color.white.opacity(0.12), lineWidth: 1))
            .padding(.horizontal, 14)
            .padding(.bottom, 10)
        }
    }

    private func submitDraft() {
        let t = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else {
            showQuickAdd = false
            return
        }
        data.addEvent(title: t, category: .life)
        dataVersion += 1
        draft = ""
        showQuickAdd = false
    }

    // MARK: - Gestures

    private func dragGesture(height: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { value in
                if dragStartCenter == nil { dragStartCenter = vp.centerT }
                guard let start = dragStartCenter else { return }
                let plot = PlotArea(width: 0, height: height)
                let delta = Double(value.translation.height) / Double(plot.height) * vp.span
                vp.centerT = clampedCenter(start - delta, span: vp.span)
            }
            .onEnded { value in
                guard let start = dragStartCenter else { return }
                let plot = PlotArea(width: 0, height: height)
                let predicted = Double(value.predictedEndTranslation.height) / Double(plot.height) * vp.span
                let target = clampedCenter(start - predicted * 0.96, span: vp.span)
                dragStartCenter = nil
                withAnimation(.easeOut(duration: 0.5)) {
                    vp.centerT = target
                }
            }
    }

    private func magnifyGesture(height: CGFloat) -> some Gesture {
        MagnifyGesture(minimumScaleDelta: 0.01)
            .onChanged { value in
                let plot = PlotArea(width: 0, height: height)
                if pinchStartSpan == nil {
                    pinchStartSpan = vp.span
                    pinchAnchorY = value.startLocation.y
                    pinchAnchorT = plot.t(atY: value.startLocation.y, vp: vp)
                }
                guard let s0 = pinchStartSpan else { return }
                let newSpan = min(max(s0 / Double(value.magnification), 2 * 3600), 60 * 365.25 * 86400)
                vp.span = newSpan
                vp.centerT = pinchAnchorT - Double((plot.midY - pinchAnchorY) / plot.height) * newSpan
            }
            .onEnded { _ in
                pinchStartSpan = nil
                vp.centerT = clampedCenter(vp.centerT, span: vp.span)
            }
    }

    private func clampedCenter(_ t: Double, span: Double) -> Double {
        let total = data.nowT - data.birthT
        if span >= total { return (data.birthT + data.nowT) / 2 }
        let lo = data.birthT + span * 0.32
        let hi = data.nowT - span * 0.32 + 15 * 86400
        return min(max(t, lo), hi)
    }

    private func handleTap(_ p: CGPoint) {
        guard let kind = hits.hit(p) else {
            if selectedEvent != nil { selectedEvent = nil }
            return
        }
        switch kind {
        case .event(let id):
            if let e = data.events.first(where: { $0.id == id }) {
                selectedEvent = e
            }
        case .cluster(let time, let span):
            selectedEvent = nil
            withAnimation(.spring(response: 0.55, dampingFraction: 0.86)) {
                vp = Viewport(centerT: time, span: span)
            }
        }
    }

    // MARK: - Actions

    private func jump(to p: Preset) {
        selectedEvent = nil
        withAnimation(.spring(response: 0.5, dampingFraction: 0.88)) {
            if p == .life {
                vp = p.viewport(data: data)
            } else {
                vp = Viewport(centerT: vp.centerT, span: spanFor(p))
            }
        }
    }

    private func spanFor(_ p: Preset) -> Double {
        switch p {
        case .hour: return 5 * 3600
        case .day: return 24 * 3600
        case .week: return 7 * 86400
        case .month: return 30 * 86400
        case .year: return 365.25 * 86400
        case .life: return (data.nowT - data.birthT) * 1.10
        }
    }

    private func backToToday() {
        selectedEvent = nil
        withAnimation(.spring(response: 0.55, dampingFraction: 0.88)) {
            let s = max(vp.span, 24 * 3600)
            vp = Viewport(centerT: data.nowT - s * 0.40, span: s)
        }
    }

    // MARK: - Tour (demo mode for simulator recording)

    @MainActor
    private func runTour() async {
        guard tourActive else { return }
        let stages: [(Preset, Double)] = [
            (.life, 2.0), (.year, 4.0), (.month, 4.0), (.week, 3.5),
            (.day, 4.0), (.hour, 4.0), (.life, 4.5)
        ]
        while !Task.isCancelled {
            for (p, wait) in stages {
                let target = p.viewport(data: data)
                withAnimation(.easeInOut(duration: min(2.6, wait - 0.4))) {
                    vp = target
                }
                try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            }
        }
    }
}
