import SwiftUI
import SirisKit

/// 0.21.0: Tasks, the app's own screen. Swipe right to finish one, left to move or delete it, Select to do several at
/// once, and Undo takes any of it back. It shows in place of SirisOS's Tasks page, which is one tap away for the rest
/// (Home Assistant's lists, projects).
struct TasksScreen: View {
    @ObservedObject var store: TasksStore
    let web: WebShell
    @Environment(\.scenePhase) private var phase
    @State private var picked = Set<String>()
    @State private var mode: EditMode = .inactive
    @State private var open: TaskItem?
    @State private var adding = false

    private var selecting: Bool { mode == .active }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Tasks")
                .toolbar { buttons }
                .scrollContentBackground(.hidden)
                .background(Siris.wallpaper)
                .safeAreaInset(edge: .bottom) { bottom }
        }
        .environment(\.colorScheme, .dark)
        .sheet(item: $open) { item in TaskEditView(store: store, item: item) }
        .sheet(isPresented: $adding) { TaskAddView(store: store).presentationDetents([.height(220), .medium]) }
        .task {
            // Another device's changes, while it's showing.
            while !Task.isCancelled {
                await store.load()
                try? await Task.sleep(nanoseconds: 60_000_000_000)
            }
        }
        .onChange(of: phase) { _, now in if now == .active { Task { await store.load() } } }
        .task(id: store.said) {
            guard store.said != nil else { return }
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            if !Task.isCancelled { withAnimation { store.said = nil } }
        }
    }

    @ViewBuilder private var content: some View {
        if let board = store.board {
            List(selection: $picked) {
                if let problem = store.problem {
                    Label("Not up to date. \(problem)", systemImage: "wifi.exclamationmark")
                        .font(.footnote).foregroundStyle(Siris.warning).listRowBackground(Siris.glassFill).selectionDisabled()
                }
                ForEach(board.parts) { part in
                    Section(part.group.title) {
                        ForEach(part.items) { item in row(item, today: board.date, late: part.group == .overdue) }
                    }
                }
                if let hidden = board.hiddenWork, hidden > 0 {
                    Button(hidden == 1 ? "1 work task is hidden for the weekend. Show it" : "\(hidden) work tasks are hidden for the weekend. Show them") {
                        store.showWork = true
                        Task { await store.load() }
                    }
                    .font(.footnote).listRowBackground(Color.clear).selectionDisabled()
                }
            }
            .listStyle(.insetGrouped)
            .environment(\.editMode, $mode)
            .refreshable { await store.load() }
            .overlay {
                if board.count == 0 {
                    ContentUnavailableView("Nothing to do", systemImage: "checkmark.circle", description: Text("Tap + to add a task."))
                        .allowsHitTesting(false)
                }
            }
        } else if let problem = store.problem {
            ContentUnavailableView {
                Label("Couldn't load your tasks", systemImage: "wifi.exclamationmark")
            } description: {
                Text(problem)
            } actions: {
                Button("Try again") { Task { await store.load() } }
            }
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func row(_ item: TaskItem, today: String, late: Bool) -> some View {
        HStack(spacing: 12) {
            if !selecting {
                Button { finish([item.id]) } label: {
                    Image(systemName: "circle").font(.title3).foregroundStyle(Siris.ink3)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Finish \(item.title)")
            }
            if selecting {
                words(item, today: today, late: late)
            } else {
                Button { open = item } label: { words(item, today: today, late: late) }.buttonStyle(.borderless)
            }
        }
        .listRowBackground(Siris.glassFill)
        .tag(item.id)
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button { finish([item.id]) } label: { Label("Done", systemImage: "checkmark") }.tint(.green)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button { act([item.id], .move, "tomorrow") } label: { Label("Tomorrow", systemImage: "arrow.right") }.tint(.blue)
            Button(role: .destructive) { act([item.id], .delete) } label: { Label("Delete", systemImage: "trash") }
        }
    }

    private func words(_ item: TaskItem, today: String, late: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(item.title).foregroundStyle(Siris.ink).multilineTextAlignment(.leading)
            if let line = item.line(today: today) {
                Text(line).font(.caption).foregroundStyle(late ? Siris.warning : Siris.ink3)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    @ToolbarContentBuilder private var buttons: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            if selecting {
                Button("Cancel") { stopSelecting() }
            } else {
                Menu {
                    Button { web.tap("/projects") } label: { Label("Projects", systemImage: "folder") }
                    Button { web.fullTasks = true } label: { Label("Full page", systemImage: "safari") }
                } label: { Label("More", systemImage: "ellipsis") }
            }
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            if selecting {
                Button(allPicked ? "None" : "All") { picked = allPicked ? [] : everyID }
            } else {
                Button("Select") { withAnimation { mode = .active } }.disabled((store.board?.count ?? 0) == 0)
                Button { adding = true } label: { Label("Add a task", systemImage: "plus") }
            }
        }
    }

    @ViewBuilder private var bottom: some View {
        if selecting {
            HStack {
                Button { finish(picked) } label: { Label("Done", systemImage: "checkmark") }
                Spacer()
                Menu {
                    if let today = store.board?.date { Button("Today") { act(picked, .move, today) } }
                    Button("Tomorrow") { act(picked, .move, "tomorrow") }
                    Button("The weekend") { act(picked, .move, "weekend") }
                    Button("Next week") { act(picked, .move, "next-week") }
                    Button("No date") { act(picked, .move, nil) }
                } label: { Label("Move", systemImage: "calendar") }
                Spacer()
                Button(role: .destructive) { act(picked, .delete) } label: { Label("Delete", systemImage: "trash") }
            }
            .disabled(picked.isEmpty)
            .padding(.horizontal, 20).padding(.vertical, 14)
            .background(.ultraThinMaterial, in: Capsule())
            .padding(.horizontal, 16).padding(.bottom, 8)
        } else if let said = store.said {
            HStack {
                Text(said.text).font(.subheadline).foregroundStyle(Siris.ink).lineLimit(2)
                Spacer(minLength: 12)
                if let undo = said.undo {
                    Button("Undo") { Task { await store.undo(undo) } }.font(.subheadline.weight(.semibold)).foregroundStyle(Siris.accent)
                }
            }
            .padding(.horizontal, 18).padding(.vertical, 12)
            .background(.ultraThinMaterial, in: Capsule())
            .padding(.horizontal, 16).padding(.bottom, 8)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    private var everyID: Set<String> { Set((store.board?.parts ?? []).flatMap(\.items).map(\.id)) }
    private var allPicked: Bool { !everyID.isEmpty && everyID.isSubset(of: picked) }

    private func stopSelecting() {
        withAnimation { mode = .inactive }
        picked = []
    }

    private func finish(_ ids: Set<String>) {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        act(ids, .done)
    }

    private func act(_ ids: Set<String>, _ action: TaskAction, _ until: String? = nil) {
        // Only what's still there: another device may have done one while it was picked.
        let still = ids.intersection(everyID)
        stopSelecting()
        Task { await store.act(still, action, until: until) }
    }
}

/// One line, as you'd say it: "pay rego on Friday". Today unless it says when.
struct TaskAddView: View {
    let store: TasksStore
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var saving = false
    @State private var failed = false
    @FocusState private var typing: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Pay rego on Friday", text: $text).focused($typing).submitLabel(.done).onSubmit(add)
                } footer: {
                    Text(failed ? "Not saved. Try again." : "Due today unless you say when.")
                        .foregroundStyle(failed ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                }
            }
            .navigationTitle("New task")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Add", action: add).disabled(saving || trimmed.isEmpty) }
            }
            .onAppear { typing = true }
        }
    }

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func add() {
        guard !saving, !trimmed.isEmpty else { return }
        saving = true
        Task {
            failed = !(await store.add(trimmed))
            saving = false
            if !failed { dismiss() }
        }
    }
}

