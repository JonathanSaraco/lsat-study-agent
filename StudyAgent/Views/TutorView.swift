import PhotosUI
import SwiftUI
import SwiftData

struct TutorView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppRouter.self) private var router
    @Query(sort: \TutorThread.updatedAt, order: .reverse) private var threads: [TutorThread]
    @AppStorage(AIKey.enabled) private var aiEnabled = false
    @State private var composing = false
    @State private var path: [UUID] = []

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    Button { composing = true } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "questionmark.bubble.fill").font(.title).foregroundStyle(Color.brand)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Why did I get this wrong?").font(.headline)
                                Text(aiEnabled ? "Paste or snap the question, say what you chose, and talk it through."
                                     : "AI is off. You'll get a checklist for the question type instead.")
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 6)
                    }
                    .buttonStyle(.plain)
                }
                if !aiEnabled {
                    Section {
                        Label("Turn on AI in Settings to get explanations from Claude or another model. It's off by default, so the app costs nothing to use.",
                              systemImage: "sparkles")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }
                if !threads.isEmpty {
                    Section("Recent") {
                        ForEach(threads) { t in
                            NavigationLink(value: t.id) {
                                HStack(spacing: 12) {
                                    SectionBadge(sectionID: t.module?.sectionID ?? "lr", size: 32)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(t.title).font(.body.weight(.medium)).lineLimit(1)
                                        Text("\(t.turns.count) messages · \(t.updatedAt.formatted(.relative(presentation: .named)))")
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                        .onDelete { idx in idx.map { threads[$0] }.forEach(context.delete); try? context.save() }
                    }
                }
            }
            .navigationTitle("Tutor")
            .navigationDestination(for: UUID.self) { id in
                if let t = threads.first(where: { $0.id == id }) { TutorThreadView(thread: t) }
            }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { composing = true } label: { Label("New question", systemImage: "square.and.pencil") }
                }
            }
            .sheet(isPresented: $composing) {
                TutorComposer(initialModuleID: router.tutorDraftModuleID) { thread in
                    composing = false
                    if let thread { path = [thread.id] }
                }
            }
            .onAppear {
                if router.tutorDraftModuleID != nil { composing = true }
            }
            .onChange(of: router.tutorDraftModuleID) { _, id in if id != nil { composing = true } }
        }
    }
}

struct TutorComposer: View {
    var initialModuleID: String?
    var onDone: (TutorThread?) -> Void

    @Environment(\.modelContext) private var context
    @Environment(AppRouter.self) private var router
    @AppStorage(AIKey.enabled) private var aiEnabled = false
    @State private var q = TutorQuestion()
    @State private var photo: PhotosPickerItem?
    @State private var showOffline = false

