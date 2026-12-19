import SwiftUI
import UIKit

struct TimelineScreen: View {
    @ObservedObject private var store = TimelineData.shared
    @StateObject private var cam: VPCtl

    @State private var hits = HitRegistry()
    @State private var selected: TimelineEvent? = nil
    @State private var showSearch = false
    @State private var showMenu = false
    @State private var searchPrefill = ""
    @State private var editorSeed: EditorSeed? = nil
    @State private var deleteConfirm = false

    @State private var dragStartCenter: Double? = nil
    @State private var pinchStartSpan: Double? = nil
    @State private var pinchAnchorT: Double = 0
    @State private var pinchAnchorY: CGFloat = 0

    @State private var tourActive = false

    init() {
        let args = ProcessInfo.processInfo.arguments
        var preset: Preset = .life
        if let i = args.firstIndex(of: "-preset"), i + 1 < args.count, let p = Preset(rawValue: args[i + 1]) {
            preset = p
        }
        _cam = StateObject(wrappedValue: VPCtl(preset.viewport(data: TimelineData.shared)))
        _tourActive = State(initialValue: args.contains("-tour"))
    }

    // MARK: - Derived

    private var activeLOD: LOD {
        LOD.forSpan(cam.vp.span)
    }

    private var visibleCount: Int {
        store.countBetween(cam.vp.centerT - cam.vp.span / 2, cam.vp.centerT + cam.vp.span / 2)
    }

    private var currentSelected: TimelineEvent? {
        guard let id = selected?.id else { return nil }
        return store.events.first(where: { $0.id == id })
    }

    private var onboardingBinding: Binding<Bool> {
        Binding(get: { !store.profile.onboarded }, set: { _ in })
    }

