import SwiftUI
import TaskRadarCore

private struct PendingDoneConfirmation: Identifiable {
    let id = UUID()
    let task: TaskItem
    let note: String?
    let onCommitted: (() -> Void)?
    let openSubtaskCount: Int
}

struct MainWindowView: View {
    @Bindable var store: TaskStore
    @AppStorage("workspaceViewMode") private var viewModeRaw: String = WorkspaceViewMode.radar.rawValue

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var showingNewTaskSheet = false
    @State private var showingCommandPalette = false
    @State private var newTitle = ""
    @State private var newAssignee = ""
    @State private var newProject = ""
    @State private var newStatus: TaskStatus = .waiting
    @State private var collapsedParentIDs: Set<UUID> = []
    @State private var pendingDoneConfirmation: PendingDoneConfirmation?
    @Namespace private var sidebarNamespace

    private var palette: RadarPalette { RadarPalette(scheme: colorScheme) }

    private func setViewMode(_ newMode: WorkspaceViewMode, animated: Bool = true) {
        let apply = {
            if newMode == .board && (store.selectedFilter == .waiting || store.selectedFilter == .blocked || store.selectedFilter == .done) {
                store.selectedFilter = .active
            }
            viewMode = newMode
        }
        if animated && !reduceMotion {
            withAnimation(RadarMotion.uiSpring, apply)
        } else {
            apply()
        }
    }

    private var viewMode: WorkspaceViewMode {
        get { WorkspaceViewMode(rawValue: viewModeRaw) ?? .radar }
        nonmutating set { viewModeRaw = newValue.rawValue }
    }

