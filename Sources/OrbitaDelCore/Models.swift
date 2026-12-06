import Foundation

public let nagIntervalSeconds: TimeInterval = 14_400

public enum NagIntervalPreset: TimeInterval, CaseIterable, Identifiable, Sendable {
    case oneHour = 3_600
    case twoHours = 7_200
    case fourHours = 14_400
    case oneDay = 86_400

    public var id: TimeInterval { rawValue }

    public var shortLabel: String {
        switch self {
        case .oneHour: return "1ч"
        case .twoHours: return "2ч"
        case .fourHours: return "4ч"
        case .oneDay: return "1д"
        }
    }

    public var displayName: String {
        switch self {
        case .oneHour: return "Каждый 1 час"
        case .twoHours: return "Каждые 2 часа"
        case .fourHours: return "Каждые 4 часа"
        case .oneDay: return "Раз в сутки"
        }
    }
}

public struct QuietHoursConfig: Codable, Equatable, Sendable {
    public var isEnabled: Bool
    public var startHour: Int
    public var startMinute: Int
    public var endHour: Int
    public var endMinute: Int

    public init(
        isEnabled: Bool = false,
        startHour: Int = 22,
        startMinute: Int = 0,
        endHour: Int = 9,
        endMinute: Int = 0
    ) {
        self.isEnabled = isEnabled
        self.startHour = max(0, min(23, startHour))
        self.startMinute = max(0, min(59, startMinute))
        self.endHour = max(0, min(23, endHour))
        self.endMinute = max(0, min(59, endMinute))
    }

    public func isQuiet(at date: Date, calendar: Calendar = .current) -> Bool {
        guard isEnabled else { return false }
        let startTotal = startHour * 60 + startMinute
        let endTotal = endHour * 60 + endMinute
        guard startTotal != endTotal else { return false }

        let comps = calendar.dateComponents([.hour, .minute], from: date)
        let current = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
        if startTotal > endTotal {
            return current >= startTotal || current < endTotal
        } else {
            return current >= startTotal && current < endTotal
        }
    }

    public func nextActiveTime(after date: Date, calendar: Calendar = .current) -> Date {
        guard isQuiet(at: date, calendar: calendar) else { return date }
        let startTotal = startHour * 60 + startMinute
        let endTotal = endHour * 60 + endMinute
        let comps = calendar.dateComponents([.hour, .minute], from: date)
        let current = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)

        let dayStart = calendar.startOfDay(for: date)
        let todayEnd = calendar.date(bySettingHour: endHour, minute: endMinute, second: 0, of: dayStart)
            ?? dayStart.addingTimeInterval(TimeInterval(endTotal * 60))

        if startTotal > endTotal && current >= startTotal {
            let tomorrow = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86_400)
            return calendar.date(bySettingHour: endHour, minute: endMinute, second: 0, of: tomorrow)
                ?? todayEnd.addingTimeInterval(86_400)
        }
        return todayEnd
    }
}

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
    public var nagIntervalSecondsOverride: TimeInterval?
    public var snoozedUntil: Date?
    public var dueDate: Date?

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
        previousTaskID: UUID? = nil,
        nagIntervalSecondsOverride: TimeInterval? = nil,
        snoozedUntil: Date? = nil,
        dueDate: Date? = nil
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
        self.nagIntervalSecondsOverride = nagIntervalSecondsOverride
        self.snoozedUntil = snoozedUntil
        self.dueDate = dueDate
    }

    public var effectiveNagInterval: TimeInterval {
        max(60, nagIntervalSecondsOverride ?? nagIntervalSeconds)
    }

    public func isSnoozed(at now: Date) -> Bool {
        guard status.isActive, let snoozedUntil else { return false }
        return now < snoozedUntil
    }

    public func silenceDuration(at now: Date) -> TimeInterval {
        max(0, now.timeIntervalSince(lastUpdatedAt))
    }

    public func isOverdue(at now: Date) -> Bool {
        guard status.isActive, !isSnoozed(at: now) else { return false }
        return silenceDuration(at: now) >= effectiveNagInterval
    }

    public func isDueOverdue(at now: Date) -> Bool {
        guard status.isActive, let dueDate else { return false }
        return now >= dueDate
    }

    public var effectiveNagAnchor: Date {
        guard let lastNotifiedAt else { return lastUpdatedAt }
        return max(lastUpdatedAt, lastNotifiedAt)
    }

    public func nextScheduledNagDate() -> Date? {
        guard status.isActive else { return nil }
        let baseNext = effectiveNagAnchor.addingTimeInterval(effectiveNagInterval)
        if let snoozedUntil {
            return max(baseNext, snoozedUntil)
        }
        return baseNext
    }

    public func remainingUntilNextNag(at now: Date) -> TimeInterval {
        guard let next = nextScheduledNagDate() else { return 0 }
        return max(0, next.timeIntervalSince(now))
    }

    public func isCatchUpDue(at now: Date) -> Bool {
        guard let next = nextScheduledNagDate() else { return false }
        return now >= next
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

public enum TaskSummaryBuilder {
    public static func nextMorningDate(after now: Date, hour: Int = 10, calendar: Calendar = .current) -> Date {
        let dayStart = calendar.startOfDay(for: now)
        let todayMorning = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: dayStart)
            ?? dayStart.addingTimeInterval(TimeInterval(hour * 3600))
        if todayMorning.timeIntervalSince(now) >= 1800 {
            return todayMorning
        }
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86_400)
        return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: tomorrow)
            ?? todayMorning.addingTimeInterval(86_400)
    }

    public static func extractURLs(from text: String) -> [URL] {
        guard !text.isEmpty,
              let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return []
        }
        let cappedText = text.count > 8_192 ? String(text.prefix(8_192)) : text
        let range = NSRange(cappedText.startIndex..., in: cappedText)
        var seen: Set<String> = []
        var urls: [URL] = []
        detector.enumerateMatches(in: cappedText, options: [], range: range) { match, _, stop in
            guard urls.count < 20 else {
                stop.pointee = true
                return
            }
            guard let url = match?.url,
                  let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https",
                  url.user == nil,
                  url.password == nil,
                  let host = url.host(),
                  !host.isEmpty else {
                return
            }
            let absolute = url.absoluteString
            guard !absolute.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else {
                return
            }
            if seen.insert(absolute).inserted {
                urls.append(url)
            }
        }
        return urls
    }

    public static func buildPingSummary(
        tasks: [TaskItem],
        assignee: String?,
        now: Date
    ) -> String {
        let active = tasks.filter { $0.status.isActive }
        guard !active.isEmpty else { return "" }

        var lines: [String] = []
        if let assignee, !assignee.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            lines.append("Привет, \(assignee)! Апдейт по задачам (\(active.count)):")
        } else {
            lines.append("Статус по задачам (\(active.count)):")
        }

        for (index, task) in active.enumerated() {
            let silence = formatDurationRu(task.silenceDuration(at: now))
            var details: [String] = [task.status.displayName, "молчит \(silence)"]
            if assignee == nil || assignee?.isEmpty == true, !task.assignee.isEmpty {
                details.insert(task.assignee, at: 0)
            }
            if !task.project.isEmpty {
                details.append(task.project)
            }
            lines.append("\(index + 1). \(task.title) [\(details.joined(separator: " · "))]")
        }
        return lines.joined(separator: "\n")
    }
}
