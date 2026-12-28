# macOS 15

This branch builds Tinycast for macOS 15.4 and later. Upstream supports macOS 26 and later only, so
report problems with this build to this fork, not to upstream.

The floor is 15.4 rather than 15.0 because `isolated deinit` needs the Swift runtime from 15.4.

## Install

1. Open the latest **macOS 15** run in the repository's Actions tab and download its DMG.
2. Drag the app to `/Applications`.
3. The app is not notarized, so macOS blocks the first launch. Allow it in System Settings, Privacy
   & Security, **Open Anyway**.

Each build is signed ad hoc, so macOS sees a new app every time. Expect to grant Accessibility and
other permissions again after an update.

## What differs on macOS 15

| Area               | Behaviour                                                            |
| ------------------ | -------------------------------------------------------------------- |
| Liquid Glass       | Standard blur and materials, through `glassSurface` and `GlassGroup`  |
| Apple Intelligence | Unavailable; other AI providers are unaffected                       |
| Translate          | Hidden, because macOS 15 has no session outside a SwiftUI view       |
| Updates            | The build has its own bundle ID, so the updater treats it as local   |
| iCloud sync        | Unavailable, because it needs the upstream developer's signing       |

On macOS 26 the same build keeps Liquid Glass, Apple Intelligence and Translate.

## Building

Xcode 27 is still required. It only lowers the deployment target.
`.github/workflows/macos-15.yml` builds each push to the `macos-15` branch, checks the 15.4 floor,
packages a DMG and launches the app on a macOS 15 runner.

Compiling is not proof that the app starts. The SDK can mark a symbol as available on a macOS that
never shipped it, and one such import stops the launch. `Scripts/check-imports.py` lists them all.

Test targets keep a macOS 26 floor in the Xcode project because the suites use newer APIs. Run them
with `xcodebuild test`. `swift test` applies one floor to every target, so it does not build here.
