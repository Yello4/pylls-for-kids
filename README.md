# Pylls for Kids

Pylls is a SwiftUI kid launcher and family dashboard for iPhone, iPad, and Mac. It merges the original Pylls app with Kids Launcher: a child-friendly, grown-up-curated Home grid, a local kid-safe assistant, and a PIN-protected Grown-ups area.

## Features

The look follows the draft mockups in `docs/mockups/` (warm cream background, heavy rounded uppercase type, big circular tiles, blue "Ask me anything" bar). There is no tab bar.

- **Home** – Pylls logo, a round lock button for grown-ups, a time-of-day greeting with the child's name ("GOOD MORNING, JON."), and a 2-column grid of large circular shortcuts. Defaults: YouTube Kids, PBS Kids Go, Games, and Search, drawn with the circular tile art from the mockups (bundled in `Assets.xcassets`). A grown-up can add, remove, and reorder shortcuts: app links (URL schemes such as `youtube://`), websites, or `pylls://search`, each with a bundled picture, a built-in symbol, or a picture from Photos, an optional backup link (opened when the app link can't be, e.g. the website or App Store page; on Mac the backup link is used for app links), and a "Show on Home" switch. On iPhone/iPad websites open in an in-app Safari view; on Mac they open in the default browser.
- **Search** – opened from the Search tile: a search field that filters the child's **Apps** (every shortcut except Search, four per row; defaults add Lingokids, Toca Boca World, and Bluey) and **Books** (cover tiles a grown-up adds with a title, link, and optional cover photo; default: Harry Potter and the Sorcerer's Stone).
- **Ask Pyll** – tap the "Ask me anything" bar to open the local, intentionally limited kid-safe assistant with the animated Pyll character.
- **Grown-ups** – opened from the lock button, always protected: the first time, a grown-up must create a Parent PIN (stored in the Keychain, entered twice, no skip); after that Face ID / Touch ID is prompted right away (on by default) with "Use PIN" as the fallback, or the PIN alone when biometrics aren't available. Changing the PIN needs the current PIN or biometrics; the PIN can't be removed. Inside: the child's name, Home shortcuts, books, Screen Time app controls via the Family Controls picker and Managed Settings (iPhone/iPad only), parental settings (daily limit, bedtime mode), and the biometric unlock toggle. It locks again when closed.

Shortcuts, books, and pictures are stored locally on the device (UserDefaults and Application Support).

## Platform notes

- Apple does not let a third-party app replace the iOS Home Screen, list installed apps, or launch apps by bundle identifier. App shortcuts therefore use URL schemes and only work if the target app is installed and supports the link.
- **Leaving the app, iPhone/iPad:** iOS doesn't let an app block the Home gesture. Grown-ups → "Lock iPhone to Pylls" shows Guided Access status and how to set it up; on supervised devices Pylls can start/end Guided Access itself, otherwise triple-click the side button. Ending it uses the Guided Access passcode or Face ID. While Guided Access is on, websites open inside Pylls and app-only shortcuts say "Ask a grown-up".
- **Leaving the app, Mac:** Kid Lock (Grown-ups, on by default once a PIN exists) fills the screen, hides the Dock and menu bar, blocks app switching, Force Quit, Hide, the Apple menu, and logout, removes the close button, and asks for Touch ID or the Parent PIN before quitting. Links open in an in-app web view. The power button still works.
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

## Ask Pyll (v1.3)

- **Talk to Pyll:** tap the microphone and ask out loud. Apple's Speech framework turns it into text (on-device when the device supports it). Nothing is saved.
- **Pyll talks back:** every answer is read aloud with the system voice; a speaker button mutes it.
- **Animated Pyll:** `Pylls/Resources/pyll-animations.gif` supplies Pyll's moods (idle, thinking, listening, happy, oops, magic for ChatGPT answers, alert on the Time's up screen).
- **My Voice:** record clips up to 60 seconds and play them back. Recordings stay in the app's Application Support folder on this device.
- **Optional ChatGPT (off by default):** in Grown-ups → Pyll AI, a grown-up pastes their own OpenAI API key. It's checked, then saved in this device's Keychain (never in code or the repo). Questions and answers pass OpenAI's moderation check, a kid-safe system prompt keeps replies short, and private-info or safety questions always get Pyll's built-in reply. Without a key, Pyll uses its built-in answers.

## Games, rules, and learning (v1.0)

