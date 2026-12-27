import Foundation
import SwiftUI

/// Everything the app knows about a subject. The code has no subject built in: swap this file and the planner,
/// guide, tutor and calendar follow. `Curriculum.json` is the default, `curricula/` holds the others that ship
/// with the app, and Settings can import more.
/// The format is documented in `docs/CURRICULUM_FORMAT.md`.
struct Curriculum: Codable {
    var version: Int
    var name: String                 // "AI Engineering"
    var shortName: String            // used where space is tight, such as calendar event titles
    var summary: String
    var lastReviewed: String
    var disclaimer: String?
    var goal: StudyGoal
    var sources: [StudySource]
    var infoPages: [InfoPage]?
    var sections: [CurriculumSection]

    // MARK: Lookup

    var allModules: [StudyModule] { sections.flatMap { $0.units.flatMap(\.modules) } }

    func module(_ id: String) -> StudyModule? { moduleIndex[id] }

    func section(_ id: String) -> CurriculumSection? { sections.first { $0.id == id } }

    func section(forModule id: String) -> CurriculumSection? {
        guard let prefix = id.split(separator: ".").first else { return nil }
        return section(String(prefix))
    }

    func source(_ id: String) -> StudySource? { sources.first { $0.id == id } }

    /// Every module with a role, in curriculum order.
    func modules(role: ModuleRole) -> [StudyModule] { allModules.filter { $0.activeRole == role } }

    /// The module that drives a one-of-a-kind session, such as the checkpoint. Nil means the plan leaves that phase out.
    func module(role: ModuleRole) -> StudyModule? { modules(role: role).first }

    /// The repeatable practice module for a section, if it has one.
    func practiceModule(in sectionID: String) -> StudyModule? {
        section(sectionID)?.modules.first { $0.activeRole == .practice }
    }

