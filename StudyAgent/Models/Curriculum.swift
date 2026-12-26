import Foundation
import SwiftUI

/// The LSAT corpus bundled as `LSATCurriculum.json`. This is the app's single source of truth for
/// test structure, Canada notes and the study modules the planner schedules.
struct Curriculum: Codable {
    var version: Int
    var lastReviewed: String
    var disclaimer: String
    var sources: [StudySource]
    var formats: [ExamFormat]
    var scoring: [String]
    var writing: WritingInfo
    var canada: [String]
    var testDates: [OfficialTestDate]
    var sections: [CurriculumSection]

    // MARK: Loading

    static let shared: Curriculum = {
        do { return try load() } catch { fatalError("LSATCurriculum.json failed to load: \(error)") }
    }()

    static func load(bundle: Bundle = .main) throws -> Curriculum {
        let bundles = [bundle, Bundle(for: BundleToken.self)]
        guard let url = bundles.lazy.compactMap({ $0.url(forResource: "LSATCurriculum", withExtension: "json") }).first else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try JSONDecoder().decode(Curriculum.self, from: Data(contentsOf: url))
    }

    // MARK: Lookup

    var allModules: [StudyModule] { sections.flatMap { $0.units.flatMap(\.modules) } }

    func module(_ id: String) -> StudyModule? { moduleIndex[id] }

    func section(_ id: String) -> CurriculumSection? { sections.first { $0.id == id } }

    func section(forModule id: String) -> CurriculumSection? {
        guard let prefix = id.split(separator: ".").first else { return nil }
        return section(String(prefix))
    }

    func source(_ id: String) -> StudySource? { sources.first { $0.id == id } }

    /// Modules that teach a skill (LR and RC), in curriculum order. Writing and test activities are scheduled separately.
    var learningModules: [StudyModule] {
        sections.filter { $0.examWeight > 0 }.flatMap { $0.units.flatMap(\.modules) }.filter { !$0.isRepeatable }
            + [module("test.mindset")].compactMap { $0 }
    }

    /// The format that applies on a test date.
    func format(for testDate: Date) -> ExamFormat? {
        let day = Self.dayFormatter.string(from: testDate)
        return formats.first { day >= $0.validFrom && ($0.validThrough.map { day <= $0 } ?? true) } ?? formats.last
    }

    private var moduleIndex: [String: StudyModule] {
        Dictionary(allModules.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    }

    static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
}

private final class BundleToken {}

struct StudySource: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var kind: String
    var url: String?
    var note: String
}

struct ExamFormat: Codable, Identifiable {
    struct Section: Codable, Hashable {
        var name: String
        var minutes: Int
        var questions: String
        var scored: Bool
    }
    var id: String
    var name: String
    var validFrom: String
    var validThrough: String?
    var summary: String
    var sections: [Section]
    var breaks: String
    var totalMinutes: Int
    var notes: [String]
}

struct WritingInfo: Codable {
    var name: String
    var summary: String
}

struct OfficialTestDate: Codable, Identifiable, Hashable {
    var date: String
    var label: String
    var note: String
    var id: String { date }

    var value: Date? {
        Curriculum.dayFormatter.date(from: date).flatMap {
            Calendar.current.date(bySettingHour: 8, minute: 30, second: 0, of: $0)
        }
    }
}

struct CurriculumSection: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var shortName: String
    var symbol: String
    var examWeight: Double
    var summary: String
    var units: [CurriculumUnit]

    var modules: [StudyModule] { units.flatMap(\.modules) }
}

struct CurriculumUnit: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var summary: String
    var modules: [StudyModule]
}

enum ModuleTier: String, Codable, CaseIterable, Comparable {
    case core, extended, deep, activity

    var title: String {
        switch self {
        case .core: "Core"
        case .extended: "Extended"
        case .deep: "Deep dive"
        case .activity: "Activity"
        }
    }

    private var rank: Int { [.core: 0, .extended: 1, .deep: 2, .activity: 3][self] ?? 3 }
    static func < (a: ModuleTier, b: ModuleTier) -> Bool { a.rank < b.rank }
}

struct StudyModule: Codable, Identifiable, Hashable {
    var id: String
    var title: String
    var summary: String
    var tier: ModuleTier
    var minutes: Int
    var weight: Int
    var frequency: String?
    var repeatable: Bool?
    var concepts: [String]
    var strategies: [String]
    var traps: [String]
    var drill: String
    var sources: [String]

    var isRepeatable: Bool { repeatable ?? false }
    var sectionID: String { String(id.split(separator: ".").first ?? "") }
}

// MARK: - Visual identity per section

enum SectionStyle {
    static func color(_ sectionID: String) -> Color {
        switch sectionID {
        case "lr": Color(red: 0.36, green: 0.35, blue: 0.95)      // indigo
        case "rc": Color(red: 0.05, green: 0.62, blue: 0.62)      // teal
        case "aw": Color(red: 0.93, green: 0.55, blue: 0.13)      // amber
        case "test": Color(red: 0.90, green: 0.27, blue: 0.36)    // rose
        default: .gray
        }
    }

    static func gradient(_ sectionID: String) -> LinearGradient {
        let base = color(sectionID)
        return LinearGradient(colors: [base, base.blended(with: .black, by: 0.25)],
                              startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    static func symbol(_ sectionID: String) -> String {
        Curriculum.shared.section(sectionID)?.symbol ?? "book"
    }
}

private extension Color {
    func blended(with other: Color, by amount: Double) -> Color {
        #if os(iOS)
        let a = UIColor(self), b = UIColor(other)
        var (r1, g1, b1, a1): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        var (r2, g2, b2, a2): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        a.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        b.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        #else
        let a = NSColor(self).usingColorSpace(.sRGB) ?? .gray, b = NSColor(other).usingColorSpace(.sRGB) ?? .black
        let (r1, g1, b1) = (a.redComponent, a.greenComponent, a.blueComponent)
        let (r2, g2, b2) = (b.redComponent, b.greenComponent, b.blueComponent)
        #endif
        let t = CGFloat(amount)
        return Color(red: r1 + (r2 - r1) * t, green: g1 + (g2 - g1) * t, blue: b1 + (b2 - b1) * t)
    }
}