- **Games** tile opens a big-icon Games screen per age group. Web games open in Pylls' in-app web view; app games launch by URL scheme and fall back to their App Store page inside Pylls. Grown-ups → Games: add (curated list, App Store games search limited to genre 6014, or a web game), remove, and reorder per age group. Curated defaults come from PBS KIDS, Sesame Street, National Geographic Kids, Toca Boca, and Lingokids.
- **Screen time & bedtime** per age group: a daily limit with a countdown chip and a "Time's up!" screen that needs the parent gate to add time; quiet hours show a sleep screen.
- **Activity log** (on device only) and **Ask a grown-up** requests, shown as a badge on the lock button and in Grown-ups.
- **Little Kids:** offline Learn tile (ABC, 123, Colors, Animals) spoken with AVSpeechSynthesizer.
- **Kids:** sticker chart (a grown-up awards stars) and a reading streak.
- **Tweens:** homework mode (only tiles marked Learning during set hours) and an approved-websites list enforced by the in-app web view.
- **Holiday theme** (Grown-ups: Auto / On / Off; Auto = Dec 1 – Jan 1): gentle Canvas snowfall (still when Reduce Motion is on), a festive background, a Santa hat on Pyll, and "Merry Christmas, <name>!" on Dec 24–25. All age groups and Dual screen.
- **Christmas extras (1.2, holiday theme only):** "N sleeps till Christmas" chip (Dec 1–24); Gift mode (Grown-ups toggle: next launch shows a present to unwrap with confetti, then "This is your new Pylls!"; plays once); Little Kids Learn → Ornaments counting 1–10; Kids: Decorate the Tree, holiday sticker pack on My Stars, Letter to Santa (shown in Grown-ups); Tweens: Wish List (shown in Grown-ups; no links, no buying), Winter Reading Challenge with a snowflake badge, 20-question offline holiday trivia. Gift mode and the Grown-ups Christmas sections (wish list, Letter to Santa) also show only while the theme is on. A short, skippable parent tour follows Parent PIN setup (any time of year). All on device.
- **Games added in 1.2.0:** ABCya (Little Kids, Kids) and Coolmath Games (Tweens), official sites in the in-app web view. New installs get them on the Games screen; existing installs add them in Grown-ups → Games.
- Releases: `Attach release assets` (workflow_dispatch with `tag` and `run_id`) uploads a build run's IPA and macOS zip to a release.

## Pyllot sync (Pylls ↔ Pyllot across devices)

Pyllot (the parent app, `Pyllot`/`PyllotMac` targets) pairs with Pylls by QR code or 6-digit code (Pylls → Grown-ups → Pyllot). Sync code lives in `Shared/PlaypodSync/` and is shared by both apps:

- **Same Wi-Fi:** MultipeerConnectivity (`_playpod-sync._tcp/_udp`, listed in `NSBonjourServices`; `NSLocalNetworkUsageDescription` in all four Info.plists). No paid Apple account needed.
- **Away from home:** an [ntfy](https://ntfy.sh) relay over HTTPS, no account. Each pairing has a random 192-bit topic (`<topic>-k` kid → parent, `<topic>-p` parent → kid) and a 256-bit AES-GCM key; every message is zlib-compressed then sealed, so the relay only sees ciphertext, sizes, and timing. Messages over 2,800 bytes are split into frames to fit ntfy's 4,096-byte limit. The apps poll on foreground and on a timer (Pylls 30 s, Pyllot 20 s); no push. The relay address is a setting in both apps (Pyllot → Settings → Relay server; Pylls → Grown-ups → Pyllot → Relay server) so it can be self-hosted. Pylls can turn internet sync off (Wi-Fi only).
- Local is used when the other device is reachable there; otherwise the relay. Every message has an id and is handled once (`MessageDeduper`); commands are acknowledged and resent with backoff until acknowledged. Pylls stays under ntfy.sh's 250 messages/day: snapshots go over the relay only when something changed (≤ every 15 s for requests/settings, ≤ every 5 min for minutes used) plus a 15-minute check-in, with a 200/day cap.
- **Pairing:** the QR code carries the device id, code, topic, and key. The 6-digit code works on the same Wi-Fi only: Pyllot and Pylls run a code-authenticated key exchange (X25519, EKE-style masking, HMAC confirmation) and Pylls then sends the topic and key sealed under that session key. Pylls only answers while Grown-ups → Pyllot is open and makes a new code after 3 wrong tries. Secrets are kept in the Keychain (UserDefaults fallback if Keychain access fails).
- Unit tests (`PlaypodSyncTests`, macOS, run in `build-pyllot.yml`): encryption round trip and tamper/wrong-key/direction checks, dedupe, framing, code pairing math, and a relay loopback against a mock `URLProtocol` (never calls ntfy.sh).
- The earlier same-Mac mailbox folder and the CloudKit stub were removed.
