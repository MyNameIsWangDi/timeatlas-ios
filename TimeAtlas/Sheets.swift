import SwiftUI

// MARK: - Search

struct SearchView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = TimelineData.shared

    let prefill: String
    let onPick: (TimelineEvent) -> Void

    @State private var query: String
    @FocusState private var focused: Bool

    init(prefill: String, onPick: @escaping (TimelineEvent) -> Void) {
        self.prefill = prefill
        self.onPick = onPick
        _query = State(initialValue: prefill)
    }

    private var results: [TimelineEvent] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let base: [TimelineEvent]
        if q.isEmpty {
            base = store.events.filter { $0.importance >= 3 }
        } else {
            base = store.events.filter {
                $0.title.localizedCaseInsensitiveContains(q)
                    || $0.place.localizedCaseInsensitiveContains(q)
                    || $0.note.localizedCaseInsensitiveContains(q)
            }
        }
        let sorted = base.sorted { $0.start > $1.start }
        return Array(sorted.prefix(120))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.5))
                    TextField("搜索事件、地点、备注", text: $query)
                        .textFieldStyle(.plain)
                        .font(.system(size: 15))
                        .foregroundStyle(.white)
                        .focused($focused)
                        .submitLabel(.search)
                    if !query.isEmpty {
                        Button {
                            query = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.white.opacity(0.4))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14)
                .frame(height: 42)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.08)))
                .padding(.horizontal, 16)
                .padding(.top, 8)

                Text(caption)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.4))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.top, 10)

                if results.isEmpty {
                    Spacer()
                    VStack(spacing: 8) {
                        Image(systemName: "tray")
                            .font(.system(size: 30, weight: .light))
                            .foregroundStyle(.white.opacity(0.3))
                        Text(query.isEmpty ? "还没有里程碑事件" : "没有找到「\(query.trimmingCharacters(in: .whitespaces))」")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(.white.opacity(0.55))
                    }
                    Spacer()
                } else {
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(results) { e in
                                Button {
                                    onPick(e)
                                    dismiss()
                                } label: {
                                    SearchRow(e: e)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 10)
                        .padding(.bottom, 20)
                    }
                }
            }
            .background(
                LinearGradient(colors: [Palette.bgTop, Palette.bgBottom], startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
            )
            .navigationTitle("搜索时间线")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .tint(Palette.cyan)
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                focused = true
            }
        }
    }

    private var caption: String {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return "全部里程碑 · \(results.count) 条" }
        return "找到 \(results.count) 条结果（最多显示最近 120 条）"
    }
}

struct SearchRow: View {
    let e: TimelineEvent

