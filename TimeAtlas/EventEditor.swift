import SwiftUI

struct EditorSeed: Identifiable {
    let id = UUID()
    var event: TimelineEvent?
    var defaultStart: Double
}

struct EventEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = TimelineData.shared

    private let existing: TimelineEvent?

    @State private var title: String
    @State private var category: EventCategory
    @State private var start: Date
    @State private var hasEnd: Bool
    @State private var end: Date
    @State private var importance: Int
    @State private var place: String
    @State private var note: String
    @State private var showDelete = false
    @FocusState private var titleFocused: Bool

    init(seed: EditorSeed) {
        let e = seed.event
        self.existing = e
        _title = State(initialValue: e?.title ?? "")
        _category = State(initialValue: e?.category ?? .life)
        _start = State(initialValue: Date(timeIntervalSince1970: e?.start ?? seed.defaultStart))
        _hasEnd = State(initialValue: e?.isSpan ?? false)
        let defaultEnd = e?.end ?? ((e?.start ?? seed.defaultStart) + 3600)
        _end = State(initialValue: Date(timeIntervalSince1970: defaultEnd))
        _importance = State(initialValue: e?.importance ?? 0)
        _place = State(initialValue: e?.place ?? "")
        _note = State(initialValue: e?.note ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("发生了什么？", text: $title, axis: .vertical)
                        .font(.system(size: 17, weight: .semibold))
                        .focused($titleFocused)
                }
                Section("分类") {
                    categoryGrid
                }
                Section("时间") {
                    DatePicker("开始", selection: $start, displayedComponents: [.date, .hourAndMinute])
                        .environment(\.locale, Locale(identifier: "zh_CN"))
                    Toggle("持续一段时间", isOn: $hasEnd)
                    if hasEnd {
                        DatePicker("结束", selection: $end, displayedComponents: [.date, .hourAndMinute])
                            .environment(\.locale, Locale(identifier: "zh_CN"))
                    }
                    Button {
                        let now = Date()
                        start = now
                        if hasEnd { end = now.addingTimeInterval(3600) }
                    } label: {
                        Label("设为现在", systemImage: "clock.arrow.circlepath")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Palette.cyan)
                    }
                }
                Section("重要程度") {
                    Picker("重要程度", selection: $importance) {
                        Text("日常").tag(0)
                        Text("小记").tag(1)
                        Text("重要").tag(2)
                        Text("里程碑").tag(3)
                    }
                    .pickerStyle(.segmented)
                }
                Section("补充") {
                    TextField("地点（选填）", text: $place)
                    TextField("备注（选填）", text: $note, axis: .vertical)
                        .lineLimit(3...6)
                }
                if existing != nil {
                    Section {
                        Button(role: .destructive) {
                            showDelete = true
                        } label: {
                            Text("删除这件事")
                                .frame(maxWidth: .infinity)
                        }
                    }
                }
            }
            .navigationTitle(existing == nil ? "记一件事" : "编辑事件")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                        .fontWeight(.semibold)
                        .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .confirmationDialog("确定删除这件事吗？", isPresented: $showDelete, titleVisibility: .visible) {
                Button("删除", role: .destructive) {
                    if let e = existing { store.delete(id: e.id) }
                    dismiss()
                }
                Button("取消", role: .cancel) {}
            }
        }
        .preferredColorScheme(.dark)
        .tint(Palette.cyan)
        .onAppear {
            if existing == nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                    titleFocused = true
                }
            }
        }
    }

    private var categoryGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 10) {
            ForEach(EventCategory.allCases, id: \.self) { cat in
                Button {
                    category = cat
                } label: {
                    VStack(spacing: 4) {
                        Text(cat.emoji).font(.system(size: 18))
                        Text(cat.name)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(category == cat ? Color.white : Color.white.opacity(0.6))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 10).fill(category == cat ? cat.color.opacity(0.32) : Color.white.opacity(0.05)))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(category == cat ? cat.color : Color.clear, lineWidth: 1.2))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 2)
    }

    private func save() {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        let s = start.timeIntervalSince1970
        var e = existing ?? TimelineEvent(title: t, category: category, start: s)
        e.title = t
        e.category = category
        e.start = s
        if hasEnd {
            e.end = max(end.timeIntervalSince1970, s + 60)
        } else {
            e.end = nil
        }
        e.importance = importance
        e.place = place.trimmingCharacters(in: .whitespacesAndNewlines)
        e.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if existing == nil {
            store.add(e)
        } else {
            store.update(e)
        }
        dismiss()
    }
}