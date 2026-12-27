# StudyAgent

A study planner for iPhone and Mac that works for any subject (SwiftUI, iOS 17+ / macOS 14+).

It builds a plan backwards from your goal date, puts it on Apple Calendar, and reminds you about each session with **Studied** and **Skip** buttons. Skipping moves the session to your next slot and shifts the rest of the plan. Confidence ratings bring weak topics back for review and drive "Study something extra". An optional AI tutor explains what you missed.

## Subjects are data

The app has no subject built into its code. Everything comes from a curriculum file: topics, their weight, practice, projects, checkpoints and the goal itself.

- Two subjects come with the app: **AI Engineering** (model fundamentals, agents and evaluation, distributed systems, and coding interviews) and the **LSAT** ([`curricula/LSAT.json`](curricula/LSAT.json)).
- Pick one during setup, or switch later in **Settings → Curriculum**. Switching starts a new plan and deletes the old one's history.
- Each topic lists what to learn it from: specific videos, articles, book chapters and practice, with links.
- To study something else, import a JSON file in **Settings → Import a curriculum…**. The format is in [`docs/CURRICULUM_FORMAT.md`](docs/CURRICULUM_FORMAT.md).

## Features

- **Planner** ([`PlanGenerator`](StudyAgent/Services/PlanGenerator.swift)): pure and unit-tested. It turns your goal date, frequency and session length into a plan: baseline → learning (sections interleaved by weight) → projects and checkpoints with reviews → wrap-up. Depth scales with the number of sessions, and phases the curriculum doesn't define are left out.
- **Plan engine** ([`PlanEngine`](StudyAgent/Services/PlanEngine.swift)): handles Studied, confidence ratings, and skips (which shift the plan and trim the lowest-priority optional sessions if needed). Shaky topics get a spaced review, and adaptive "targeted review" sessions are resolved shortly before they happen.
- **Reminders** ([`NotificationManager`](StudyAgent/Services/NotificationManager.swift)): a morning preview, an "up next" reminder, a nudge if you didn't report a session, a last call the next morning, a confidence prompt after Studied, and a Sunday briefing.
- **Apple Calendar** ([`CalendarSync`](StudyAgent/Services/CalendarSync.swift)): a dedicated "Study Agent" calendar (iCloud when available). Events update whenever the plan changes and link back into the app.
- **Siri and Shortcuts:** "What's my next Study Agent session", "Mark my Study Agent session studied", "Skip my next Study Agent session".
- **AI** (off by default): see below.

## AI: off by default, pluggable

Everything except the Tutor and the optional "Ask AI" suggestion runs on built-in rules and costs nothing.

- [`LLMProvider`](StudyAgent/AI/LLMProvider.swift) is a small protocol with two implementations: [`AnthropicProvider`](StudyAgent/AI/AnthropicProvider.swift) for Claude, and [`OpenAICompatibleProvider`](StudyAgent/AI/OpenAICompatibleProvider.swift) for Ollama (local, free), Gemini, DeepSeek, OpenRouter, or any Chat Completions endpoint.
- [`AIService`](StudyAgent/AI/AIService.swift) gates every call. It checks the on/off switch and the monthly token limit, records usage, and estimates the Claude cost. API keys are stored in the Keychain.
- `StudyAdvisor` is the plug-in point for decisions: `RuleBasedAdvisor` is the default, and `LLMStudyAdvisor` asks the model and falls back to the rules.

A Claude.ai Pro or Max subscription doesn't include API access. Create a key in the Claude Console (platform.claude.com → API Keys), add credit, and paste the key into Settings → AI.

## Setup

1. `brew install xcodegen`
2. `xcodegen generate`
3. `open StudyAgent.xcodeproj`
4. Select the target → Signing & Capabilities → choose your Team.
5. Run on an iPhone or "My Mac".

Run `xcodegen generate` again after adding or removing files or editing `project.yml`.

## Tests

```sh
xcodebuild -project StudyAgent.xcodeproj -scheme StudyAgent -destination 'platform=macOS' test
```

The planner tests use a small made-up curriculum, so they check the rules rather than any one subject. Others check that the bundled and LSAT curricula are usable, and that every topic links to something to learn from.

Debug launch arguments: `-seedDemo` creates a sample plan with history, and `-tab plan|guide|tutor|progress|settings` opens a tab.

## Sharing the Mac app

```bash
scripts/build-mac-release.sh            # writes ~/Desktop/StudyAgent-<version>-mac.zip
```

This makes a Release build for Apple silicon and Intel Macs. It is ad-hoc signed and not notarized, so on the other Mac you open it once, then click **System Settings → Privacy & Security → Open Anyway**.

## Notes

- This started as an LSAT planner. It has a new bundle ID, so it installs alongside the old app with its own data and calendar.
- Notification actions: on iOS, long-press the notification. On macOS, hover over it and click Options.