    // MARK: - Body

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack(alignment: .top) {
                backgroundView
                canvasView(size: size)
                if visibleCount == 0 {
                    emptyHint
                }
                VStack(spacing: 0) {
                    headerView
                    Spacer(minLength: 0)
                    if let e = currentSelected {
                        detailCard(e)
                    } else {
                        bottomDock
                    }
                }
            }
            .frame(width: size.width, height: size.height)
        }
        .background(Palette.bgBottom.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .fullScreenCover(isPresented: onboardingBinding) {
            OnboardingView()
        }
        .sheet(isPresented: $showSearch) {
            SearchView(prefill: searchPrefill) { ev in
                jumpToEvent(ev)
            }
        }
        .sheet(isPresented: $showMenu) {
            MenuView()
        }
        .sheet(item: $editorSeed, onDismiss: syncSelection) { seed in
            EventEditorView(seed: seed)
        }
        .onChange(of: activeLOD) { _, _ in
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        .onChange(of: store.profile.onboarded) { _, done in
            if done {
                selected = nil
                cam.animate(to: Preset.life.viewport(data: store))
            }
        }
        .task {
            await automate()
        }
    }

    // MARK: - Canvas

    private func canvasView(size: CGSize) -> some View {
        Canvas { context, canvasSize in
            TimelineRenderer.draw(&context, size: canvasSize, vp: cam.vp, data: store, hits: hits)
        }
        .contentShape(Rectangle())
        .gesture(dragGesture(size: size))
        .simultaneousGesture(magnifyGesture(size: size))
        .onTapGesture(count: 2, coordinateSpace: .local) { location in
            handleDoubleTap(location, size: size)
        }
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

    private var emptyHint: some View {
        VStack(spacing: 10) {
            Image(systemName: store.events.isEmpty ? "sparkles" : "clock")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(Palette.cyan.opacity(0.65))
            Text(store.events.isEmpty ? "你的时间地图还是空的" : "这段时间还没有记录")
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.85))
            Text(store.events.isEmpty ? "点右下角 + ，记下人生的第一件事" : "点右下角 + 记一笔，或双指缩放看看别的时间")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.45))
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 36)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
    }

    // MARK: - Header

    private var headerView: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text(headerTitle)
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.62)
                Text(headerSubtitle)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.52))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            Spacer(minLength: 6)
            HStack(spacing: 8) {
                iconButton("magnifyingglass") {
                    searchPrefill = ""
                    showSearch = true
                }
                iconButton("slider.horizontal.3") {
                    showMenu = true
                }
            }
            .padding(.top, 2)
        }
        .padding(.horizontal, 20)
        .padding(.top, 4)
    }

    private func iconButton(_ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white.opacity(0.9))
                .frame(width: 38, height: 38)
                .background(Circle().fill(Color.white.opacity(0.08)))
                .overlay(Circle().stroke(Color.white.opacity(0.14), lineWidth: 0.8))
        }
        .buttonStyle(.plain)
    }

    private var headerTitle: String {
        let cal = TimelineCal.cal
        let d = Date(timeIntervalSince1970: cam.vp.centerT)
        let y = cal.component(.year, from: d)
        let m = cal.component(.month, from: d)
        let day = cal.component(.day, from: d)
        switch activeLOD {
        case .life:
            return "一生"
        case .year:
            return "\(y) 年"
        case .month:
            return "\(y) 年 \(m) 月"
        case .week:
            let s = Date(timeIntervalSince1970: cam.vp.centerT - cam.vp.span / 2)
            let e = Date(timeIntervalSince1970: cam.vp.centerT + cam.vp.span / 2)
            let sm = cal.component(.month, from: s)
            let sd = cal.component(.day, from: s)
            let em = cal.component(.month, from: e)
            let ed = cal.component(.day, from: e)
            if sm == em { return "\(sm) 月 \(sd) 日 – \(ed) 日" }
            return "\(sm) 月 \(sd) 日 – \(em) 月 \(ed) 日"
        case .day:
            return "\(m) 月 \(day) 日 · \(DateText.weekday(cam.vp.centerT))"
        case .hour:
            let d2 = Date(timeIntervalSince1970: cam.vp.centerT)
            let y2 = cal.component(.year, from: d2)
            let m2 = cal.component(.month, from: d2)
            let day2 = cal.component(.day, from: d2)
            return "\(m2) 月 \(day2) 日 · \(DateText.hm(cam.vp.centerT))"
        }
    }

    private var headerSubtitle: String {
        let cal = TimelineCal.cal
        let d = Date(timeIntervalSince1970: cam.vp.centerT)
        let y = cal.component(.year, from: d)
        let birthYear = cal.component(.year, from: Date(timeIntervalSince1970: store.birthT))
        let nowYear = cal.component(.year, from: Date(timeIntervalSince1970: store.nowT))
        let age = DateText.age(at: cam.vp.centerT, birth: store.birthT)
        switch activeLOD {
        case .life:
            return "\(birthYear) – \(nowYear) · \(age) 岁 · 共 \(store.events.count) 件事"
        case .year:
            return "\(age) 岁 · 这一年 \(visibleCount) 件事 · 12 个月"
        case .month:
            return "\(age) 岁 · 这个月 \(visibleCount) 件事"
        case .week:
            return "\(age) 岁 · 这一周 \(visibleCount) 件事"
        case .day:
            return "\(y) 年 · \(age) 岁 · 这一天 \(visibleCount) 件事"
        case .hour:
            return "\(y) 年 · 这几小时 \(visibleCount) 件事"
        }
    }

    // MARK: - Bottom dock

    private var bottomDock: some View {
        VStack(spacing: 8) {
            HStack(spacing: 2) {
                ForEach(LOD.ordered, id: \.rawValue) { lod in
                    Button {
                        jump(to: lod)
                    } label: {
                        Text(lod.name)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(isActive(lod) ? Color(hex: 0x0B1020) : Color.white.opacity(0.68))
                            .frame(maxWidth: .infinity)
                            .frame(height: 30)
                            .background(Capsule().fill(isActive(lod) ? Color.white.opacity(0.92) : Color.clear))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(Capsule().fill(Color(hex: 0x10152F).opacity(0.84)))
            .overlay(Capsule().stroke(Color.white.opacity(0.10), lineWidth: 0.8))

            HStack(spacing: 8) {
                scalePill
                Spacer(minLength: 0)
                roundButton("minus") { zoomStep(-1) }
                roundButton("plus") { zoomStep(1) }
                todayButton
                fabButton
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 4)
    }

    private var scalePill: some View {
        HStack(spacing: 6) {
            Image(systemName: "ruler")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(Palette.cyan.opacity(0.9))
            Text(scaleText(cam.vp.span))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.85))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 11)
        .frame(height: 36)
        .background(Capsule().fill(Color.white.opacity(0.07)))
        .overlay(Capsule().stroke(Color.white.opacity(0.10), lineWidth: 0.8))
    }

    private func roundButton(_ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white.opacity(0.9))
                .frame(width: 36, height: 36)
                .background(Circle().fill(Color.white.opacity(0.08)))
                .overlay(Circle().stroke(Color.white.opacity(0.14), lineWidth: 0.8))
        }
        .buttonStyle(.plain)
    }

    private var todayButton: some View {
        Button {
            goToday()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "location.fill")
                    .font(.system(size: 10, weight: .bold))
                Text("今天")
                    .font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(.white.opacity(0.92))
            .padding(.horizontal, 11)
            .frame(height: 36)
            .background(Capsule().fill(Color.white.opacity(0.10)))
            .overlay(Capsule().stroke(Color.white.opacity(0.16), lineWidth: 0.8))
        }
        .buttonStyle(.plain)
    }

    private var fabButton: some View {
        Button {
            openNewEditor(at: nil)
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 19, weight: .bold))
                .foregroundStyle(Color(hex: 0x05202B))
                .frame(width: 44, height: 44)
                .background(Circle().fill(Palette.cyan.opacity(0.95)))
                .shadow(color: Palette.cyan.opacity(0.35), radius: 10, x: 0, y: 4)
        }
        .buttonStyle(.plain)
    }

    private func isActive(_ lod: LOD) -> Bool {
        activeLOD == lod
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

    // MARK: - Detail card

    private func detailCard(_ e: TimelineEvent) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Text(e.category.emoji).font(.system(size: 12))
                    Text(e.category.name)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(e.category.color)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(e.category.color.opacity(0.18)))

                if e.importance >= 3 {
                    Text("里程碑")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color(hex: 0x05202B))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Palette.cyan.opacity(0.9)))
                } else if e.importance == 2 {
                    Text("重要")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white.opacity(0.9))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.white.opacity(0.14)))
                }
                if e.isSample {
                    Text("示例")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.5))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.white.opacity(0.08)))
                }
                Spacer(minLength: 0)
                Button {
                    selected = nil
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
                .font(.system(size: 21, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .lineLimit(2)

            Text(timeLine(e))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.65))

            if !e.place.isEmpty {
                HStack(spacing: 5) {
                    Image(systemName: "mappin.and.ellipse")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Palette.cyan.opacity(0.9))
                    Text(e.place)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Palette.cyan.opacity(0.92))
                }
            }
            if !e.note.isEmpty {
                Text(e.note)
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.74))
                    .lineLimit(4)
            }
            if e.photoCount > 0 {
                Text("📷 包含 \(e.photoCount) 张照片")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.58))
            }

            HStack(spacing: 10) {
                Button {
                    openEdit(e)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "pencil").font(.system(size: 12, weight: .bold))
                        Text("编辑").font(.system(size: 13.5, weight: .semibold))
                    }
                    .foregroundStyle(.white.opacity(0.92))
                    .frame(maxWidth: .infinity)
                    .frame(height: 40)
                    .background(Capsule().fill(Color.white.opacity(0.10)))
                    .overlay(Capsule().stroke(Color.white.opacity(0.14), lineWidth: 0.8))
                }
                .buttonStyle(.plain)

                Button {
                    deleteConfirm = true
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "trash").font(.system(size: 12, weight: .bold))
                        Text("删除").font(.system(size: 13.5, weight: .semibold))
                    }
                    .foregroundStyle(Color(hex: 0xFF7B8E))
                    .frame(width: 96)
                    .frame(height: 40)
                    .background(Capsule().fill(Color(hex: 0xFF5C7A).opacity(0.14)))
                    .overlay(Capsule().stroke(Color(hex: 0xFF5C7A).opacity(0.3), lineWidth: 0.8))
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 2)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color(hex: 0x141A38).opacity(0.97)))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Color.white.opacity(0.12), lineWidth: 1))
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
        .confirmationDialog("删除「\(e.title)」？", isPresented: $deleteConfirm, titleVisibility: .visible) {
            Button("删除", role: .destructive) {
                store.delete(id: e.id)
                selected = nil
            }
            Button("取消", role: .cancel) {}
        }
    }

    private func timeLine(_ e: TimelineEvent) -> String {
        let base = DateText.date(e.start) + " \(DateText.weekday(e.start)) · \(DateText.hm(e.start))"
        if let end = e.end, end > e.start {
            let dur = end - e.start
            if dur >= 86400 {
                return base + " 起 · 持续 \(max(1, Int((dur / 86400).rounded()))) 天"
            }
            return base + " – \(DateText.hm(end))"
        }
        return base
    }

    // MARK: - Gestures

    private func dragGesture(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                // 右侧缩略时间轴：拖动即跳转
                if value.startLocation.x > size.width - 52 {
                    let plot = PlotArea(width: size.width, height: size.height)
                    let f = max(0.0, min(1.0, Double((value.location.y - plot.top) / plot.height)))
                    let total = store.nowT - store.birthT
                    let t = store.nowT - f * total
                    let sp = cam.vp.span
                    cam.setDirect(center: clampCenter(t, span: sp), span: sp)
                    return
                }
                let plot = PlotArea(width: size.width, height: size.height)
                if dragStartCenter == nil {
                    cam.stop()
                    dragStartCenter = cam.vp.centerT
                }
                guard let start = dragStartCenter else { return }
                let delta = Double(value.translation.height) / Double(plot.height) * cam.vp.span
                cam.setDirect(center: clampCenter(start - delta, span: cam.vp.span), span: cam.vp.span)
            }
            .onEnded { value in
                if value.startLocation.x > size.width - 52 { return }
                guard let start = dragStartCenter else { return }
                dragStartCenter = nil
                let plot = PlotArea(width: size.width, height: size.height)
                let predicted = Double(value.predictedEndTranslation.height) / Double(plot.height) * cam.vp.span
                let target = clampCenter(start - predicted, span: cam.vp.span)
                cam.animate(center: target)
            }
    }

    private func magnifyGesture(size: CGSize) -> some Gesture {
        MagnifyGesture(minimumScaleDelta: 0.01)
            .onChanged { value in
                let plot = PlotArea(width: size.width, height: size.height)
                if pinchStartSpan == nil {
                    cam.stop()
                    pinchStartSpan = cam.vp.span
                    pinchAnchorY = value.startLocation.y
                    pinchAnchorT = plot.t(atY: value.startLocation.y, vp: cam.vp)
                }
                guard let s0 = pinchStartSpan else { return }
                let newSpan = min(max(s0 / Double(value.magnification), Viewport.minSpan), Viewport.maxSpan)
                let c = pinchAnchorT - Double((plot.midY - pinchAnchorY) / plot.height) * newSpan
                cam.setDirect(center: c, span: newSpan)
            }
            .onEnded { _ in
                pinchStartSpan = nil
                cam.animate(center: clampCenter(cam.vp.centerT, span: cam.vp.span))
            }
    }

    private func clampCenter(_ t: Double, span: Double) -> Double {
        let total = store.nowT - store.birthT
        if span >= total { return (store.birthT + store.nowT) / 2 }
        let lo = store.birthT + span * 0.34
        let hi = store.nowT - span * 0.34 + 20 * 86400
        if lo > hi { return (store.birthT + store.nowT) / 2 }
        return min(max(t, lo), hi)
    }

    // MARK: - Tap handling

    private func handleTap(_ p: CGPoint) {
        if let kind = hits.hit(p) {
            handleHit(kind)
        } else if selected != nil {
            selected = nil
        }
    }

    private func handleHit(_ kind: HitRegistry.Kind) {
        switch kind {
        case .event(let id):
            if let e = store.events.first(where: { $0.id == id }) {
                selected = e
                UISelectionFeedbackGenerator().selectionChanged()
            }
        case .cluster(let time, let span):
            selected = nil
            cam.animate(to: Viewport(centerT: clampCenter(time, span: span), span: span))
        }
    }

    private func handleDoubleTap(_ p: CGPoint, size: CGSize) {
        if let kind = hits.hit(p) {
            handleHit(kind)
            return
        }
        let plot = PlotArea(width: size.width, height: size.height)
        let tA = plot.t(atY: p.y, vp: cam.vp)
        let newSpan = max(Viewport.minSpan, cam.vp.span / 3.2)
        let c = tA - Double((plot.midY - p.y) / plot.height) * newSpan
        selected = nil
        cam.animate(to: Viewport(centerT: clampCenter(c, span: newSpan), span: newSpan))
    }

    // MARK: - Actions

    private func jump(to lod: LOD) {
        selected = nil
        if lod == .life {
            let total = store.nowT - store.birthT
            cam.animate(to: Viewport(centerT: (store.birthT + store.nowT) / 2, span: total * 1.10))
            return
        }
        let targetSpan = lod.typicalSpan
        let c = clampCenter(cam.vp.centerT, span: targetSpan)
        cam.animate(to: Viewport(centerT: c, span: targetSpan))
    }

    private func zoomStep(_ dir: Int) {
        selected = nil
        let factor: Double = dir > 0 ? 1.0 / 2.0 : 2.0
        let newSpan = min(max(cam.vp.span * factor, Viewport.minSpan), Viewport.maxSpan)
        let c = clampCenter(cam.vp.centerT, span: newSpan)
        cam.animate(to: Viewport(centerT: c, span: newSpan))
    }

    private func goToday() {
        selected = nil
        var targetSpan = cam.vp.span
        if targetSpan > 3 * 86400 { targetSpan = 86400 }
        if targetSpan < 3600 { targetSpan = 5 * 3600 }
        let c = clampCenter(store.nowT - targetSpan * 0.33, span: targetSpan)
        cam.animate(to: Viewport(centerT: c, span: targetSpan))
    }

    private func jumpToEvent(_ e: TimelineEvent) {
        selected = e
        let span = 24 * 3600.0
        let c = clampCenter(e.start, span: span)
        cam.animate(to: Viewport(centerT: c, span: span))
    }

    private func openNewEditor(at t: Double?) {
        editorSeed = EditorSeed(event: nil, defaultStart: t ?? Date().timeIntervalSince1970)
    }

    private func openEdit(_ e: TimelineEvent) {
        editorSeed = EditorSeed(event: e, defaultStart: e.start)
    }

    private func syncSelection() {
        if let id = selected?.id {
            selected = store.events.first(where: { $0.id == id })
        }
    }

    // MARK: - Automation (CI 截图 / 录屏)

    @MainActor
    private func automate() async {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-tour") {
            await runTour()
            return
        }
        guard let i = args.firstIndex(of: "-demo"), i + 1 < args.count else { return }
        let mode = args[i + 1]
        try? await Task.sleep(nanoseconds: 800_000_000)
        switch mode {
        case "detail":
            if let e = store.events.first(where: { $0.title.contains("搬来上海") }) {
                jumpToEvent(e)
            } else if let e = store.events.first(where: { $0.importance >= 3 }) {
                jumpToEvent(e)
            }
        case "editor":
            editorSeed = EditorSeed(event: nil, defaultStart: SeedData.ts(2024, 6, 14, 15, 0))
        case "search":
            searchPrefill = "咖啡"
            showSearch = true
        case "settings":
            showMenu = true
        default:
            break
        }
    }

    @MainActor
    private func runTour() async {
        guard tourActive else { return }
        let steps: [(Preset, Double)] = [
            (.life, 2.7), (.year, 3.4), (.month, 3.4), (.week, 3.4),
            (.day, 4.3), (.hour, 4.3), (.life, 4.6)
        ]
        while !Task.isCancelled {
            for step in steps {
                selected = nil
                cam.animate(to: step.0.viewport(data: store))
                try? await Task.sleep(nanoseconds: UInt64(step.1 * 1_000_000_000))
            }
        }
    }
}