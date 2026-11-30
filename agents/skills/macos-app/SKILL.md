---
name: macos-app
description: Use when building, changing, or testing a native macOS app.
---

# macOS app development

## Never drive the user's visible app

Don't test with System Events clicks, `osascript`, synthesized keystrokes, or by launching a build that takes focus. That takes over the user's keyboard and screen while they work. Build a render mode into the app binary instead (see below).

## Project layout

- Use a SwiftPM package with an executable target for the app, a library target for the logic, and a test target. Unit tests import only the library.
- Use Swift 6 language mode and fix concurrency warnings instead of suppressing them.
- Gitignore `.build/` and `.swiftpm/`.
- Give the app an env var for its data dir, so tests and render runs can use `mktemp -d` instead of the user's real data.
- Use a custom entry point so one binary can be the app or a test mode:

  ```swift
  @main
  enum Main {
      @MainActor static func main() {
          if CommandLine.arguments.contains("--render") { Render.run() } else { MyApp.main() }
      }
  }
  ```

- Wrap build, test, install and render in a justfile, and tell agents in `AGENTS.md` to use it.

## Toolchain

Use Apple's Swift from the Command Line Tools or Xcode. Nixpkgs' Swift can't build SwiftUI against the current SDK.

A nix dev shell sets `SDKROOT` and `DEVELOPER_DIR` to nix's SDK, which breaks `swift` and `xcode-select -p`. Strip them:

```just
set shell := ["/usr/bin/env", "-u", "DEVELOPER_DIR", "-u", "SDKROOT", "zsh", "-euo", "pipefail", "-c"]
```

SwiftPM passes the SDK to clang as `--sysroot`, so the binary records the deployment target as its SDK version. AppKit then draws the old window style, with black lines under the toolbar and beside the sidebar, and SwiftUI behaves like the older SDK. Always link with `-isysroot`:

```just
sdk_flags := "-Xswiftc -Xclang-linker -Xswiftc -isysroot -Xswiftc -Xclang-linker -Xswiftc " + `/usr/bin/xcrun --show-sdk-path`

build:
    swift build -c release {{ sdk_flags }}
```

Check with `otool -l <binary> | grep -A4 LC_BUILD_VERSION`. `sdk` must be the installed SDK, not `minos`. Check this before changing views when chrome or controls look wrong.

With only the Command Line Tools there is no XCTest. Use Swift Testing with these flags, added only when `xcode-select -p` contains `CommandLineTools`:

```sh
F="$(xcode-select -p)/Library/Developer/Frameworks"
swift test -Xswiftc -F -Xswiftc "$F" -Xswiftc -Xfrontend -Xswiftc -disable-cross-import-overlays \
  -Xlinker -F -Xlinker "$F" -Xlinker -rpath -Xlinker "$F"
```

## Install

`just install` builds a release, bundles and signs it, replaces the installed copy, and launches it:

```just
app := home_directory() / "Applications/My App.app"

install:
    swift build -c release {{ sdk_flags }}
    pkill -x MyApp || true
    rm -rf "{{ app }}"
    mkdir -p "{{ app }}/Contents/MacOS"
    cp "$(swift build -c release --show-bin-path)/MyApp" "{{ app }}/Contents/MacOS/"
    cp Support/Info.plist "{{ app }}/Contents/"
    codesign --force --sign - "{{ app }}"
    open -g "{{ app }}"
```

`Info.plist` needs `CFBundleExecutable`, `CFBundleIdentifier`, `CFBundleName`, `CFBundlePackageType` (`APPL`), `LSMinimumSystemVersion` and `NSPrincipalClass` (`NSApplication`).

After installing, check that the app is still running a few seconds later. A release build can crash on real data that fixtures don't have.

## Testing without disturbing the user

Test logic with unit tests against temp dirs. Test UI with a render mode. Before trusting a new test, put the bug back and confirm the test fails.

`MyApp --render <scenario> <out.png>` hosts the real root view with fixture data in a window ordered in below the desktop wallpaper, and captures it:

```swift
NSApplication.shared.setActivationPolicy(.prohibited)   // no Dock icon, can't activate
let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
    styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
    backing: .buffered, defer: false)
window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 1)
window.ignoresMouseEvents = true
window.backgroundColor = .windowBackgroundColor
window.contentView = NSHostingView(rootView: ContentView().environment(fixtureModel))
window.orderFrontRegardless()
RunLoop.main.run(until: Date().addingTimeInterval(1.5))
// /usr/sbin/screencapture -x -o -l <window.windowNumber> out.png
```

A window that was never ordered in draws controls as blank boxes, and `screencapture` can't capture a window outside every display. Rendering views with `cacheDisplay` or `ImageRenderer` misses layer-backed content, materials and video. `screencapture -l` gives the real pixels.

- Give each interesting state its own scenario: loading, errors, long text, empty states.
- Keep side effects such as refresh loops out of the root view, so rendering it starts nothing.
- The pointer can't hover and the window is never key. Pass hover, selection and focus in as state.
- For interaction tests, call the same handlers real input calls, then render. Since the macOS 26 SDK, SwiftUI ignores mouse events in a window that isn't ordered in.
- Also render with a copy of real data. Fixtures hide crashes and edge cases.

## Debugging

- Crash reports are in `~/Library/Logs/DiagnosticReports/*.ips`: one header line, then JSON. Look at the triggered thread's first frame in your binary.
- For hangs, use `sample <pid> 3`.
- For visual bugs, remove one modifier at a time and re-render.
- When a change seems not to apply, first prove which build is running.
