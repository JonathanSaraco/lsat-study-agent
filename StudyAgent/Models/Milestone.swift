import Foundation
import SwiftData

enum MilestoneKind: String, Codable, CaseIterable {
    case learn          // learn one or more curriculum modules
    case practiceSet    // timed LR or RC set
    case diagnostic     // cold practice test at the start
    case fullTest       // full practice test
    case blindReview    // blind review of the previous test
    case writing        // Argumentative Writing
    case review         // spaced or adaptive review of a weak module
    case taper          // final light session

    var title: String {
        switch self {
        case .learn: "Learn"
        case .practiceSet: "Timed set"
        case .diagnostic: "Diagnostic"
        case .fullTest: "Practice test"
        case .blindReview: "Blind review"
        case .writing: "Writing"
        case .review: "Review"
        case .taper: "Taper"
        }
    }

    var symbol: String {
        switch self {
        case .learn: "lightbulb.max"
        case .practiceSet: "timer"
        case .diagnostic: "scope"
        case .fullTest: "stopwatch"
        case .blindReview: "eye.slash"
        case .writing: "pencil.line"
        case .review: "arrow.triangle.2.circlepath"
        case .taper: "leaf"
        }
    }
}

enum MilestoneStatus: String, Codable {
    case planned, completed, dropped
}

/// Confidence the user reports after a milestone. 1...4.
enum Confidence: Int, CaseIterable, Identifiable, Codable {
    case lost = 1, shaky, solid, mastered

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .lost: "Lost"
        case .shaky: "Shaky"
        case .solid: "Solid"
        case .mastered: "Nailed it"
        }
    }

    var symbol: String {
        switch self {
        case .lost: "cloud.rain"
        case .shaky: "cloud.sun"
        case .solid: "sun.max"
        case .mastered: "star.fill"
        }
    }
}

/// One scheduled study session in the plan.
@Model
final class Milestone {
    @Attribute(.unique) var id: UUID
    var date: Date
    var originalDate: Date
    var durationMinutes: Int
    var kindRaw: String
    var moduleIDs: [String]
    var title: String
    /// Higher is more important. Used to decide what to trim if skips push the plan past the test date.
    var priority: Int
    var statusRaw: String
    var confidence: Int?
    var completedAt: Date?
    var skipCount: Int
    var isExtra: Bool
    var calendarEventID: String?

    init(id: UUID = UUID(), date: Date, durationMinutes: Int, kind: MilestoneKind, moduleIDs: [String],
         title: String, priority: Int, isExtra: Bool = false) {
        self.id = id
        self.date = date
        self.originalDate = date
        self.durationMinutes = durationMinutes
        self.kindRaw = kind.rawValue
        self.moduleIDs = moduleIDs
        self.title = title
        self.priority = priority
        self.statusRaw = MilestoneStatus.planned.rawValue
        self.skipCount = 0
        self.isExtra = isExtra
    }

    var kind: MilestoneKind {
        get { MilestoneKind(rawValue: kindRaw) ?? .learn }
        set { kindRaw = newValue.rawValue }
    }

    var status: MilestoneStatus {
        get { MilestoneStatus(rawValue: statusRaw) ?? .planned }
        set { statusRaw = newValue.rawValue }
    }

    var endDate: Date { date.addingTimeInterval(Double(durationMinutes) * 60) }

    var confidenceLevel: Confidence? { confidence.flatMap(Confidence.init(rawValue:)) }

    /// The section that drives this milestone's colour and icon.
    var sectionID: String {
        switch kind {
        case .diagnostic, .fullTest, .blindReview, .taper: return "test"
        case .writing: return "aw"
        default: return moduleIDs.first.map { String($0.split(separator: ".").first ?? "test") } ?? "test"
        }
    }

    var modules: [StudyModule] { moduleIDs.compactMap { Curriculum.shared.module($0) } }

    /// Planned, in the past, and not reported yet.
    func needsCheckIn(now: Date = Date()) -> Bool {
        status == .planned && endDate < now
    }
}

/// Log of every skip, so Progress can show what was pushed and why.
@Model
final class SkipRecord {
    @Attribute(.unique) var id: UUID
    var skippedAt: Date
    var milestoneID: UUID
    var milestoneTitle: String
    var scheduledFor: Date
    var movedTo: Date?
    var reason: String

    init(milestone: Milestone, reason: String, movedTo: Date?) {
        id = UUID()
        skippedAt = Date()
        milestoneID = milestone.id
        milestoneTitle = milestone.title
        scheduledFor = milestone.date
        self.movedTo = movedTo
        self.reason = reason
    }
}

/// The user's latest confidence in a curriculum module.
@Model
final class ModuleProgress {
    @Attribute(.unique) var moduleID: String
    var confidence: Int
    var history: [Int]
    var lastStudied: Date
    var timesStudied: Int

    init(moduleID: String, confidence: Int, date: Date = Date()) {
        self.moduleID = moduleID
        self.confidence = confidence
        self.history = [confidence]
        self.lastStudied = date
        self.timesStudied = 1
    }
}
