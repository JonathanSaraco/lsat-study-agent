import SwiftUI
import SwiftData

struct GuideView: View {
    @Query private var progress: [ModuleProgress]
    @State private var search = ""
    private let curriculum = Curriculum.shared

    private var ratings: [String: Int] { Dictionary(progress.map { ($0.moduleID, $0.confidence) }, uniquingKeysWith: { a, _ in a }) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if search.isEmpty {
                        examCard
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 14)], spacing: 14) {
                            ForEach(curriculum.sections) { section in
                                NavigationLink { SectionDetailView(section: section) } label: {
                                    SectionCard(section: section, ratings: ratings)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        infoLinks
                    } else {
                        results
                    }
                }
                .pageColumn(900)
            }
            .background(Color.appBackground)
            .navigationTitle("Study Guide")
            .searchable(text: $search, prompt: "Search topics, traps, strategies")
        }
    }

    private var examCard: some View {
        let format = PlanSettings.load().flatMap { curriculum.format(for: $0.testDate) } ?? curriculum.formats.first
        return NavigationLink { ExamOverviewView() } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Your test").font(.caption.weight(.bold)).textCase(.uppercase).opacity(0.8)
                    Spacer()
                    Image(systemName: "chevron.right").opacity(0.7)
                }
                Text(format?.name ?? "The LSAT").font(.title2.bold())
                HStack(spacing: 8) {
                    ForEach(Array((format?.sections ?? []).enumerated()), id: \.offset) { _, s in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(!s.scored ? "Unscored" : s.name.hasPrefix("Logical") ? "LR" : s.name.hasPrefix("Reading") ? "RC" : s.name)
                                .font(.caption.weight(.semibold)).lineLimit(1)
                            Text("\(s.minutes) min").font(.caption2).opacity(0.8)
                        }
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.white.opacity(s.scored ? 0.2 : 0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
                Text("Scored 120–180 · Logical Reasoning ≈ 2/3 of your score · Reading Comprehension ≈ 1/3")
                    .font(.caption).opacity(0.85)
            }
            .foregroundStyle(.white)
            .padding(20)
            .background(LinearGradient(colors: [.brand, .brandDeep], startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var infoLinks: some View {
        VStack(spacing: 0) {
            NavigationLink { CanadaView() } label: { infoRow("Writing in Canada", "globe.americas.fill", "In-person testing, Quebec, score policies") }
            Divider().padding(.leading, 52)
            NavigationLink { SourcesView() } label: { infoRow("Where this comes from", "books.vertical", "Official materials and the best prep sources") }
        }
        .buttonStyle(.plain)
        .card(padding: 6)
    }

    private func infoRow(_ title: String, _ symbol: String, _ subtitle: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.title3).foregroundStyle(Color.brand).frame(width: 32)
            VStack(alignment: .leading) {
                Text(title).font(.headline)
                Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
        }
        .padding(10)
        .contentShape(Rectangle())
    }

    private var results: some View {
        let q = search.lowercased()
        let hits = curriculum.allModules.filter { m in
            ([m.title, m.summary, m.drill] + m.concepts + m.strategies + m.traps).contains { $0.lowercased().contains(q) }
        }
        return VStack(spacing: 0) {
            if hits.isEmpty { ContentUnavailableView.search(text: search) }
            ForEach(hits) { m in
                NavigationLink { ModuleDetailView(module: m) } label: { ModuleRow(module: m, rating: ratings[m.id]) }
                    .buttonStyle(.plain)
                if m.id != hits.last?.id { Divider().padding(.leading, 50) }
            }
        }
        .card(padding: 10)
    }
}

struct SectionCard: View {
    let section: CurriculumSection
    let ratings: [String: Int]

    var body: some View {
        let rated = section.modules.filter { ratings[$0.id] != nil }.count
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionBadge(sectionID: section.id, size: 44)
                Spacer()
                if section.examWeight > 0 {
                    Pill(text: "\(Int(section.examWeight * 100))% of score", color: SectionStyle.color(section.id))
                }
            }
            Text(section.name).font(.title3.bold())
            Text(section.summary).font(.callout).foregroundStyle(.secondary).lineLimit(3)
            HStack {
                Text("\(section.modules.count) topics · \(section.units.count) units").font(.caption).foregroundStyle(.secondary)
                Spacer()
                if rated > 0 { Text("\(rated) rated").font(.caption.weight(.semibold)).foregroundStyle(SectionStyle.color(section.id)) }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 190, alignment: .topLeading)
        .card()
    }
}

