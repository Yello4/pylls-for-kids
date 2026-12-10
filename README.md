# Pylls for Kids

Pylls is a SwiftUI kid launcher and family dashboard for iPhone, iPad, and Mac. It merges the original Pylls app with Kids Launcher: a child-friendly, grown-up-curated Home grid, a local kid-safe assistant, and a PIN-protected Grown-ups area.

## Features

- **Home** – a "Welcome to Pylls" grid of shortcuts that a grown-up picks. Each tile opens an app link (URL scheme such as `youtube://`) or a website, with a built-in symbol or a picture from Photos and a choice of colors. On iPhone/iPad websites open in an in-app Safari view; on Mac they open in the default browser.
- **Ask Pyll** – a local, intentionally limited kid-safe answer experience with an animated Pyll character.
- **Grown-ups** – protected by a Parent PIN (stored in the Keychain) with optional Face ID / Touch ID. Inside:
  - add, remove, and reorder Home shortcuts (curated app and website suggestions, or a custom link)
  - Screen Time app controls via the Family Controls picker and Managed Settings (iPhone/iPad only)
  - parental settings (daily limit, bedtime mode) and biometric unlock toggle

Shortcuts and tile pictures are stored locally on the device (UserDefaults and Application Support).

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

Set your own signing team before running on a device. GitHub Actions (`.github/workflows/build.yml`) builds both unsigned on every push to `main` and uploads `Pylls-ipa` (Pylls.ipa) and `Pylls-macOS` (Pylls-macOS.zip).

## AI assistant

The starter assistant is local and limited. Before a public release, connect it to a moderated, kid-focused backend. Never place a secret API key directly in the app; keep it on a server and authenticate requests with Sign in with Apple or a parent account.
