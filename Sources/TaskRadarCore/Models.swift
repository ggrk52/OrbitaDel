import Foundation

public let nagIntervalSeconds: TimeInterval = 14_400

public enum TaskStatus: String, Codable, CaseIterable, Identifiable, Sendable {
    case new
    case inProgress
    case waiting
    case blocked
    case done

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .new: return "Новая"
        case .inProgress: return "В работе"
        case .waiting: return "Ждём ответа"
        case .blocked: return "Зависла"
        case .done: return "Выполнено"
        }
    }

    public var isActive: Bool {
        self != .done
    }
}

public enum TaskUpdateKind: String, Codable, Sendable {
    case created
    case statusChanged
    case pinged
    case note
}

public struct TaskUpdateEntry: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let timestamp: Date
    public let kind: TaskUpdateKind
    public let summary: String

    public init(
        id: UUID = UUID(),
        timestamp: Date,
        kind: TaskUpdateKind,
        summary: String
    ) {
        self.id = id
        self.timestamp = timestamp
        self.kind = kind
        self.summary = summary
    }
}

public struct TaskItem: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var title: String
    public var assignee: String
    public var project: String
    public var status: TaskStatus
    public let createdAt: Date
    public var lastUpdatedAt: Date
    public var lastNotifiedAt: Date?
    public var completedAt: Date?
    public var updates: [TaskUpdateEntry]
    public var parentTaskID: UUID?
    public var previousTaskID: UUID?

    public init(
        id: UUID = UUID(),
        title: String,
        assignee: String = "",
        project: String = "",
        status: TaskStatus = .new,
        createdAt: Date = Date(),
        lastUpdatedAt: Date? = nil,
        lastNotifiedAt: Date? = nil,
        completedAt: Date? = nil,
        updates: [TaskUpdateEntry] = [],
        parentTaskID: UUID? = nil,
        previousTaskID: UUID? = nil
    ) {
        self.id = id
        self.title = title
        self.assignee = assignee
        self.project = project
        self.status = status
        self.createdAt = createdAt
        self.lastUpdatedAt = lastUpdatedAt ?? createdAt
        self.lastNotifiedAt = lastNotifiedAt
        self.completedAt = completedAt
        self.updates = updates
        self.parentTaskID = parentTaskID
        self.previousTaskID = previousTaskID
    }

    public func silenceDuration(at now: Date) -> TimeInterval {
        max(0, now.timeIntervalSince(lastUpdatedAt))
    }

    public func isOverdue(at now: Date) -> Bool {
        guard status.isActive else { return false }
        return silenceDuration(at: now) >= nagIntervalSeconds
    }

    public var effectiveNagAnchor: Date {
        guard let lastNotifiedAt else { return lastUpdatedAt }
        return max(lastUpdatedAt, lastNotifiedAt)
    }

    public func nextScheduledNagDate() -> Date? {
        guard status.isActive else { return nil }
        return effectiveNagAnchor.addingTimeInterval(nagIntervalSeconds)
    }

    public func isCatchUpDue(at now: Date) -> Bool {
        guard status.isActive else { return false }
        return now.timeIntervalSince(effectiveNagAnchor) >= nagIntervalSeconds
    }
}

public enum TaskFilter: String, CaseIterable, Identifiable, Sendable {
    case overdue
    case active
    case waiting
    case blocked
    case done

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .overdue: return "Пора пнуть"
        case .active: return "Все активные"
        case .waiting: return "Ждём ответа"
        case .blocked: return "Зависла"
        case .done: return "Выполнено"
        }
    }
}

public struct VisibleTaskRow: Identifiable, Equatable, Sendable {
    public var id: UUID { task.id }
    public let task: TaskItem
    public let depth: Int
    public let parentTitle: String?
    public let subtaskCount: Int
    public let openSubtaskCount: Int
    public let hasVisibleChildren: Bool
    public let previousTitle: String?
    public let continuationCount: Int

    public init(
        task: TaskItem,
        depth: Int,
        parentTitle: String?,
        subtaskCount: Int,
        openSubtaskCount: Int,
        hasVisibleChildren: Bool,
        previousTitle: String?,
        continuationCount: Int
    ) {
        self.task = task
        self.depth = depth
        self.parentTitle = parentTitle
        self.subtaskCount = subtaskCount
        self.openSubtaskCount = openSubtaskCount
        self.hasVisibleChildren = hasVisibleChildren
        self.previousTitle = previousTitle
        self.continuationCount = continuationCount
    }
}

public func formatDurationRu(_ interval: TimeInterval) -> String {
    let totalMinutes = max(0, Int(interval) / 60)
    let days = totalMinutes / (24 * 60)
    let hours = (totalMinutes % (24 * 60)) / 60
    let minutes = totalMinutes % 60

    if days > 0 {
        return "\(days)д \(hours)ч"
    }
    if hours > 0 {
        return "\(hours)ч \(minutes)м"
    }
    return "\(minutes)м"
}
