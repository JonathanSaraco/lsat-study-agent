# LSATStudyAgent

SwiftUI multiplatform app (iOS 17+ / macOS 14+).

## Setup
1. `brew install xcodegen`
2. `xcodegen generate` (creates `LSATStudyAgent.xcodeproj` from `project.yml`)
3. `open LSATStudyAgent.xcodeproj`
4. In Xcode: select the LSATStudyAgent target > Signing & Capabilities > pick your Team.
5. Choose an iPhone simulator or "My Mac" and press Cmd+R.

Re-run `xcodegen generate` whenever you add/remove files or change `project.yml`.

## Bundle ID
The bundle ID prefix is `com.example`. Change it in `project.yml` (and regenerate) before shipping.
