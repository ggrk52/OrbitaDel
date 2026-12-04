import SwiftUI
import TaskRadarCore

private struct PendingDoneConfirmation: Identifiable {
    let id = UUID()
    let task: TaskItem
    let note: String?
    let openSubtaskCount: Int
}

struct MainWindowView: View {
    @Bindable var store: TaskStore
    @State private var showingNewTaskSheet = false
    @State private var newTitle = ""
    @State private var newAssignee = ""
    @State private var newProject = ""
    @State private var newStatus: TaskStatus = .waiting
    @State private var collapsedParentIDs: Set<UUID> = []
    @State private var pendingDoneConfirmation: PendingDoneConfirmation?

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 190, ideal: 215, max: 260)
        } content: {
            taskListColumn
                .navigationSplitViewColumnWidth(min: 360, ideal: 460)
        } detail: {
            detailColumn
                .navigationSplitViewColumnWidth(min: 340, ideal: 400)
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
        .confirmationDialog(
            "У задачи есть незакрытые подзадачи",
            isPresented: Binding(
                get: { pendingDoneConfirmation != nil },
                set: { if !$0 { pendingDoneConfirmation = nil } }
            ),
            presenting: pendingDoneConfirmation
        ) { req in
            Button("Закрыть только эту задачу") {
                pendingDoneConfirmation = nil
                Task { await store.updateStatus(taskID: req.task.id, status: .done, note: req.note, includeSubtasks: false) }
            }
            Button("Закрыть вместе с подзадачами (\(req.openSubtaskCount))", role: .destructive) {
                pendingDoneConfirmation = nil
                Task { await store.updateStatus(taskID: req.task.id, status: .done, note: req.note, includeSubtasks: true) }
            }
            Button("Отмена", role: .cancel) {
                pendingDoneConfirmation = nil
            }
        } message: { req in
            Text("У задачи «\(req.task.title)» ещё открыто подзадач: \(req.openSubtaskCount). Закрыть только её или сразу все подзадачи?")
        }
        .frame(minWidth: 940, minHeight: 580)
    }

    private func requestStatusChange(for task: TaskItem, status: TaskStatus, note: String? = nil) {
        if status == .done && task.status.isActive {
            let openCount = store.openSubtaskCount(of: task.id)
            if openCount > 0 {
                pendingDoneConfirmation = PendingDoneConfirmation(
                    task: task,
                    note: note,
                    openSubtaskCount: openCount
                )
                return
            }
        }
        Task {
            await store.updateStatus(taskID: task.id, status: status, note: note)
        }
    }

    private func navigateToTask(_ target: TaskItem) {
        if let selectedAssignee = store.selectedAssignee,
           target.assignee.localizedCaseInsensitiveCompare(selectedAssignee) != .orderedSame {
            store.selectedAssignee = nil
        }

        let trimmedQuery = store.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedQuery.isEmpty {
            let matchesQuery = target.title.localizedCaseInsensitiveContains(trimmedQuery)
                || target.assignee.localizedCaseInsensitiveContains(trimmedQuery)
                || target.project.localizedCaseInsensitiveContains(trimmedQuery)
            if !matchesQuery {
                store.searchQuery = ""
            }
        }

        if target.status == .done {
            store.selectedFilter = .done
        } else {
            let visibleUnderCurrentFilter: Bool
            switch store.selectedFilter {
            case .overdue:
                visibleUnderCurrentFilter = target.isOverdue(at: store.now)
            case .active:
                visibleUnderCurrentFilter = target.status.isActive
            case .waiting:
                visibleUnderCurrentFilter = target.status == .waiting
            case .blocked:
                visibleUnderCurrentFilter = target.status == .blocked
            case .done:
                visibleUnderCurrentFilter = false
            }
            if !visibleUnderCurrentFilter {
                store.selectedFilter = .active
            }
        }

        var cursor = target.parentTaskID
        var visited: Set<UUID> = []
        while let pid = cursor, visited.insert(pid).inserted {
            collapsedParentIDs.remove(pid)
            cursor = store.tasks.first(where: { $0.id == pid })?.parentTaskID
        }

        store.selectedTaskID = target.id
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

            let rows = store.visibleTreeRows(collapsedParentIDs: collapsedParentIDs)
            if rows.isEmpty {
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
                    ForEach(rows) { row in
                        TaskRowView(
                            row: row,
                            now: store.now,
                            isCollapsed: collapsedParentIDs.contains(row.task.id),
                            onToggleCollapse: {
                                if collapsedParentIDs.contains(row.task.id) {
                                    collapsedParentIDs.remove(row.task.id)
                                } else {
                                    collapsedParentIDs.insert(row.task.id)
                                }
                            },
                            onSelectStatus: { newStatus in
                                requestStatusChange(for: row.task, status: newStatus)
                            },
                            onPing: {
                                Task { await store.recordPing(taskID: row.task.id) }
                            },
                            onMarkDone: {
                                requestStatusChange(for: row.task, status: .done)
                            }
                        )
                        .tag(row.task.id)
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
            TaskDetailInspectorView(
                store: store,
                task: task,
                onRequestStatusChange: { newStatus, note in
                    requestStatusChange(for: task, status: newStatus, note: note)
                },
                onNavigateToTask: { target in
                    navigateToTask(target)
                }
            )
            .id(task.id)
        } else {
            ContentUnavailableView(
                "Выберите задачу",
                systemImage: "checklist",
                description: Text("Здесь будет статус пинга, подзадачи, цепочка продолжений и история.")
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

private enum InlineRelationComposer {
    case subtask
    case continuation
}

private struct TaskDetailInspectorView: View {
    @Bindable var store: TaskStore
    let task: TaskItem
    let onRequestStatusChange: (TaskStatus, String?) -> Void
    let onNavigateToTask: (TaskItem) -> Void

    @State private var titleDraft: String
    @State private var assigneeDraft: String
    @State private var projectDraft: String
    @State private var pingNote = ""
    @State private var confirmDelete = false

    @State private var relationComposer: InlineRelationComposer?
    @State private var relationTitle = ""
    @State private var relationAssignee = ""

    init(
        store: TaskStore,
        task: TaskItem,
        onRequestStatusChange: @escaping (TaskStatus, String?) -> Void,
        onNavigateToTask: @escaping (TaskItem) -> Void
    ) {
        self.store = store
        self.task = task
        self.onRequestStatusChange = onRequestStatusChange
        self.onNavigateToTask = onNavigateToTask
        _titleDraft = State(initialValue: task.title)
        _assigneeDraft = State(initialValue: task.assignee)
        _projectDraft = State(initialValue: task.project)
    }

    private var hasUnsavedDetails: Bool {
        titleDraft != task.title || assigneeDraft != task.assignee || projectDraft != task.project
    }

    private var subtasks: [TaskItem] {
        store.subtasks(of: task.id)
    }

    private var continuations: [TaskItem] {
        store.continuations(of: task.id)
    }

    private var parentCandidates: [TaskItem] {
        store.tasks.filter { candidate in
            candidate.id != task.id &&
            candidate.id != task.parentTaskID &&
            store.canSetParent(candidate.id, for: task.id)
        }
    }

    private var continuationCandidates: [TaskItem] {
        store.tasks.filter { candidate in
            candidate.id != task.id &&
            candidate.previousTaskID != task.id &&
            store.canLinkContinuation(candidate.id, after: task.id)
        }
    }

    private var previousCandidates: [TaskItem] {
        store.tasks.filter { candidate in
            candidate.id != task.id &&
            candidate.id != task.previousTaskID &&
            store.canLinkContinuation(task.id, after: candidate.id)
        }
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
                                guard newStatus != task.status else { return }
                                onRequestStatusChange(newStatus, nil)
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
                                onRequestStatusChange(.done, note.isEmpty ? nil : note)
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }

                Divider()

                relationsSection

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

    private var relationsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Подзадачи и цепочка продолжений")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                Button {
                    relationTitle = ""
                    relationAssignee = task.assignee
                    relationComposer = (relationComposer == .subtask) ? nil : .subtask
                } label: {
                    Label("+ Подзадача", systemImage: "list.bullet.indent")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    relationTitle = ""
                    relationAssignee = task.assignee
                    relationComposer = (relationComposer == .continuation) ? nil : .continuation
                } label: {
                    Label("+ Продолжение", systemImage: "arrow.right.circle")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Menu("Связать…") {
                    if !continuationCandidates.isEmpty {
                        Menu("Связать продолжением задачу…") {
                            ForEach(continuationCandidates) { candidate in
                                Button(candidate.title) {
                                    Task { await store.linkContinuation(candidate.id, after: task.id) }
                                }
                            }
                        }
                    }

                    if !previousCandidates.isEmpty {
                        Menu("Сделать продолжением задачи…") {
                            ForEach(previousCandidates) { candidate in
                                Button(candidate.title) {
                                    Task { await store.linkContinuation(task.id, after: candidate.id) }
                                }
                            }
                        }
                    }

                    if !parentCandidates.isEmpty {
                        Menu("Сделать подзадачей для…") {
                            ForEach(parentCandidates) { candidate in
                                Button(candidate.title) {
                                    Task { await store.setParent(candidate.id, for: task.id) }
                                }
                            }
                        }
                    }
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .disabled(continuationCandidates.isEmpty && previousCandidates.isEmpty && parentCandidates.isEmpty)
            }

            if let composer = relationComposer {
                VStack(alignment: .leading, spacing: 6) {
                    Text(composer == .subtask ? "Новая подзадача" : "Новое продолжение")
                        .font(.caption.weight(.semibold))

                    TextField(
                        composer == .subtask ? "Что сделать в подзадаче…" : "Что делаем следующим этапом…",
                        text: $relationTitle
                    )
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { submitRelationComposer(composer) }

                    HStack {
                        TextField("Кого пинать", text: $relationAssignee)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit { submitRelationComposer(composer) }

                        Button("Создать") {
                            submitRelationComposer(composer)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(relationTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                        Button("Отмена") {
                            relationComposer = nil
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
                .padding(10)
                .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
            }

            if let parent = store.parentTask(of: task) {
                relationLinkRow(
                    prefix: "Родитель:",
                    target: parent,
                    onUnlink: { Task { await store.setParent(nil, for: task.id) } }
                )
            }

            if let previous = store.previousTask(of: task) {
                relationLinkRow(
                    prefix: "После:",
                    target: previous,
                    onUnlink: { Task { await store.linkContinuation(task.id, after: nil) } }
                )
            }

            if !subtasks.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    let directOpenCount = subtasks.count { $0.status.isActive }
                    Text("Подзадачи (\(directOpenCount)/\(subtasks.count) откр.)")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)

                    ForEach(subtasks) { child in
                        relationLinkRow(
                            prefix: child.status == .done ? "✓" : "•",
                            target: child,
                            onUnlink: { Task { await store.setParent(nil, for: child.id) } }
                        )
                    }
                }
            }

            if !continuations.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Продолжения (\(continuations.count))")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)

                    ForEach(continuations) { next in
                        relationLinkRow(
                            prefix: "→",
                            target: next,
                            onUnlink: { Task { await store.linkContinuation(next.id, after: nil) } }
                        )
                    }
                }
            }
        }
    }

    private func relationLinkRow(prefix: String, target: TaskItem, onUnlink: @escaping () -> Void) -> some View {
        HStack(spacing: 6) {
            Text(prefix)
                .font(.caption)
                .foregroundStyle(.secondary)

            Button {
                onNavigateToTask(target)
            } label: {
                HStack(spacing: 4) {
                    Text(target.title)
                        .lineLimit(1)
                        .strikethrough(target.status == .done, color: .secondary)
                    if !target.assignee.isEmpty {
                        Text("(\(target.assignee))")
                            .foregroundStyle(.secondary)
                    }
                }
                .font(.callout)
            }
            .buttonStyle(.link)

            Spacer()

            Text(target.status.displayName)
                .font(.caption2)
                .foregroundStyle(.secondary)

            Button {
                onUnlink()
            } label: {
                Image(systemName: "xmark.circle")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Отвязать связь")
        }
        .padding(.vertical, 2)
    }

    private func submitRelationComposer(_ composer: InlineRelationComposer) {
        let title = relationTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        let assignee = relationAssignee
        relationTitle = ""
        relationComposer = nil

        Task {
            switch composer {
            case .subtask:
                _ = await store.createSubtask(parentID: task.id, title: title, assignee: assignee, status: .waiting)
            case .continuation:
                _ = await store.createContinuation(from: task.id, title: title, assignee: assignee, status: .waiting)
            }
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