struct SectionDetailView: View {
    let section: CurriculumSection
    @Query private var progress: [ModuleProgress]

    var body: some View {
        let ratings = Dictionary(progress.map { ($0.moduleID, $0.confidence) }, uniquingKeysWith: { a, _ in a })
        List {
            Section { Text(section.summary).foregroundStyle(.secondary) }
            ForEach(section.units) { unit in
                Section {
                    ForEach(unit.modules) { m in
                        NavigationLink { ModuleDetailView(module: m) } label: { ModuleRow(module: m, rating: ratings[m.id]) }
                    }
                } header: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(unit.name).font(.headline).textCase(nil)
                        Text(unit.summary).font(.caption).textCase(nil)
                    }
                }
            }
        }
        .navigationTitle(section.name)
    }
}

struct ModuleRow: View {
    let module: StudyModule
    var rating: Int?

    var body: some View {
        HStack(spacing: 12) {
            SectionBadge(sectionID: module.sectionID, size: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(module.title).font(.body.weight(.medium))
                HStack(spacing: 6) {
                    Text(module.tier.title)
                    if let f = module.frequency { Text("· \(f)") }
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if let rating, let level = Confidence(rawValue: rating) {
                Image(systemName: level.symbol).foregroundStyle(ConfidenceStyle.color(rating))
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

struct ModuleDetailView: View {
    let module: StudyModule
    @Environment(AppRouter.self) private var router
    @Query private var progress: [ModuleProgress]
    @State private var studying = false

    var body: some View {
        let p = progress.first { $0.moduleID == module.id }
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ModuleContent(module: module)
                if let p {
                    HStack {
                        Text("Your confidence").font(.headline)
                        Spacer()
                        HStack(spacing: 4) {
                            ForEach(Array(p.history.suffix(8).enumerated()), id: \.offset) { _, v in
                                Circle().fill(ConfidenceStyle.color(v)).frame(width: 10, height: 10)
                            }
                        }
                        Text(Confidence(rawValue: p.confidence)?.title ?? "").font(.subheadline.weight(.semibold))
                            .foregroundStyle(ConfidenceStyle.color(p.confidence))
                    }
                    .card()
                }
                HStack {
                    Button { studying = true } label: { Label("Study now", systemImage: "play.fill").frame(maxWidth: .infinity) }
                        .buttonStyle(.borderedProminent).tint(SectionStyle.color(module.sectionID))
                    Button { router.askTutor(about: module.id) } label: { Label("Ask the tutor", systemImage: "bubble.left.and.text.bubble.right").frame(maxWidth: .infinity) }
                        .buttonStyle(.bordered)
                }
                .controlSize(.large)
            }
            .pageColumn(720)
        }
        .background(Color.appBackground)
        .navigationTitle(module.title)
        .inlineTitle()
        .sheet(isPresented: $studying) { ExtraSessionSheet(module: module) }
    }
}

/// The body of a module: summary, concepts, strategies, traps, drill and sources.
struct ModuleContent: View {
    let module: StudyModule

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                SectionBadge(sectionID: module.sectionID, size: 50)
                VStack(alignment: .leading, spacing: 6) {
                    Text(module.title).font(.title2.bold())
                    HStack {
                        Pill(text: module.tier.title, color: SectionStyle.color(module.sectionID))
                        Pill(text: "\(module.minutes) min", color: .secondary, symbol: "clock")
                        if let f = module.frequency { Pill(text: f, color: .secondary, symbol: "chart.bar") }
                    }
                }
            }
            Text(module.summary).font(.body)
            block("Key ideas", "lightbulb", module.concepts, .yellow)
            block("Strategies", "checkmark.seal", module.strategies, .green)
            block("Traps to avoid", "exclamationmark.triangle", module.traps, .orange)
            VStack(alignment: .leading, spacing: 8) {
                Label("This session's drill", systemImage: "figure.run").font(.headline).foregroundStyle(SectionStyle.color(module.sectionID))
                Text(module.drill)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
            let sources = module.sources.compactMap { Curriculum.shared.source($0) }
            if !sources.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Go deeper").font(.headline)
                    ForEach(sources) { s in
                        Text("**\(s.name)**. \(s.note)").font(.callout).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .card()
            }
        }
    }

    private func block(_ title: String, _ symbol: String, _ items: [String], _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: symbol).font(.headline).foregroundStyle(tint)
            ForEach(items, id: \.self) { item in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Circle().fill(tint.opacity(0.6)).frame(width: 5, height: 5).offset(y: -2)
                    Text(item)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

struct ExamOverviewView: View {
    private let c = Curriculum.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(c.formats) { format in
                    VStack(alignment: .leading, spacing: 10) {
                        Text(format.name).font(.title3.bold())
                        Text(format.summary).foregroundStyle(.secondary)
                        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                            ForEach(Array(format.sections.enumerated()), id: \.offset) { i, s in
                                GridRow {
                                    Text("\(i + 1)").font(.caption.bold()).foregroundStyle(.secondary)
                                    Text(s.name).font(.subheadline.weight(.medium))
                                    Text("\(s.minutes) min").font(.subheadline.monospacedDigit())
                                    Text(s.questions).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                        Label(format.breaks, systemImage: "cup.and.saucer").font(.callout)
                        ForEach(format.notes, id: \.self) { Text("• \($0)").font(.callout) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card()
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Scoring").font(.title3.bold())
                    ForEach(c.scoring, id: \.self) { Text("• \($0)").font(.callout) }
                }
                .frame(maxWidth: .infinity, alignment: .leading).card()
                VStack(alignment: .leading, spacing: 8) {
                    Text(c.writing.name).font(.title3.bold())
                    Text(c.writing.summary).font(.callout)
                }
                .frame(maxWidth: .infinity, alignment: .leading).card()
                Text(c.disclaimer).font(.footnote).foregroundStyle(.secondary)
            }
            .pageColumn()
        }
        .background(Color.appBackground)
        .navigationTitle("The LSAT")
    }
}

struct CanadaView: View {
    var body: some View {
        List {
            Section {
                ForEach(Curriculum.shared.canada, id: \.self) { Text($0) }
            } footer: {
                Text("Last reviewed \(Curriculum.shared.lastReviewed). Policies change, so confirm on lsac.org and each school's site.")
            }
        }
        .navigationTitle("Writing in Canada")
    }
}

struct SourcesView: View {
    var body: some View {
        List {
            Section {
                Text("The curriculum combines LSAC's official format with the question-type frameworks shared by the most-recommended prep sources. Only LSAC's LawHub has real LSAT questions, so every drill points you there.")
                    .foregroundStyle(.secondary)
            }
            ForEach(["Official", "Book", "Course"], id: \.self) { kind in
                Section(kind == "Official" ? "Official" : kind == "Book" ? "Books" : "Courses") {
                    ForEach(Curriculum.shared.sources.filter { $0.kind == kind }) { s in
                        VStack(alignment: .leading, spacing: 3) {
                            if let url = s.url.flatMap(URL.init(string:)) {
                                Link(s.name, destination: url).font(.headline)
                            } else {
                                Text(s.name).font(.headline)
                            }
                            Text(s.note).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle("Sources")
    }
}