    var body: some View {
        ZStack {
            NavigationSplitView {
                sidebar
                    .navigationSplitViewColumnWidth(min: 190, ideal: 215, max: 260)
            } content: {
                workspaceContentColumn
                    .navigationSplitViewColumnWidth(min: 440, ideal: viewMode == .board ? 760 : 480)
            } detail: {
                detailColumn
                    .navigationSplitViewColumnWidth(min: 330, ideal: 380)
            }
            .searchable(text: $store.searchQuery, placement: .toolbar, prompt: "Поиск по задаче, ответственному, проекту")
            .toolbar {
                ToolbarItem(placement: .navigation) {
                    Picker("Режим", selection: Binding(
                        get: { viewMode },
                        set: { setViewMode($0) }
                    )) {
                        ForEach(WorkspaceViewMode.allCases) { mode in
                            Label(mode.displayName, systemImage: mode.iconName)
                                .tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .help("Переключить Радар / Доска (⌘\\)")
                }

                ToolbarItemGroup(placement: .primaryAction) {
                    Button {
                        showingCommandPalette.toggle()
                    } label: {
                        Label("Команды", systemImage: "command")
                    }
                    .keyboardShortcut("k", modifiers: .command)
                    .help("Палитра команд (⌘K)")

                    Button {
                        newStatus = .waiting
                        showingNewTaskSheet = true
                    } label: {
                        Label("Новая задача", systemImage: "plus")
                    }
                    .keyboardShortcut("n", modifiers: .command)
                }
            }
            .background {
                Group {
                    Button("") {
                        setViewMode(viewMode == .radar ? .board : .radar, animated: false)
                    }
                    .keyboardShortcut("\\", modifiers: .command)

                    Button("") {
                        if let id = store.selectedTaskID,
                           let task = store.tasks.first(where: { $0.id == id }),
                           task.status.isActive {
                            Task { await store.recordPing(taskID: id) }
                        }
                    }
                    .keyboardShortcut("p", modifiers: [.command, .shift])

                    Button("") {
                        if let id = store.selectedTaskID,
                           let task = store.tasks.first(where: { $0.id == id }),
                           task.status.isActive {
                            requestStatusChange(for: task, status: .done)
                        }
                    }
                    .keyboardShortcut("d", modifiers: [.command, .shift])
                }
                .opacity(0)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
            }

            if showingCommandPalette {
                CommandPaletteView(
                    store: store,
                    viewMode: Binding(
                        get: { viewMode },
                        set: { setViewMode($0, animated: false) }
                    ),
                    isPresented: $showingCommandPalette,
                    onOpenNewTask: {
                        newStatus = .waiting
                        showingNewTaskSheet = true
                    },
                    onPingSelected: {
                        if let id = store.selectedTaskID,
                           let task = store.tasks.first(where: { $0.id == id }),
                           task.status.isActive {
                            Task { await store.recordPing(taskID: id) }
                        }
                    },
                    onDoneSelected: {
                        if let id = store.selectedTaskID,
                           let task = store.tasks.first(where: { $0.id == id }),
                           task.status.isActive {
                            requestStatusChange(for: task, status: .done)
                        }
                    },
                    onNavigateToTask: { target in
                        navigateToTask(target)
                    }
                )
                .zIndex(50)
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
                req.onCommitted?()
                pendingDoneConfirmation = nil
                Task { await store.updateStatus(taskID: req.task.id, status: .done, note: req.note, includeSubtasks: false) }
            }
            Button("Закрыть вместе с подзадачами (\(req.openSubtaskCount))", role: .destructive) {
                req.onCommitted?()
                pendingDoneConfirmation = nil
                Task { await store.updateStatus(taskID: req.task.id, status: .done, note: req.note, includeSubtasks: true) }
            }
            Button("Отмена", role: .cancel) {
                pendingDoneConfirmation = nil
            }
        } message: { req in
            Text("У задачи «\(req.task.title)» ещё открыто подзадач: \(req.openSubtaskCount). Закрыть только её или сразу все подзадачи?")
        }
        .frame(minWidth: 1020, minHeight: 620)
    }

    private func requestStatusChange(
        for task: TaskItem,
        status: TaskStatus,
        note: String? = nil,
        onCommitted: (() -> Void)? = nil
    ) {
        if status == .done && task.status.isActive {
            let openCount = store.openSubtaskCount(of: task.id)
            if openCount > 0 {
                pendingDoneConfirmation = PendingDoneConfirmation(
                    task: task,
                    note: note,
                    onCommitted: onCommitted,
                    openSubtaskCount: openCount
                )
                return
            }
        }
        onCommitted?()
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
            if viewMode == .board {
                viewMode = .radar
            }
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
            Section("Радар") {
                ForEach(TaskFilter.allCases) { filter in
                    let isSelected = store.selectedFilter == filter
                    Button {
                        let select = {
                            store.selectedFilter = filter
                            if (filter == .waiting || filter == .blocked || filter == .done) && viewMode == .board {
                                setViewMode(.radar)
                            }
                        }
                        if reduceMotion {
                            select()
                        } else {
                            withAnimation(RadarMotion.pillSlide, select)
                        }
                    } label: {
                        HStack {
                            Label(filter.displayName, systemImage: iconName(for: filter))
                                .foregroundStyle(isSelected ? palette.activeBlue : .primary)
                            Spacer()
                            let count = countForFilter(filter)
                            if count > 0 {
                                Text("\(count)")
                                    .font(.caption.monospacedDigit().weight(.semibold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1)
                                    .background(
                                        filter == .overdue ? palette.urgentBadgeFill : palette.subtleSurface,
                                        in: Capsule()
                                    )
                                    .foregroundStyle(filter == .overdue ? .white : .secondary)
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 7)
                                    .fill(palette.activeBlue.opacity(0.15))
                                    .matchedGeometryEffect(id: "sidebarFilterPill", in: sidebarNamespace)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 1, leading: 6, bottom: 1, trailing: 6))
                }
            }

            if !store.distinctAssignees.isEmpty {
                Section("Ответственные") {
                    Button {
                        let select = { store.selectedAssignee = nil }
                        if reduceMotion { select() } else { withAnimation(RadarMotion.pillSlide, select) }
                    } label: {
                        HStack {
                            Text("Все")
                                .foregroundStyle(store.selectedAssignee == nil ? palette.activeBlue : .primary)
                            Spacer()
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background {
                            if store.selectedAssignee == nil {
                                RoundedRectangle(cornerRadius: 7)
                                    .fill(palette.activeBlue.opacity(0.15))
                                    .matchedGeometryEffect(id: "sidebarAssigneePill", in: sidebarNamespace)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 1, leading: 6, bottom: 1, trailing: 6))

                    ForEach(store.distinctAssignees, id: \.self) { assignee in
                        let isAssigneeSelected = store.selectedAssignee == assignee
                        Button {
                            let select = { store.selectedAssignee = assignee }
                            if reduceMotion { select() } else { withAnimation(RadarMotion.pillSlide, select) }
                        } label: {
                            HStack {
                                AssigneeAvatarPill(name: assignee, compact: true)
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
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background {
                                if isAssigneeSelected {
                                    RoundedRectangle(cornerRadius: 7)
                                        .fill(palette.activeBlue.opacity(0.15))
                                        .matchedGeometryEffect(id: "sidebarAssigneePill", in: sidebarNamespace)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 1, leading: 6, bottom: 1, trailing: 6))
                    }
                }
            }
        }
        .listStyle(.sidebar)
    }

    private var workspaceContentColumn: some View {
        VStack(spacing: 0) {
            PulseHeaderBar(store: store) {
                showingCommandPalette = true
            }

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

            Group {
                if viewMode == .board {
                    KanbanBoardView(
                        store: store,
                        onRequestStatusChange: { task, newStatus in
                            requestStatusChange(for: task, status: newStatus)
                        },
                        onPing: { task in
                            Task { await store.recordPing(taskID: task.id) }
                        },
                        onAddTaskInStatus: { status in
                            newStatus = status
                            showingNewTaskSheet = true
                        }
                    )
                    .transition(reduceMotion ? .identity : .opacity.combined(with: .scale(scale: 0.985)))
                } else {
                    radarListContent
                        .transition(reduceMotion ? .identity : .opacity.combined(with: .scale(scale: 0.985)))
                }
            }
        }
        .navigationTitle(viewMode == .board ? "Доска по статусам" : store.selectedFilter.displayName)
    }

    @ViewBuilder
    private var radarListContent: some View {
        let rows = store.visibleTreeRows(collapsedParentIDs: collapsedParentIDs)
        if rows.isEmpty {
            VStack(spacing: 14) {
                OrbitPulseLogoMark(size: 48, animated: true)
                Text("Нет задач")
                    .font(.title3.weight(.semibold))
                Text("Нажмите ⌘N, ⌘K или ⌥Space из любого окна, чтобы быстро добавить задачу.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 320)
                Button("Добавить задачу") {
                    newStatus = .waiting
                    showingNewTaskSheet = true
                }
                .buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(palette.canvasBackground)
        } else {
            List(selection: $store.selectedTaskID) {
                ForEach(rows) { row in
                    TaskRowView(
                        row: row,
                        now: store.now,
                        isSelected: store.selectedTaskID == row.task.id,
                        isCollapsed: collapsedParentIDs.contains(row.task.id),
                        onToggleCollapse: {
                            let toggle = {
                                if collapsedParentIDs.contains(row.task.id) {
                                    collapsedParentIDs.remove(row.task.id)
                                } else {
                                    collapsedParentIDs.insert(row.task.id)
                                }
                            }
                            if reduceMotion {
                                toggle()
                            } else {
                                withAnimation(.spring(response: 0.24, dampingFraction: 1.0), toggle)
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
            .scrollContentBackground(.hidden)
            .background(palette.canvasBackground)
        }
    }

    @ViewBuilder
    private var detailColumn: some View {
        if let selectedID = store.selectedTaskID,
           let task = store.tasks.first(where: { $0.id == selectedID }) {
            TaskDetailInspectorView(
                store: store,
                task: task,
                onRequestStatusChange: { newStatus, note, onCommitted in
                    requestStatusChange(for: task, status: newStatus, note: note, onCommitted: onCommitted)
                },
                onNavigateToTask: { target in
                    navigateToTask(target)
                }
            )
            .id(task.id)
        } else {
            VStack(spacing: 12) {
                OrbitPulseLogoMark(size: 42, animated: true)
                Text("Выберите задачу")
                    .font(.headline)
                Text("Нажмите ⌘K для быстрого перехода, ⌘⇧P для пинга или кликните по задаче.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 260)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(palette.canvasBackground)
        }
    }

    private var newTaskSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Новая рабочая задача")
                .font(.headline)

            ExpandingTextInput(
                placeholder: "Что нужно сделать или проконтролировать",
                text: $newTitle,
                minLines: 3,
                maxLines: 10,
                font: .body
            )

            HStack {
                ExpandingTextInput(
                    placeholder: "Кого пинать (напр. ЮНУ)",
                    text: $newAssignee,
                    minLines: 1,
                    maxLines: 2,
                    font: .callout
                )
                ExpandingTextInput(
                    placeholder: "Проект / контекст",
                    text: $newProject,
                    minLines: 1,
                    maxLines: 2,
                    font: .callout
                )
            }

            if !store.distinctAssignees.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(store.distinctAssignees.prefix(6), id: \.self) { name in
                            Button {
                                newAssignee = name
                            } label: {
                                AssigneeAvatarPill(name: name, compact: true)
                            }
                            .buttonStyle(TactileButtonStyle())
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
        .frame(width: 520)
    }

    private func iconName(for filter: TaskFilter) -> String {
        switch filter {
        case .overdue: return "flame.fill"
        case .active: return "bolt.fill"
        case .waiting: return "hourglass"
        case .blocked: return "exclamationmark.octagon"
        case .done: return "checkmark.circle"
        }
    }

    private func countForFilter(_ filter: TaskFilter) -> Int {
        switch filter {
        case .overdue: return store.overdueCount
        case .active: return store.activeCount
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
    let onRequestStatusChange: (TaskStatus, String?, (() -> Void)?) -> Void
    let onNavigateToTask: (TaskItem) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var titleDraft: String
    @State private var assigneeDraft: String
    @State private var projectDraft: String
    @State private var pingNote = ""
    @State private var confirmDelete = false

    @State private var relationComposer: InlineRelationComposer?
    @State private var relationTitle = ""
    @State private var relationAssignee = ""
    @State private var pingFlash = false
    @State private var hoveredChainID: UUID?

    private var palette: RadarPalette { RadarPalette(scheme: colorScheme) }

    init(
        store: TaskStore,
        task: TaskItem,
        onRequestStatusChange: @escaping (TaskStatus, String?, (() -> Void)?) -> Void,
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
            candidate.status.isActive &&
            candidate.id != task.id &&
            candidate.id != task.parentTaskID &&
            store.canSetParent(candidate.id, for: task.id)
        }
    }

    private var continuationCandidates: [TaskItem] {
        store.tasks.filter { candidate in
            candidate.status.isActive &&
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
        .sorted { $0.status.isActive && !$1.status.isActive }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                nagBannerCard

                if store.previousTask(of: task) != nil || !continuations.isEmpty {
                    visualStageChain
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("Детали задачи")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                    ExpandingTextInput(
                        placeholder: "Название задачи",
                        text: $titleDraft,
                        minLines: 3,
                        maxLines: 16,
                        font: .body
                    )

                    HStack(alignment: .top) {
                        ExpandingTextInput(
                            placeholder: "Кого пинать",
                            text: $assigneeDraft,
                            minLines: 1,
                            maxLines: 3,
                            font: .callout
                        )
                        ExpandingTextInput(
                            placeholder: "Проект",
                            text: $projectDraft,
                            minLines: 1,
                            maxLines: 3,
                            font: .callout
                        )
                    }

                    if !store.distinctAssignees.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(store.distinctAssignees.prefix(6), id: \.self) { name in
                                    Button {
                                        assigneeDraft = name
                                    } label: {
                                        AssigneeAvatarPill(name: name, compact: true)
                                    }
                                    .buttonStyle(TactileButtonStyle())
                                }
                            }
                        }
                    }

                    HStack {
                        Picker("Статус", selection: Binding(
                            get: { task.status },
                            set: { newStatus in
                                guard newStatus != task.status else { return }
                                onRequestStatusChange(newStatus, nil, nil)
                            }
                        )) {
                            ForEach(TaskStatus.allCases) { status in
                                Text(status.displayName).tag(status)
                            }
                        }

                        if hasUnsavedDetails {
                            Button("Сохранить поля") {
                                let trimmedTitle = titleDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !trimmedTitle.isEmpty else { return }
                                let trimmedAssignee = assigneeDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                                let trimmedProject = projectDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                                titleDraft = trimmedTitle
                                assigneeDraft = trimmedAssignee
                                projectDraft = trimmedProject
                                Task {
                                    await store.updateDetails(
                                        taskID: task.id,
                                        title: trimmedTitle,
                                        assignee: trimmedAssignee,
                                        project: trimmedProject
                                    )
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .disabled(titleDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                }

                Divider()

                if task.status.isActive {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Зафиксировать пинг или апдейт (сбросит 4ч таймер)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)

                        ExpandingTextInput(
                            placeholder: "Например: Написал ЮНУ в ТГ, смотрят логи",
                            text: $pingNote,
                            minLines: 2,
                            maxLines: 8,
                            font: .body
                        )

                        HStack {
                            Button {
                                let note = pingNote
                                pingNote = ""
                                Task { await store.recordPing(taskID: task.id, note: note) }
                            } label: {
                                Label("Пнул / Апдейт", systemImage: "bell.and.waves.left.and.right")
                            }
                            .buttonStyle(.borderedProminent)
                            .keyboardShortcut(.return, modifiers: .command)

                            Button("Выполнено") {
                                let note = pingNote
                                onRequestStatusChange(.done, note.isEmpty ? nil : note) {
                                    pingNote = ""
                                }
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                } else {
                    HStack {
                        Text("Задача выполнена")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Вернуть в работу") {
                            onRequestStatusChange(.inProgress, nil, nil)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }

                Divider()

                relationsSection

                Divider()

                VStack(alignment: .leading, spacing: 8) {
                    Text("История обновлений")
                        .font(.caption.weight(.semibold))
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
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 2)
                        .transition(reduceMotion ? .identity : .move(edge: .top).combined(with: .opacity))
                    }
                }
                .animation(reduceMotion ? nil : RadarMotion.uiSpring, value: task.updates.count)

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
        .background(palette.canvasBackground)
        .confirmationDialog("Удалить задачу?", isPresented: $confirmDelete) {
            Button("Удалить", role: .destructive) {
                Task { await store.deleteTask(taskID: task.id) }
            }
            Button("Отмена", role: .cancel) {}
        }
    }

    private var visualStageChain: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("ЦЕПОЧКА ЭТАПОВ")
                .font(.caption2.weight(.bold))
                .foregroundStyle(.secondary)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    if let prev = store.previousTask(of: task) {
                        Button {
                            onNavigateToTask(prev)
                        } label: {
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(palette.urgencyColor(for: prev, at: store.now))
                                    .frame(width: 6, height: 6)
                                Text(prev.title)
                                    .lineLimit(1)
                            }
                            .font(.caption)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(palette.subtleSurface, in: RoundedRectangle(cornerRadius: 7))
                            .overlay(RoundedRectangle(cornerRadius: 7).stroke(palette.hairlineBorder, lineWidth: 1))
                        }
                        .buttonStyle(TactileButtonStyle())
                        .scaleEffect(hoveredChainID == prev.id && !reduceMotion ? 1.03 : 1.0)
                        .animation(reduceMotion ? nil : RadarMotion.snappyEaseOut, value: hoveredChainID)
                        .onHover { hovering in
                            hoveredChainID = hovering ? prev.id : (hoveredChainID == prev.id ? nil : hoveredChainID)
                        }
                        .frame(maxWidth: 150)

                        Image(systemName: "arrow.right")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }

                    Text(task.title)
                        .lineLimit(1)
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(palette.activeBlue.opacity(0.16), in: RoundedRectangle(cornerRadius: 7))
                        .overlay(RoundedRectangle(cornerRadius: 7).stroke(palette.activeBlue.opacity(0.5), lineWidth: 1))
                        .foregroundStyle(palette.activeBlue)
                        .frame(maxWidth: 170)

                    ForEach(continuations) { next in
                        Image(systemName: "arrow.right")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)

                        Button {
                            onNavigateToTask(next)
                        } label: {
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(palette.urgencyColor(for: next, at: store.now))
                                    .frame(width: 6, height: 6)
                                Text(next.title)
                                    .lineLimit(1)
                            }
                            .font(.caption)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(palette.subtleSurface, in: RoundedRectangle(cornerRadius: 7))
                            .overlay(RoundedRectangle(cornerRadius: 7).stroke(palette.hairlineBorder, lineWidth: 1))
                        }
                        .buttonStyle(TactileButtonStyle())
                        .scaleEffect(hoveredChainID == next.id && !reduceMotion ? 1.03 : 1.0)
                        .animation(reduceMotion ? nil : RadarMotion.snappyEaseOut, value: hoveredChainID)
                        .onHover { hovering in
                            hoveredChainID = hovering ? next.id : (hoveredChainID == next.id ? nil : hoveredChainID)
                        }
                        .frame(maxWidth: 150)
                    }
                }
            }
            .padding(8)
            .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(palette.hairlineBorder, lineWidth: 1))
        }
    }

    private var relationsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Подзадачи и связи")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                Button {
                    let toggle = {
                        relationTitle = ""
                        relationAssignee = task.assignee
                        relationComposer = (relationComposer == .subtask) ? nil : .subtask
                    }
                    if reduceMotion { toggle() } else { withAnimation(.spring(response: 0.24, dampingFraction: 1.0), toggle) }
                } label: {
                    Label("+ Подзадача", systemImage: "list.bullet.indent")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    let toggle = {
                        relationTitle = ""
                        relationAssignee = task.assignee
                        relationComposer = (relationComposer == .continuation) ? nil : .continuation
                    }
                    if reduceMotion { toggle() } else { withAnimation(.spring(response: 0.24, dampingFraction: 1.0), toggle) }
                } label: {
                    Label("+ Продолжение", systemImage: "arrow.right.circle")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Menu("Связать…") {
                    if !continuationCandidates.isEmpty {
                        Menu("Связать продолжением задачу…") {
                            ForEach(continuationCandidates) { candidate in
                                Button(candidateLabel(candidate)) {
                                    Task { await store.linkContinuation(candidate.id, after: task.id) }
                                }
                            }
                        }
                    }

                    if !previousCandidates.isEmpty {
                        Menu("Сделать продолжением задачи…") {
                            ForEach(previousCandidates) { candidate in
                                Button(candidateLabel(candidate)) {
                                    Task { await store.linkContinuation(task.id, after: candidate.id) }
                                }
                            }
                        }
                    }

                    if !parentCandidates.isEmpty {
                        Menu("Сделать подзадачей для…") {
                            ForEach(parentCandidates) { candidate in
                                Button(candidateLabel(candidate)) {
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

                    ExpandingTextInput(
                        placeholder: composer == .subtask ? "Что сделать в подзадаче…" : "Что делаем следующим этапом…",
                        text: $relationTitle,
                        minLines: 2,
                        maxLines: 6,
                        font: .callout,
                        autoFocus: true
                    ) {
                        submitRelationComposer(composer)
                    }

                    HStack {
                        ExpandingTextInput(
                            placeholder: "Кого пинать",
                            text: $relationAssignee,
                            minLines: 1,
                            maxLines: 2,
                            font: .callout
                        ) {
                            submitRelationComposer(composer)
                        }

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
                .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(palette.hairlineBorder, lineWidth: 1))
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

    private func candidateLabel(_ task: TaskItem) -> String {
        let extras = [task.assignee, task.project].filter { !$0.isEmpty }.joined(separator: " · ")
        return extras.isEmpty ? task.title : "\(task.title) (\(extras))"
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
        let bannerAccent = pingFlash
            ? palette.doneGreen
            : (!task.status.isActive ? palette.doneGreen : (isOverdue ? palette.urgentRed : palette.activeBlue))

        return HStack(spacing: 12) {
            PingProgressRing(task: task, now: store.now, size: 22)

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
                        .foregroundStyle(palette.urgentRed)
                    Text("Уведомление повторяется каждые 4 часа до обновления")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("До следующего пинга \(formatDurationRu(remaining))")
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                    Text("Обновлялось \(formatDurationRu(silence)) назад")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
        }
        .padding(12)
        .background(bannerAccent.opacity(pingFlash ? 0.20 : 0.11), in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(bannerAccent.opacity(pingFlash ? 0.72 : 0.28), lineWidth: pingFlash ? 1.5 : 1)
        )
        .scaleEffect(pingFlash && !reduceMotion ? 1.015 : 1.0)
        .animation(reduceMotion ? nil : RadarMotion.bouncySpring, value: pingFlash)
        .onChange(of: task.lastUpdatedAt) { oldValue, newValue in
            guard newValue > oldValue else { return }
            pingFlash = true
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(480))
                pingFlash = false
            }
        }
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
