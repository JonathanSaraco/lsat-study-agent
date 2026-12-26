# Handoff: StudyAgent

Notes for continuing this work in Claude Code. Delete this file before committing.

## What this is
A SwiftUI study planner (iOS 17+, macOS 14+) for scheduling, Apple Calendar sync, reminders and an optional AI tutor. It was an LSAT app. It has been renamed and made generic, so the subject comes entirely from a curriculum JSON file. It is a personal study helper, not a portfolio project, and it stays in Swift.

## State
- All changes are uncommitted. The `origin` remote still points to `lsat-study-agent`. Don't push until the owner decides whether to rename that repo or create a new one.
- **Never compiled.** It was edited without a Swift compiler. Every Swift file passed a syntax check only.
- The planner's logic was checked with a Python copy: with the LSAT content converted to the new format, plans matched the original for 0 to 400 sessions.

## Do this first
1. `xcodegen generate`
2. `xcodebuild -project StudyAgent.xcodeproj -scheme StudyAgent -destination 'platform=macOS' test`
3. Fix any compiler errors, then any failing tests.
4. Run the app and try: onboarding, creating a plan, Studied, Skip, calendar sync, the tutor form, and Settings > Import a curriculum.

## Where the main changes are
- `StudyAgent/Models/Curriculum.swift`: the generic format, module roles, validation, importing.
- `StudyAgent/Services/PlanGenerator.swift`: phases are driven by module roles instead of fixed IDs.
- `StudyAgent/AI/Tutor.swift`, `StudyAgent/Views/TutorView.swift`: free-text questions and answers.
- `StudyAgent/Views/SettingsView.swift`: `CurriculumSwitcher`, the import and switch flow.
- `StudyAgent/Resources/Curriculum.json`: the bundled AI Engineering curriculum.
- `docs/CURRICULUM_FORMAT.md`: the file format.

## Most likely to need fixing
- `Curriculum.shared` is a `nonisolated(unsafe) private(set) static var`.
- The new `fileImporter` and `confirmationDialog` chain in `CurriculumSwitcher`.
- Sections inside the topic `Picker` in `TutorView`.