    /// Modules that teach something, weighted sections first. Projects, checkpoints and practice are scheduled separately.
    var learningModules: [StudyModule] {
        let teaches = { (s: CurriculumSection) in s.modules.filter { $0.activeRole == .learn && $0.tier != .activity } }
        return sections.filter { $0.weight > 0 }.flatMap(teaches) + sections.filter { $0.weight <= 0 }.flatMap(teaches)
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

// MARK: - Loading, importing and checking

extension Curriculum {
    /// The active curriculum: the one chosen in setup or Settings, otherwise the first bundled one.
    /// Written only from the main thread, by `install` and `select`.
    nonisolated(unsafe) private(set) static var shared: Curriculum = {
        if let choice = choices.first(where: { $0.id == selectedID }) { return choice.curriculum }
        do { return try loadBundled() } catch { fatalError("Curriculum.json failed to load: \(error)") }
    }()

    /// A curriculum the user can pick: one that comes with the app, or the last one they imported.
    struct Choice: Identifiable {
        let id: String
        let curriculum: Curriculum
    }

    /// File names of the curricula that come with the app. The first is the default.
    static let bundledIDs = ["Curriculum", "LSAT"]
    private static let importedID = "imported"
    private static let selectionKey = "selectedCurriculum"

    private static let bundled: [Choice] = bundledIDs.compactMap { id in
        (try? loadBundled(id)).map { Choice(id: id, curriculum: $0) }
    }

    static var choices: [Choice] {
        guard let data = try? Data(contentsOf: importedURL), let imported = try? decode(data) else { return bundled }
        return bundled + [Choice(id: importedID, curriculum: imported)]
    }

    static var selectedID: String {
        if let id = AppPrefs.store.string(forKey: selectionKey) { return id }
        // Before there was a choice, an imported file was always the active one.
        return FileManager.default.fileExists(atPath: importedURL.path) ? importedID : bundledIDs[0]
    }

    private static var importedURL: URL { URL.applicationSupportDirectory.appending(path: "ImportedCurriculum.json") }

    static func loadBundled(_ id: String = bundledIDs[0], bundle: Bundle = .main) throws -> Curriculum {
        let bundles = [bundle, Bundle(for: BundleToken.self)]
        guard let url = bundles.lazy.compactMap({ $0.url(forResource: id, withExtension: "json") }).first else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try decode(Data(contentsOf: url))
    }

    /// Decodes a curriculum and rejects one the planner couldn't use.
    static func decode(_ data: Data) throws -> Curriculum {
        let curriculum = try JSONDecoder().decode(Curriculum.self, from: data)
        let problems = curriculum.problems()
        guard problems.isEmpty else { throw CurriculumError.invalid(problems) }
        return curriculum
    }

    /// Reads and checks a file the user picked, without changing anything yet.
    static func read(from url: URL) throws -> Curriculum {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        return try decode(Data(contentsOf: url))
    }

    /// Saves an imported curriculum, replacing any earlier import, and makes it the active one.
    static func install(_ curriculum: Curriculum) throws {
        try FileManager.default.createDirectory(at: URL.applicationSupportDirectory, withIntermediateDirectories: true)
        try JSONEncoder().encode(curriculum).write(to: importedURL, options: .atomic)
        select(Choice(id: importedID, curriculum: curriculum))
    }

    /// Makes `choice` the active curriculum. The caller resets any existing plan, because module IDs won't match.
    static func select(_ choice: Choice) {
        AppPrefs.store.set(choice.id, forKey: selectionKey)
        shared = choice.curriculum
    }

    /// Mistakes that would break planning, in words the person editing the file can act on.
    func problems() -> [String] {
        var found: [String] = []
        let sectionIDs = sections.map(\.id)
        if Set(sectionIDs).count != sectionIDs.count { found.append("Two sections share an id.") }
        if !sections.contains(where: { $0.weight > 0 }) { found.append("At least one section needs a weight above 0.") }
        if !learningModules.contains(where: { $0.tier == .core && (section($0.sectionID)?.weight ?? 0) > 0 }) {
            found.append("At least one weighted section needs a core module to learn.")
        }
        var seen = Set<String>()
        for section in sections {
            for m in section.modules {
                if !seen.insert(m.id).inserted { found.append("The module id \"\(m.id)\" is used twice.") }
                if m.sectionID != section.id { found.append("The module id \"\(m.id)\" must start with \"\(section.id).\"") }
                if m.minutes <= 0 { found.append("\"\(m.id)\" needs minutes above 0.") }
                for r in m.resources ?? [] where r.url != nil && r.link == nil {
                    found.append("\"\(m.id)\" has a link that isn't a web address, \"\(r.url ?? "")\".")
                }
                for s in m.sources where source(s) == nil { found.append("\"\(m.id)\" lists an unknown source, \"\(s)\".") }
            }
        }
        return found
    }
}

enum CurriculumError: LocalizedError {
    case invalid([String])

    var errorDescription: String? {
        switch self {
        case .invalid(let problems):
            let more = problems.count > 3 ? "\n…and \(problems.count - 3) more." : ""
            return "This curriculum can't be used yet:\n" + problems.prefix(3).joined(separator: "\n") + more
        }
    }
}

private final class BundleToken {}

// MARK: - Parts of a curriculum

/// What the plan works back from: an exam, an interview, a certification or a date you pick.
struct StudyGoal: Codable, Hashable {
    /// Completes "42 days to …", such as "your exam" or "your interview goal".
    var name: String
    /// Label for the day itself, such as "Exam day".
    var dayTitle: String
    var dateNote: String?
    /// Optional fixed dates to offer in the picker.
    var dates: [GoalDate]?
}

struct GoalDate: Codable, Identifiable, Hashable {
    var date: String                 // yyyy-MM-dd
    var label: String
    var note: String
    var id: String { date }

    var value: Date? {
        Curriculum.dayFormatter.date(from: date).flatMap {
            Calendar.current.date(bySettingHour: 8, minute: 30, second: 0, of: $0)
        }
    }
}

struct StudySource: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var kind: String                 // any heading: "Book", "Course", "Paper"…
    var url: String?
    var note: String
}

/// A page of background notes shown in the study guide.
struct InfoPage: Codable, Identifiable, Hashable {
    var title: String
    var subtitle: String
    var symbol: String
    var items: [String]
    var id: String { title }
}

struct CurriculumSection: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var shortName: String
    var symbol: String
    var color: String?               // "#5C59F2"; a palette colour is used when missing
    /// Share of the goal, 0...1. Sections above 0 are interleaved in proportion to it.
    var weight: Double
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

/// How the planner uses a module. Leave it out for ordinary topics.
enum ModuleRole: String, Codable, CaseIterable {
    case learn               // a topic, studied once and brought back if it's shaky
    case practice            // a repeatable drill for its section
    case project             // something you make: an essay, a design, a build
    case checkpoint          // a repeatable full test of yourself: a practice exam, a mock interview
    case checkpointReview    // going over the last checkpoint
    case wrapUp              // light final preparation
}

/// Something to learn a topic from: one video, article, book chapter or practice set.
struct LearningResource: Codable, Hashable {
    enum Kind: String, Codable, CaseIterable {
        case watch, read, book, practice