    private let letters = ["A", "B", "C", "D", "E"]
    private var typeOptions: [StudyModule] {
        let questionUnits = ["lr-assumption", "lr-structure", "lr-inference", "rc-questions"]
        return Curriculum.shared.sections.flatMap(\.units).filter { questionUnits.contains($0.id) }.flatMap(\.modules)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Question type") {
                    Picker("Type", selection: $q.moduleID) {
                        Text("Not sure").tag(String?.none)
                        ForEach(typeOptions) { Text($0.title).tag(String?.some($0.id)) }
                    }
                }
                Section {
                    PhotosPicker(selection: $photo, matching: .images) {
                        Label(q.images.isEmpty ? "Attach a screenshot or photo" : "Screenshot attached ✓", systemImage: "camera.viewfinder")
                    }
                    TextField("Stimulus or passage", text: $q.stimulus, axis: .vertical).lineLimit(4...12)
                    TextField("Question stem", text: $q.stem, axis: .vertical).lineLimit(1...4)
                    TextField("Answer choices (A) … (E)", text: $q.choices, axis: .vertical).lineLimit(3...10)
                } header: {
                    Text("The question")
                } footer: {
                    Text("Paste the text, or attach a screenshot. Text is cheaper to send than images.")
                }
                Section("Answers") {
                    Picker("I chose", selection: $q.chosen) {
                        ForEach(letters, id: \.self) { Text($0).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Picker("Correct answer", selection: $q.correct) {
                        Text("?").tag("")
                        ForEach(letters, id: \.self) { Text($0).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    TextField("Why you picked it (optional, helps a lot)", text: $q.reasoning, axis: .vertical)
                }
                if showOffline {
                    ForEach(TutorService.offlineCoach(moduleID: q.moduleID), id: \.heading) { block in
                        Section(block.heading) {
                            ForEach(block.items, id: \.self) { Text($0).font(.callout) }
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("What did I miss?")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { router.tutorDraftModuleID = nil; onDone(nil) } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(aiEnabled ? "Ask" : "Get checklist") {
                        if aiEnabled { start() } else { withAnimation { showOffline = true } }
                    }
                    .disabled(aiEnabled && !q.isReady)
                }
            }
            .onAppear {
                if q.chosen.isEmpty { q.chosen = "A" }
                if q.moduleID == nil { q.moduleID = initialModuleID }
            }
            .onChange(of: photo) { _, item in
                Task {
                    guard let item, let data = try? await item.loadTransferable(type: Data.self),
                          let jpeg = ImageDownscaler.jpeg(data) else { return }
                    q.images = [LLMAttachment(mediaType: "image/jpeg", data: jpeg)]
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 560, minHeight: 640)
        #endif
    }

    private func start() {
        let thread = TutorThread(title: TutorService.title(q), moduleID: q.moduleID,
                                 systemPrompt: TutorService.systemPrompt(for: q.moduleID),
                                 firstMessage: TutorService.firstMessage(q))
        context.insert(thread)
        try? context.save()
        router.tutorDraftModuleID = nil
        onDone(thread)
    }
}

struct TutorThreadView: View {
    let thread: TutorThread
    @Environment(\.modelContext) private var context
    @State private var draft = ""
    @State private var sending = false
    @State private var error: String?

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(thread.turns) { turn in
                            Bubble(message: turn).id(turn.id)
                        }
                        if sending {
                            HStack(spacing: 8) {
                                ProgressView().controlSize(.small)
                                Text("Thinking it through…").foregroundStyle(.secondary)
                            }
                            .id("sending")
                        }
                        if let error {
                            VStack(alignment: .leading, spacing: 8) {
                                Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                                Button("Try again") { Task { await send() } }.buttonStyle(.bordered)
                            }
                            .card()
                        }
                    }
                    .pageColumn(760)
                }
                .onChange(of: thread.turns.count) { _, _ in withAnimation { proxy.scrollTo(thread.turns.last?.id, anchor: .bottom) } }
                .onChange(of: sending) { _, s in if s { withAnimation { proxy.scrollTo("sending", anchor: .bottom) } } }
            }
            Divider()
            HStack(alignment: .bottom, spacing: 10) {
                TextField("Ask a follow-up…", text: $draft, axis: .vertical)
                    .lineLimit(1...5)
                    .textFieldStyle(.plain)
                    .padding(10)
                    .background(Color.cardBackground, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .onSubmit(sendDraft)
                Button(action: sendDraft) {
                    Image(systemName: "arrow.up.circle.fill").font(.system(size: 30))
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.brand)
                .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty || sending)
            }
            .padding()
            .background(.bar)
        }
        .background(Color.appBackground)
        .navigationTitle(thread.title)
        .inlineTitle()
        .task {
            if thread.turns.last?.role == .user && !sending { await send() }
        }
    }

    private func sendDraft() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !sending else { return }
        draft = ""
        TutorService.appendUser(text, to: thread, context: context)
        Task { await send() }
    }

    private func send() async {
        sending = true
        error = nil
        do { try await TutorService.send(thread, context: context) } catch { self.error = error.localizedDescription }
        sending = false
    }
}

private struct Bubble: View {
    let message: LLMMessage

    var body: some View {
        let mine = message.role == .user
        HStack {
            if mine { Spacer(minLength: 40) }
            VStack(alignment: mine ? .trailing : .leading, spacing: 6) {
                ForEach(Array(message.images.enumerated()), id: \.offset) { _, img in
                    PlatformImage(data: img.data).frame(maxWidth: 260).clipShape(RoundedRectangle(cornerRadius: 12))
                }
                Text(markdown(message.text))
                    .textSelection(.enabled)
                    .padding(12)
                    .foregroundStyle(mine ? .white : .primary)
                    .background(mine ? AnyShapeStyle(Color.brand) : AnyShapeStyle(Color.cardBackground),
                                in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                if !mine, let model = message.model {
                    Text(model).font(.caption2).foregroundStyle(.tertiary)
                }
            }
            if !mine { Spacer(minLength: 40) }
        }
    }

    private func markdown(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(text)
    }
}

struct PlatformImage: View {
    let data: Data
    var body: some View {
        #if os(iOS)
        if let ui = UIImage(data: data) { Image(uiImage: ui).resizable().scaledToFit() }
        #else
        if let ns = NSImage(data: data) { Image(nsImage: ns).resizable().scaledToFit() }
        #endif
    }
}

/// Shrinks screenshots to at most 1568 px on the long side before sending. Larger images cost more tokens without helping.
enum ImageDownscaler {
    static func jpeg(_ data: Data, maxSide: CGFloat = 1568) -> Data? {
        #if os(iOS)
        guard let image = UIImage(data: data) else { return nil }
        let scale = min(1, maxSide / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.jpegData(withCompressionQuality: 0.8) { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        #else
        guard let image = NSImage(data: data), let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let w = CGFloat(cg.width), h = CGFloat(cg.height)
        let scale = min(1, maxSide / max(w, h))
        let size = NSSize(width: w * scale, height: h * scale)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.cgContext.draw(cg, in: CGRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.8])
        #endif
    }
}
