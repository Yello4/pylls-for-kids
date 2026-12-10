# Pylls for Kids

Pylls is a SwiftUI kid launcher and family dashboard for iOS.

## Features

- Kid-friendly Home tab
- Local kid-safe AI-style answer experience
- Family Controls app and category picker
- Managed Settings restriction application
- Grown-ups gate for app and screen-time controls
- SVG source artwork for the Pylls icon

## Important iOS limitations

Apple does not allow a third-party app to replace the system iOS launcher or automatically add arbitrary apps to the Home Screen. Pylls therefore provides an in-app home, plus Apple-supported app selection and restrictions.

Family Controls access requires Apple approval and a provisioning profile containing the Family Controls entitlement.

## Open in Xcode

1. Open the repository in Xcode 15 or later.
2. Select the Pylls target.
3. Set a unique Bundle Identifier and Team.
4. Enable Family Controls in Signing & Capabilities only after Apple enables it for the team.
5. Build and run on an iPhone signed into a compatible Apple developer environment.

## AI assistant

The starter assistant is intentionally local and limited. Before a public release, connect it to a moderated, kid-focused backend. Never place a secret API key directly in the app; keep it on a server and authenticate requests with Sign in with Apple or a parent account.