        var symbol: String {
            switch self {
            case .watch: "play.rectangle.fill"
            case .read: "doc.text"
            case .book: "book.closed.fill"
            case .practice: "pencil.and.list.clipboard"
            }
        }
    }

    var kind: Kind
    var title: String
    var by: String?
    var url: String?
    var minutes: Int?
    var note: String?

    /// Only web links are opened, because a curriculum can come from anywhere.
    var link: URL? {
        guard let url = url.flatMap(URL.init(string:)), let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme), url.host() != nil else { return nil }
        return url
    }

    /// "Andrej Karpathy · 2 hr 26 min"
    var detail: String {
        let length = minutes.map { $0 < 60 ? "\($0) min" : "\($0 / 60) hr" + ($0 % 60 == 0 ? "" : " \($0 % 60) min") }
        return [by, length].compactMap { $0 }.joined(separator: " · ")
    }
}

struct StudyModule: Codable, Identifiable, Hashable {
    var id: String
    var title: String
    var summary: String
    var tier: ModuleTier
    var role: ModuleRole?
    var minutes: Int
    var weight: Int
    var frequency: String?
    var concepts: [String]
    var strategies: [String]
    var traps: [String]
    var drill: String
    var sources: [String]
    /// What to learn it from, best starting point first.
    var resources: [LearningResource]?

    var activeRole: ModuleRole { role ?? .learn }
    var isRepeatable: Bool { [.practice, .checkpoint, .checkpointReview].contains(activeRole) }
    var sectionID: String { String(id.split(separator: ".").first ?? "") }
}

// MARK: - Visual identity per section

enum SectionStyle {
    /// Used in section order when the curriculum doesn't set a colour.
    static let palette: [Color] = [
        Color(red: 0.36, green: 0.35, blue: 0.95),      // indigo
        Color(red: 0.05, green: 0.62, blue: 0.62),      // teal
        Color(red: 0.93, green: 0.55, blue: 0.13),      // amber
        Color(red: 0.90, green: 0.27, blue: 0.36),      // rose
        Color(red: 0.23, green: 0.60, blue: 0.33),      // green
        Color(red: 0.62, green: 0.33, blue: 0.80)       // purple
    ]

    static func color(_ sectionID: String) -> Color {
        guard let index = Curriculum.shared.sections.firstIndex(where: { $0.id == sectionID }) else { return .brand }
        return Curriculum.shared.sections[index].color.flatMap(parse) ?? palette[index % palette.count]
    }

    private static func parse(_ hex: String) -> Color? {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard digits.count == 6, let v = UInt32(digits, radix: 16) else { return nil }
        return Color(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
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
