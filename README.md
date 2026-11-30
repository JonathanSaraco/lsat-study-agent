# LSATStudyAgent

SwiftUI multiplatform app (iOS 17+ / macOS 14+) for planning LSAT study.

## Features
- iPhone: tab bar (Today, Schedule, Progress, Settings). Mac: sidebar with the same sections.
- Today: next-session card with Mark done / Skip, week strip, streak
- Schedule: list grouped by day, with a toolbar button to switch to a month calendar
- Progress: completed/skipped counts, streak, by-topic bars, recent skip reasons
- Settings: study time, session length, study days, reminder lead time
- Local notifications for each session with a **Skip study** action (type a reason)
- Skipping shuffles the remaining schedule and keeps the skipped topic in rotation
- Manual "Shuffle upcoming" and "Rebuild schedule" from the calendar toolbar

## Setup
1. `brew install xcodegen`
2. `xcodegen generate`
3. `open LSATStudyAgent.xcodeproj`
4. Select the target > Signing & Capabilities > pick your Team (a free Apple ID works).
5. Run on an iPhone simulator or "My Mac" (Cmd+R).

Re-run `xcodegen generate` whenever you add or remove files or edit `project.yml`.

## Notes
- The bundle ID prefix is `com.jsaraco`. Change it in `project.yml` before shipping.
- Notification actions: on iOS, long-press (or pull down) the notification to see Skip study.
  On macOS, hover the banner and use Options.
# lsat-study-agent
