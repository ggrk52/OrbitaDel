import Foundation
import Testing
@testable import NudgeOrbitCore

@Test func overdueAndNextNagCalculations() {
    let base = Date(timeIntervalSince1970: 1_700_000_000)
    var task = TaskItem(
        title: "Разобраться с ЮНУ по API",
        assignee: "ЮНУ",
        project: "Заказы",
        status: .waiting,
        createdAt: base,
        lastUpdatedAt: base
    )

    #expect(task.isOverdue(at: base.addingTimeInterval(14_399)) == false)
    #expect(task.isOverdue(at: base.addingTimeInterval(14_400)) == true)
    #expect(task.nextScheduledNagDate() == base.addingTimeInterval(14_400))
    #expect(task.isCatchUpDue(at: base.addingTimeInterval(14_400)) == true)

    task.lastNotifiedAt = base.addingTimeInterval(14_500)
    #expect(task.nextScheduledNagDate() == base.addingTimeInterval(14_500 + 14_400))
    #expect(task.isCatchUpDue(at: base.addingTimeInterval(14_500 + 60)) == false)

    task.status = .done
    task.completedAt = base.addingTimeInterval(15_000)
    #expect(task.isOverdue(at: base.addingTimeInterval(50_000)) == false)
    #expect(task.nextScheduledNagDate() == nil)
    #expect(task.isCatchUpDue(at: base.addingTimeInterval(50_000)) == false)
}