    var body: some View {
        HStack(spacing: 10) {
            Text(e.category.emoji)
                .font(.system(size: 15))
                .frame(width: 34, height: 34)
                .background(RoundedRectangle(cornerRadius: 9).fill(e.category.color.opacity(0.22)))
            VStack(alignment: .leading, spacing: 2) {
                Text(e.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.5))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white.opacity(0.25))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.07), lineWidth: 0.7))
    }

    private var subtitle: String {
        var parts: [String] = [DateText.date(e.start)]
        parts.append(e.category.name)
        if !e.place.isEmpty { parts.append(e.place) }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Menu / Settings

struct MenuView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = TimelineData.shared

    @State private var name: String = ""
    @State private var birth: Date = Date()
    @State private var confirmClear = false
    @State private var confirmSample = false
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            Form {
                Section("关于你") {
                    HStack {
                        Text("昵称")
                        Spacer()
                        TextField("怎么称呼你", text: $name)
                            .multilineTextAlignment(.trailing)
                            .submitLabel(.done)
                    }
                    DatePicker("生日", selection: $birth, displayedComponents: .date)
                        .environment(\.locale, Locale(identifier: "zh_CN"))
                }
                Section("数据") {
                    LabeledContent("事件总数", value: "\(store.events.count) 件")
                    LabeledContent("示例数据", value: "\(store.sampleCount) 件")
                    Button("载入示例人生（1999–2026）") {
                        confirmSample = true
                    }
                    Button("清空示例数据", role: .destructive) {
                        confirmClear = true
                    }
                    .disabled(store.sampleCount == 0)
                }
                Section("关于") {
                    LabeledContent("版本", value: "0.2")
                    Text("所有数据只保存在这台手机上，不会上传。时间是纵向的：越往上越接近现在。")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("我的时间地图")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        saveProfile()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .confirmationDialog("清空示例数据？", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("清空示例", role: .destructive) {
                    store.clearSampleData()
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("只会删除示例事件，你自己记录的事件不受影响。")
            }
            .confirmationDialog("载入示例人生？", isPresented: $confirmSample, titleVisibility: .visible) {
                Button("载入示例") {
                    store.loadSampleData()
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("会加入一份 1999–2026 年的示例数据，方便体验时间地图的各层细节。")
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                name = store.profile.name
                birth = Date(timeIntervalSince1970: store.profile.birth)
            }
            .onDisappear {
                saveProfile()
            }
        }
        .preferredColorScheme(.dark)
        .tint(Palette.cyan)
    }

    private func saveProfile() {
        guard loaded else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed != store.profile.name {
            store.profile.name = trimmed
        }
        let t = birth.timeIntervalSince1970
        if abs(t - store.profile.birth) > 60 {
            store.profile.birth = t
        }
    }
}

// MARK: - Onboarding

struct OnboardingView: View {
    @ObservedObject private var store = TimelineData.shared

    @State private var name: String = ""
    @State private var birth: Date = Calendar(identifier: .gregorian).date(from: DateComponents(year: 1999, month: 6, day: 1)) ?? Date()

    var body: some View {
        ZStack {
            LinearGradient(colors: [Palette.bgTop, Palette.bgMid, Palette.bgBottom], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            RadialGradient(colors: [Palette.violet.opacity(0.28), Color.clear], center: UnitPoint(x: 0.85, y: 0.12), startRadius: 0, endRadius: 380)
                .ignoresSafeArea()
            RadialGradient(colors: [Palette.cyan.opacity(0.14), Color.clear], center: UnitPoint(x: 0.1, y: 0.9), startRadius: 0, endRadius: 360)
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 0) {
                Spacer(minLength: 20)
                Text("TIMEATLAS")
                    .font(.system(size: 11, weight: .bold))
                    .tracking(4)
                    .foregroundStyle(Palette.cyan.opacity(0.9))
                Text("你的一生，\n是一张时间地图")
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineSpacing(4)
                    .padding(.top, 10)
                Text("所有发生过的事，都能落在一条可以缩放的时间线上。\n从一生，到年、月、日，再到某一小时。")
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.62))
                    .lineSpacing(5)
                    .padding(.top, 12)

                Spacer(minLength: 20)

                VStack(alignment: .leading, spacing: 12) {
                    Text("你的生日")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.5))
                    DatePicker("", selection: $birth, displayedComponents: .date)
                        .labelsHidden()
                        .datePickerStyle(.compact)
                        .environment(\.locale, Locale(identifier: "zh_CN"))
                        .environment(\.calendar, TimelineCal.cal)
                    Text("怎么称呼你（选填）")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.5))
                        .padding(.top, 2)
                    TextField("昵称", text: $name)
                        .textFieldStyle(.plain)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.08)))
                }
                .padding(18)
                .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color(hex: 0x141A38).opacity(0.86)))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color.white.opacity(0.1), lineWidth: 1))
                .padding(.top, 16)

                Button {
                    store.completeOnboarding(name: name, birth: birth, useSample: false)
                } label: {
                    Text("开始记录我的人生")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Color(hex: 0x05202B))
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .background(Capsule().fill(Palette.cyan.opacity(0.95)))
                }
                .buttonStyle(.plain)
                .padding(.top, 16)

                Button {
                    store.completeOnboarding(name: name, birth: birth, useSample: true)
                } label: {
                    Text("先看看示例人生")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(Capsule().fill(Color.white.opacity(0.08)))
                        .overlay(Capsule().stroke(Color.white.opacity(0.14), lineWidth: 0.8))
                }
                .buttonStyle(.plain)
                .padding(.top, 10)

                Text("数据只保存在本机 · 随时可以清空")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.36))
                    .frame(maxWidth: .infinity)
                    .padding(.top, 12)
                    .padding(.bottom, 8)
            }
            .padding(.horizontal, 24)
        }
        .preferredColorScheme(.dark)
    }
}