struct TaskEditView: View {
    let store: TasksStore
    let item: TaskItem
    @Environment(\.dismiss) private var dismiss
    @State private var edit: TaskEdit
    @State private var dated: Bool
    @State private var timed: Bool
    @State private var when: Date
    @State private var area: String
    @State private var saving = false
    @State private var error: String?

    init(store: TasksStore, item: TaskItem) {
        self.store = store
        self.item = item
        _edit = State(initialValue: TaskEdit(item))
        _dated = State(initialValue: item.due != nil)
        _timed = State(initialValue: item.due != nil && item.time != nil)
        _when = State(initialValue: Self.date(item.due, item.time))
        _area = State(initialValue: item.area ?? "personal")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section { TextField("Task", text: $edit.title, axis: .vertical) }
                Section {
                    Toggle("Date", isOn: $dated.animation())
                    if dated {
                        DatePicker("Due", selection: $when, displayedComponents: .date)
                        Toggle("Time", isOn: $timed.animation())
                        if timed { DatePicker("At", selection: $when, displayedComponents: .hourAndMinute) }
                        Picker("Repeat", selection: $edit.repeats) {
                            ForEach(TaskRepeat.choices, id: \.id) { Text($0.label).tag($0.id) }
                            if item.repeats == "every" { Text(TaskRepeat.label("every", everyDays: item.everyDays) ?? "Repeats").tag("every") }
                        }
                    }
                }
                Section {
                    Picker("For", selection: $area) {
                        Text("Personal").tag("personal")
                        Text("Work").tag("work")
                    }
                    .pickerStyle(.segmented)
                }
                Section("Notes") { TextField("Notes", text: $edit.notes, axis: .vertical).lineLimit(3...10) }
                if let error { Section { Text(error).foregroundStyle(.red) } }
            }
            .navigationTitle("Task")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "Saving…" : "Save") { Task { await save() } }.disabled(saving)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func save() async {
        var next = edit
        next.due = dated ? CarDay.string(when) : nil
        next.time = dated && timed ? Self.time(when) : nil
        if !dated { next.repeats = "none" }
        next.area = area == (item.area ?? "personal") ? nil : area
        if let problem = next.problem { error = problem; return }
        saving = true
        error = await store.save(item.id, next).map { "Not saved: \($0)" }
        saving = false
        if error == nil { dismiss() }
    }

    private static func time(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    private static func date(_ due: String?, _ time: String?) -> Date {
        var c = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        if let p = due?.split(separator: "-").compactMap({ Int($0) }), p.count == 3 { (c.year, c.month, c.day) = (p[0], p[1], p[2]) }
        let t = (time ?? "09:00").split(separator: ":").compactMap { Int($0) }
        (c.hour, c.minute) = (t.first ?? 9, t.count > 1 ? t[1] : 0)
        return Calendar.current.date(from: c) ?? Date()
    }
}
