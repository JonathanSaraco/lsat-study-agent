import Foundation
import SwiftData
import SwiftUI

enum StudyTopic: String, CaseIterable, Codable, Hashable {
    case logicalReasoning, readingComprehension, timedSection, review

    /// One "cycle" of topics. Repeated and shuffled to fill the calendar.
    static let weeklyMix: [StudyTopic] = [
        .logicalReasoning, .logicalReasoning, .readingComprehension, .timedSection, .review
    ]

    var title: String {
        switch self {
        case .logicalReasoning: "Logical Reasoning"
        case .readingComprehension: "Reading Comprehension"
        case .timedSection: "Timed Practice Section"
        case .review: "Blind Review"
        }
    }

    var systemImage: String {
        switch self {
        case .logicalReasoning: "brain.head.profile"
        case .readingComprehension: "book"
        case .timedSection: "timer"
        case .review: "checkmark.magnifyingglass"
        }
    }

    var color: Color {
        switch self {
        case .logicalReasoning: .blue
        case .readingComprehension: .purple
        case .timedSection: .red
        case .review: .teal
        }
    }
}

enum SessionStatus: String, Codable {
    case planned, completed, skipped
}

@Model
final class StudySession {
    @Attribute(.unique) var id: UUID
    var date: Date
    var durationMinutes: Int
    var topicRaw: String
    var statusRaw: String
    var skipReason: String?
    var skippedAt: Date?

    init(id: UUID = UUID(), date: Date, durationMinutes: Int, topic: StudyTopic, status: SessionStatus = .planned) {
        self.id = id
        self.date = date
        self.durationMinutes = durationMinutes
        self.topicRaw = topic.rawValue
        self.statusRaw = status.rawValue
    }

    var topic: StudyTopic {
        get { StudyTopic(rawValue: topicRaw) ?? .logicalReasoning }
        set { topicRaw = newValue.rawValue }
    }

    var status: SessionStatus {
        get { SessionStatus(rawValue: statusRaw) ?? .planned }
        set { statusRaw = newValue.rawValue }
    }
}
