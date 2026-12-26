import Foundation
import Observation
import SwiftData
#if os(iOS)
import BackgroundTasks
#endif

/// Runs side effects after the plan changes: adaptive reviews, notifications, calendar and badge.
/// Calls are debounced so a burst of changes triggers one refresh.
@MainActor
enum PlanCoordinator {
    private static var pending: Task<Void, Never>?
    static let refreshTaskID = "com.jsaraco.LSATStudyAgent.refresh"
    /// Tests turn this off so they don't touch real notifications or calendars.
    static var sideEffectsEnabled = true

    static func changed(_ context: ModelContext) {
        guard sideEffectsEnabled else { return }
        pending?.cancel()
        pending = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            await refresh(context)
        }
    }

    static func refresh(_ context: ModelContext) async {
        guard sideEffectsEnabled else { return }
        PlanEngine.resolveAdaptiveReviews(context)
        await NotificationManager.shared.reschedule(context)
        await CalendarSync.shared.sync(context)
        await NotificationManager.shared.updateBadge(context)
        scheduleBackgroundRefresh()
    }

    static func backgroundRefresh() async {
        await refresh(Persistence.container.mainContext)
    }

    /// iOS: wake up roughly every few hours to keep the reminder window rolling without opening the app.
    static func scheduleBackgroundRefresh() {
        #if os(iOS)
        let request = BGAppRefreshTaskRequest(identifier: refreshTaskID)
        request.earliestBeginDate = Date().addingTimeInterval(4 * 3600)
        try? BGTaskScheduler.shared.submit(request)
        #endif
    }
}

/// Tabs, deep links (lsatstudy://milestone/<id>) and sheets that services ask the UI to show.
@MainActor
@Observable
final class AppRouter {
    static let shared = AppRouter()

    enum Tab: String, CaseIterable, Identifiable, Hashable {
        case today, plan, guide, tutor, progress, settings
        var id: Self { self }
        var title: String {
            switch self {
            case .today: "Today"
            case .plan: "Plan"
            case .guide: "Study Guide"
            case .tutor: "Tutor"
            case .progress: "Progress"
            case .settings: "Settings"
            }
        }
        var symbol: String {
            switch self {
            case .today: "sun.horizon.fill"
            case .plan: "calendar"
            case .guide: "books.vertical.fill"
            case .tutor: "bubble.left.and.text.bubble.right.fill"
            case .progress: "chart.xyaxis.line"
            case .settings: "gearshape.fill"
            }
        }
    }

    var tab: Tab = .today
    var focusedMilestoneID: UUID?
    var ratingMilestoneID: UUID?
    var skipMilestoneID: UUID?
    var tutorDraftModuleID: String?

    func open(milestoneID: UUID) {
        tab = .today
        focusedMilestoneID = milestoneID
    }

    func handle(url: URL) {
        guard url.scheme == "lsatstudy" else { return }
        let parts = url.pathComponents.filter { $0 != "/" }
        if url.host == "milestone", let id = parts.first.flatMap(UUID.init(uuidString:)) { open(milestoneID: id) }
        else if url.host == "tutor" { tab = .tutor }
        else if url.host == "plan" { tab = .plan }
    }

    func askTutor(about moduleID: String?) {
        tutorDraftModuleID = moduleID
        tab = .tutor
    }
}
