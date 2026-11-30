# MyApp

SwiftUI multiplatform app (iOS 17+ / macOS 14+).

## Setup
1. `brew install xcodegen`
2. `xcodegen generate` (creates `MyApp.xcodeproj` from `project.yml`)
3. `open MyApp.xcodeproj`
4. In Xcode: select the MyApp target > Signing & Capabilities > pick your Team.
5. Choose an iPhone simulator or "My Mac" and press Cmd+R.

Re-run `xcodegen generate` whenever you add/remove files or change `project.yml`.

## Rename
Replace `MyApp` / `com.example` in `project.yml`, rename the folders and
`MyAppApp.swift`, then regenerate.
