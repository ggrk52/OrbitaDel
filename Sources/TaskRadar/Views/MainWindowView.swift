import SwiftUI
import TaskRadarCore

struct MainWindowView: View {
    @Bindable var store: TaskStore
    @State private var showingNewTaskSheet = false
    @State private var newTitle = ""
    @State private var newAssignee = ""
    @State private var newProject = ""
    @State private var newStatus: TaskStatus = .waiting

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 190, ideal: 215, max: 260)
        } content: {
            taskListColumn
                .navigationSplitViewColumnWidth(min: 340, ideal: 440)
        } detail: {
            detailColumn
                .navigationSplitViewColumnWidth(min: 320, ideal: 380)
        }
        .searchable(text: $store.searchQuery, placement: .toolbar, prompt: "Поиск по задаче, ответственному, проекту")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showingNewTaskSheet = true
                } label: {
                    Label("Новая задача", systemImage: "plus")
                }
                .keyboardShortcut("n", modifiers: .command)
            }
        }
        .sheet(isPresented: $showingNewTaskSheet) {
            newTaskSheet
        }
        .frame(minWidth: 900, minHeight: 560)
    }

    private var sidebar: some View {
        List {
            Section("Фильтры") {
                ForEach(TaskFilter.allCases) { filter in
                    Button {
                        store.selectedFilter = filter
                    } label: {
                        HStack {
                            Label(filter.displayName, systemImage: iconName(for: filter))
                                .foregroundStyle(store.selectedFilter == filter ? Color.accentColor : .primary)
                            Spacer()
                            let count = countForFilter(filter)
                            if count > 0 {
                                Text("\(count)")
                                    .font(.caption.monospacedDigit())
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1)
                                    .background(
                                        filter == .overdue ? Color.red : Color.secondary.opacity(0.2),
                                        in: Capsule()
                                    )
                                    .foregroundStyle(filter == .overdue ? .white : .secondary)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.vertical, 2)
                    .listRowBackground(
                        store.selectedFilter == filter
                            ? Color.accentColor.opacity(0.14)
                            : Color.clear
                    )
                }
            }

            if !store.distinctAssignees.isEmpty {
                Section("Ответственные") {
                    Button {
                        store.selectedAssignee = nil
                    } label: {
                        HStack {
                            Text("Все")
                                .foregroundStyle(store.selectedAssignee == nil ? Color.accentColor : .primary)
                            Spacer()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(store.selectedAssignee == nil ? Color.accentColor.opacity(0.14) : Color.clear)

                    ForEach(store.distinctAssignees, id: \.self) { assignee in
                        Button {
                            store.selectedAssignee = assignee
                        } label: {
                            HStack {
                                Label(assignee, systemImage: "person")
                                    .foregroundStyle(store.selectedAssignee == assignee ? Color.accentColor : .primary)
                                Spacer()
                                let activeCount = store.tasks.count {
                                    $0.status.isActive && $0.assignee.localizedCaseInsensitiveCompare(assignee) == .orderedSame
                                }
                                if activeCount > 0 {
                                    Text("\(activeCount)")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(store.selectedAssignee == assignee ? Color.accentColor.opacity(0.14) : Color.clear)
                    }
                }
            }
        }
        .listStyle(.sidebar)
    }

    private var taskListColumn: some View {
        VStack(spacing: 0) {
            if let errorMessage = store.loadErrorMessage {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(errorMessage)
                        .font(.caption)
                    Spacer()
                    Button("Скрыть") {
                        store.loadErrorMessage = nil
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
                .padding(10)
                .background(Color.orange.opacity(0.12))
            }

            let items = store.filteredTasks
            if items.isEmpty {
                ContentUnavailableView {
                    Label("Нет задач", systemImage: "tray")
                } description: {
                    Text("Нажмите ⌘N или ⌥Space из любого окна, чтобы быстро добавить задачу.")
                } actions: {
                    Button("Добавить задачу") {
                        showingNewTaskSheet = true
                    }
                    .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(selection: $store.selectedTaskID) {
                    ForEach(items) { task in
                        TaskRowView(
                            task: task,
                            now: store.now,
                            onSelectStatus: { newStatus in
                                Task { await store.updateStatus(taskID: task.id, status: newStatus) }
                            },
                            onPing: {
                                Task { await store.recordPing(taskID: task.id) }
                            },
                            onMarkDone: {
                                Task { await store.updateStatus(taskID: task.id, status: .done) }
                            }
                        )
                        .tag(task.id)
                    }
                }
                .listStyle(.inset)
            }
        }
        .navigationTitle(store.selectedFilter.displayName)
    }

    @ViewBuilder
    private var detailColumn: some View {
        if let selectedID = store.selectedTaskID,
           let task = store.tasks.first(where: { $0.id == selectedID }) {
            TaskDetailInspectorView(store: store, task: task)
                .id(task.id)
        } else {
            ContentUnavailableView(
                "Выберите задачу",
                systemImage: "checklist",
                description: Text("Здесь будет статус пинга, заметки и история обновлений.")
            )
        }
    }

    private var newTaskSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Новая рабочая задача")
                .font(.headline)

            TextField("Что нужно сделать или проконтролировать", text: $newTitle, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(2...4)

            HStack {
                TextField("Кого пинать (напр. ЮНУ)", text: $newAssignee)
                    .textFieldStyle(.roundedBorder)
                TextField("Проект / контекст", text: $newProject)
                    .textFieldStyle(.roundedBorder)
            }

            if !store.distinctAssignees.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(store.distinctAssignees.prefix(6), id: \.self) { name in
                            Button(name) {
                                newAssignee = name
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                }
            }

            Picker("Начальный статус", selection: $newStatus) {
                ForEach(TaskStatus.allCases.filter(\.isActive)) { status in
                    Text(status.displayName).tag(status)
                }
            }
            .pickerStyle(.segmented)

            HStack {
                Spacer()
                Button("Отмена") {
                    showingNewTaskSheet = false
                }
                .keyboardShortcut(.cancelAction)

                Button("Создать") {
                    let title = newTitle
                    let assignee = newAssignee
                    let project = newProject
                    let status = newStatus
                    Task {
                        if await store.addTask(title: title, assignee: assignee, project: project, status: status) != nil {
                            newTitle = ""
                            newAssignee = ""
                            newProject = ""
                            newStatus = .waiting
                            showingNewTaskSheet = false
                        }
                    }
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .disabled(newTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 460)
    }

    private func iconName(for filter: TaskFilter) -> String {
        switch filter {
        case .overdue: return "bell.badge.fill"
        case .active: return "bolt.fill"
        case .waiting: return "hourglass"
        case .blocked: return "exclamationmark.octagon"
        case .done: return "checkmark.circle"
        }
    }

    private func countForFilter(_ filter: TaskFilter) -> Int {
        switch filter {
        case .overdue: return store.overdueCount
        case .active: return store.tasks.count { $0.status.isActive }
        case .waiting: return store.tasks.count { $0.status == .waiting }
        case .blocked: return store.tasks.count { $0.status == .blocked }
        case .done: return store.tasks.count { $0.status == .done }
        }
    }
}

private struct TaskDetailInspectorView: View {
    @Bindable var store: TaskStore
    let task: TaskItem

    @State private var titleDraft: String
    @State private var assigneeDraft: String
    @State private var projectDraft: String
    @State private var pingNote = ""
    @State private var confirmDelete = false

    init(store: TaskStore, task: TaskItem) {
        self.store = store
        self.task = task
        _titleDraft = State(initialValue: task.title)
        _assigneeDraft = State(initialValue: task.assignee)
        _projectDraft = State(initialValue: task.project)
    }

    private var hasUnsavedDetails: Bool {
        titleDraft != task.title || assigneeDraft != task.assignee || projectDraft != task.project
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                nagBannerCard

                VStack(alignment: .leading, spacing: 10) {
                    Text("Детали задачи")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    TextField("Название задачи", text: $titleDraft, axis: .vertical)
                        .textFieldStyle(.roundedBorder)
                        .lineLimit(2...5)

                    HStack {
                        TextField("Кого пинать", text: $assigneeDraft)
                            .textFieldStyle(.roundedBorder)
                        TextField("Проект", text: $projectDraft)
                            .textFieldStyle(.roundedBorder)
                    }

                    if !store.distinctAssignees.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(store.distinctAssignees.prefix(6), id: \.self) { name in
                                    Button(name) {
                                        assigneeDraft = name
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)
                                }
                            }
                        }
                    }

                    HStack {
                        Picker("Статус", selection: Binding(
                            get: { task.status },
                            set: { newStatus in
                                Task { await store.updateStatus(taskID: task.id, status: newStatus) }
                            }
                        )) {
                            ForEach(TaskStatus.allCases) { status in
                                Text(status.displayName).tag(status)
                            }
                        }

                        if hasUnsavedDetails {
                            Button("Сохранить поля") {
                                Task {
                                    await store.updateDetails(
                                        taskID: task.id,
                                        title: titleDraft,
                                        assignee: assigneeDraft,
                                        project: projectDraft
                                    )
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                        }
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 8) {
                    Text("Зафиксировать пинг или апдейт (сбросит 4ч таймер)")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    TextField("Например: Написал ЮНУ в ТГ, смотрят логи", text: $pingNote, axis: .vertical)
                        .textFieldStyle(.roundedBorder)
                        .lineLimit(1...3)

                    HStack {
                        Button {
                            let note = pingNote
                            pingNote = ""
                            Task { await store.recordPing(taskID: task.id, note: note) }
                        } label: {
                            Label("Пнул / Записать апдейт", systemImage: "bell.and.waves.left.and.right")
                        }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.return, modifiers: .command)

                        if task.status.isActive {
                            Button("Выполнено") {
                                let note = pingNote
                                pingNote = ""
                                Task {
                                    await store.updateStatus(
                                        taskID: task.id,
                                        status: .done,
                                        note: note.isEmpty ? nil : note
                                    )
                                }
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 8) {
                    Text("История обновлений")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    ForEach(task.updates.reversed()) { entry in
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: entryIcon(entry.kind))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(width: 14)
                                .padding(.top, 2)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.summary)
                                    .font(.callout)
                                Text(entry.timestamp.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }

                Divider()

                HStack {
                    Spacer()
                    Button(role: .destructive) {
                        confirmDelete = true
                    } label: {
                        Label("Удалить задачу", systemImage: "trash")
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding(16)
        }
        .confirmationDialog("Удалить задачу?", isPresented: $confirmDelete) {
            Button("Удалить", role: .destructive) {
                Task { await store.deleteTask(taskID: task.id) }
            }
            Button("Отмена", role: .cancel) {}
        }
    }

    private var nagBannerCard: some View {
        let silence = task.silenceDuration(at: store.now)
        let isOverdue = task.isOverdue(at: store.now)
        let remaining = max(0, nagIntervalSeconds - silence)

        return HStack(spacing: 10) {
            Image(systemName: !task.status.isActive ? "checkmark.seal.fill" : (isOverdue ? "alarm.fill" : "clock"))
                .font(.title3)
                .foregroundStyle(!task.status.isActive ? .green : (isOverdue ? .red : .blue))

            VStack(alignment: .leading, spacing: 2) {
                if !task.status.isActive {
                    Text("Задача закрыта")
                        .font(.subheadline.weight(.semibold))
                    Text("Уведомления отключены")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if isOverdue {
                    Text("Пора пнуть! Без апдейта \(formatDurationRu(silence))")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.red)
                    Text("Уведомление повторяется каждые 4 часа до обновления")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("До следующего пинга \(formatDurationRu(remaining))")
                        .font(.subheadline.weight(.semibold))
                    Text("Обновлялось \(formatDurationRu(silence)) назад")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
        }
        .padding(12)
        .background(
            (!task.status.isActive ? Color.green : (isOverdue ? Color.red : Color.blue)).opacity(0.1),
            in: RoundedRectangle(cornerRadius: 10)
        )
    }

    private func entryIcon(_ kind: TaskUpdateKind) -> String {
        switch kind {
        case .created: return "plus.circle"
        case .statusChanged: return "arrow.triangle.2.circlepath"
        case .pinged: return "bell.badge"
        case .note: return "note.text"
        }
    }
}
