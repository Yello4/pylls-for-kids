# Pylls for Kids

Pylls is a SwiftUI kid launcher and family dashboard for iPhone, iPad, and Mac. It merges the original Pylls app with Kids Launcher: a child-friendly, grown-up-curated Home grid, a local kid-safe assistant, and a PIN-protected Grown-ups area.

## Features

The look follows the draft mockups in `docs/mockups/` (warm cream background, heavy rounded uppercase type, big circular tiles, blue "Ask me anything" bar). There is no tab bar.

- **Home** – Pylls logo, a round lock button for grown-ups, a time-of-day greeting with the child's name ("GOOD MORNING, JON."), and a 2-column grid of large circular shortcuts. Defaults: YouTube Kids, PBS Kids Go, Games, and Search (SF Symbols and colors; no bundled logos). A grown-up can add, remove, and reorder shortcuts: app links (URL schemes such as `youtube://`), websites, or `pylls://search`, each with a built-in symbol or a picture from Photos. On iPhone/iPad websites open in an in-app Safari view; on Mac they open in the default browser.
- **Search** – opened from the Search tile: a search field that filters the child's **Apps** (circular icons, four per row) and **Books** (cover tiles a grown-up adds with a title, link, and optional cover photo).
- **Ask Pyll** – tap the "Ask me anything" bar to open the local, intentionally limited kid-safe assistant with the animated Pyll character.
- **Grown-ups** – opened from the lock button, protected by a Parent PIN (stored in the Keychain) with optional Face ID / Touch ID. Inside: the child's name, Home shortcuts, books, Screen Time app controls via the Family Controls picker and Managed Settings (iPhone/iPad only), parental settings (daily limit, bedtime mode), and the biometric unlock toggle. It locks again when closed.

Shortcuts, books, and pictures are stored locally on the device (UserDefaults and Application Support).

## Platform notes

- Apple does not let a third-party app replace the iOS Home Screen, list installed apps, or launch apps by bundle identifier. App shortcuts therefore use URL schemes and only work if the target app is installed and supports the link.
- The Parent PIN protects the Grown-ups area, but iOS can't require it when someone presses Home or switches apps. Use Guided Access (Settings → Accessibility → Guided Access) to keep a child inside Pylls.
- Family Controls requires Apple approval and a provisioning profile with the Family Controls entitlement. It is iOS-only; the Mac build hides the Screen Time controls and does not use that entitlement.

## Build

The Xcode project is generated with [XcodeGen](https://github.com/yonaskolb/XcodeGen) from `project.yml`:

```sh
brew install xcodegen
xcodegen generate
open Pylls.xcodeproj
```

- `Pylls` scheme – iOS 16+ (iPhone and iPad), bundle id `com.yello4.pylls`.
- `PyllsMac` scheme – native macOS 13+ app named Pylls, built from the same sources.

Set your own signing team before running on a device. GitHub Actions (`.github/workflows/build.yml`) builds both unsigned on every push to `main` and uploads `Pylls-ipa` (Pylls.ipa), `Pylls-macOS` (Pylls-macOS.zip), and `Pylls-screenshots` (iPhone Simulator screenshots of Home and Search). Debug builds accept `-PyllsStartScreen search|ask|grownups` to open a screen at launch.

## AI assistant

The starter assistant is local and limited. Before a public release, connect it to a moderated, kid-focused backend. Never place a secret API key directly in the app; keep it on a server and authenticate requests with Sign in with Apple or a parent account.
