# LSATStudyAgent

A proactive LSAT study planner for iPhone and Mac (SwiftUI, iOS 17+ / macOS 14+).

It builds a plan backwards from your test date, puts it on Apple Calendar, and reminds you about each session with **Studied** and **Skip** buttons. Skipping moves the session to your next slot and shifts the rest of the plan. Confidence ratings bring weak topics back for review and drive "Study something extra". An optional AI tutor explains why your answer was wrong.

## Features

- **Curriculum data:** [`Resources/LSATCurriculum.json`](LSATStudyAgent/Resources/LSATCurriculum.json) covers both 2027 formats, Canada notes, test dates, and 59 modules (core, extended and deep dive) with concepts, strategies, traps, drills and sources. See the summary in [`docs/LSAT_STUDY_GUIDE.md`](docs/LSAT_STUDY_GUIDE.md).
- **Planner** ([`PlanGenerator`](LSATStudyAgent/Services/PlanGenerator.swift)): pure and unit-tested. It turns your test date, frequency and session length into a plan: diagnostic → learning (interleaved about 2:1 LR to RC) → practice tests with blind review → writing → taper. Depth scales with the number of sessions.
- **Plan engine** ([`PlanEngine`](LSATStudyAgent/Services/PlanEngine.swift)): handles Studied, confidence ratings, and skips (which shift the plan and trim the lowest-priority optional sessions if needed). Shaky topics get a spaced review, and adaptive "targeted review" sessions are resolved shortly before they happen.
- **Proactive reminders** ([`NotificationManager`](LSATStudyAgent/Services/NotificationManager.swift)): a morning preview, an "up next" reminder, a nudge after the session if you didn't report it, a last call the next morning, a confidence prompt right after Studied, and a Sunday briefing. There's also a badge for sessions that need a check-in, a catch-up sheet when you open the app, background refresh on iOS, and a menu bar extra on Mac.
- **Apple Calendar** ([`CalendarSync`](LSATStudyAgent/Services/CalendarSync.swift)): a dedicated "LSAT Study" calendar (iCloud when available). Events update whenever the plan changes and deep-link back into the app.
- **Siri and Shortcuts:** "What's my next LSAT Study session", "Mark my LSAT Study session studied", "Skip my next LSAT Study session".
- **AI** (off by default): see below.

## AI: off by default, pluggable

Everything except the Tutor and the optional "Ask AI" suggestion runs on built-in rules and costs nothing.

- [`LLMProvider`](LSATStudyAgent/AI/LLMProvider.swift) is a small protocol. Two implementations are included:
  - [`AnthropicProvider`](LSATStudyAgent/AI/AnthropicProvider.swift): Claude through the Messages API. Models are Opus 5.6 (default), Sonnet 5.6 and Haiku 5.5. It uses adaptive thinking with an effort setting, prompt caching, server-side refusal fallbacks on Opus and Sonnet, and exact replay of assistant turns.
  - [`OpenAICompatibleProvider`](LSATStudyAgent/AI/OpenAICompatibleProvider.swift): one implementation for Ollama (local, free), Gemini, DeepSeek, OpenRouter, or any Chat Completions endpoint.
- [`AIService`](LSATStudyAgent/AI/AIService.swift) gates every call. It checks the on/off switch and the monthly token limit, records usage, and estimates the Claude cost. API keys are stored in the Keychain.
- `StudyAdvisor` is the plug-in point for decisions: `RuleBasedAdvisor` is the default, and `LLMStudyAdvisor` asks the model and falls back to the rules.

**Claude API key:** a Claude.ai Pro or Max subscription doesn't include API access. Create a key in the Claude Console (platform.claude.com → API Keys), add credit, and paste the key into Settings → AI. Claude Opus 5.6 requires 30-day data retention on your API organization. If yours uses zero data retention, pick Sonnet 5.6 or Haiku 5.5.

## Setup

1. `brew install xcodegen`
2. `xcodegen generate`
3. `open LSATStudyAgent.xcodeproj`
4. Select the target → Signing & Capabilities → choose your Team.
5. Run on an iPhone or "My Mac".

Run `xcodegen generate` again after adding or removing files or editing `project.yml`.

## Tests

```sh
xcodebuild -project LSATStudyAgent.xcodeproj -scheme LSATStudyAgent -destination 'platform=macOS' test
```

The tests cover the curriculum, plan building at many session counts, depth scaling, interleaving, slots, reflow, the recommender, and skip/rate/review against an in-memory store.

Debug launch arguments: `-seedDemo` creates a sample plan with history, and `-tab plan|guide|tutor|progress|settings` opens a tab.

## Sharing the Mac app

```bash
scripts/build-mac-release.sh            # writes ~/Desktop/LSATStudy-<version>-mac.zip
```

This makes a Release build that runs on both Apple silicon and Intel Macs. It is ad-hoc signed and not notarized, so on the other Mac you unzip it, move it to Applications, open it once, then click **System Settings → Privacy & Security → Open Anyway**. For installs with no warning and auto-updates, use TestFlight, which needs a paid Apple Developer Program membership.

## Notes

- Upgrading from v1 starts a fresh store (`LSATStudy-v2.store`). The old StudySession data isn't migrated.
- Notification actions: on iOS, long-press the notification. On macOS, hover over it and click Options.
