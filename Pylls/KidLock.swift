import SwiftUI
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
import WebKit
#endif

/// Keeps the child inside Pylls.
///
/// - Mac: "Kid Lock" kiosk mode (on by default once a Parent PIN exists). Hides the
///   Dock and menu bar, disables app switching, Force Quit, logout, Hide, and the Apple
///   menu; quitting needs Touch ID or the Parent PIN; links open inside Pylls.
/// - iPhone/iPad: apps can't block the Home gesture, so Pylls works with Guided Access.
///   While Guided Access is on, websites open inside Pylls and app-only links ask a grown-up.
enum KidLock {
    static let macKidLockKey = "pylls.mac-kid-lock.v1"

    /// True when shortcuts must not hand off to another app.
    @MainActor
    static var blocksLeavingApp: Bool {
#if os(iOS)
        UIAccessibility.isGuidedAccessEnabled
#else
        MacKidLock.shared.isActive
#endif
    }
}

#if os(iOS)
/// Watches Guided Access status for the Grown-ups area.
@MainActor
final class GuidedAccessMonitor: ObservableObject {
    @Published private(set) var isEnabled = UIAccessibility.isGuidedAccessEnabled
    @Published var lastMessage: String?
    private var observer: NSObjectProtocol?

    init() {
        observer = NotificationCenter.default.addObserver(
            forName: UIAccessibility.guidedAccessStatusDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.isEnabled = UIAccessibility.isGuidedAccessEnabled }
        }
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    /// Works only on supervised devices where Pylls is allowed to start Guided Access
    /// itself (Autonomous Single App Mode). Otherwise the parent triple-clicks.
    func start() {
        UIAccessibility.requestGuidedAccessSession(enabled: true) { [weak self] success in
            Task { @MainActor in
                self?.isEnabled = UIAccessibility.isGuidedAccessEnabled
                self?.lastMessage = success
                    ? "Guided Access is on. Pylls stays on screen until a grown-up ends it."
                    : "This iPhone didn’t let Pylls start Guided Access by itself. Triple-click the side (or Home) button now to start it."
            }
        }
    }

    func end() {
        UIAccessibility.requestGuidedAccessSession(enabled: false) { [weak self] success in
            Task { @MainActor in
                self?.isEnabled = UIAccessibility.isGuidedAccessEnabled
                self?.lastMessage = success
                    ? "Guided Access ended."
                    : "Pylls can only end a session it started. Triple-click the side (or Home) button and use your Guided Access passcode or Face ID to end it."
            }
        }
    }
}

/// The "Lock iPhone to Pylls" section of the Grown-ups area.
struct GuidedAccessSection: View {
    @StateObject private var monitor = GuidedAccessMonitor()

    var body: some View {
        Section {
            HStack {
                Label(monitor.isEnabled ? "Locked to Pylls" : "Not locked",
                      systemImage: monitor.isEnabled ? "lock.fill" : "lock.open")
                    .foregroundStyle(monitor.isEnabled ? Color.green : Color.secondary)
                Spacer()
            }
            if monitor.isEnabled {
                Button("Exit Guided Access", role: .destructive) { monitor.end() }
            } else {
                Button("Start Guided Access") { monitor.start() }
            }
            if let message = monitor.lastMessage {
                Text(message).font(.footnote).foregroundStyle(.secondary)
            }
            Text("1. Open Settings → Accessibility → Guided Access and turn it on.\n2. In Passcode Settings, set a passcode and turn on Face ID (or Touch ID).\n3. Back in Pylls, triple-click the side button (or Home button) and tap Start.\nTo leave, triple-click again and use Face ID or the passcode.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        } header: {
            Text("Lock iPhone to Pylls")
        } footer: {
            Text("iOS doesn’t let any app block the Home gesture on its own; Guided Access is how Apple keeps a child in one app. While it’s on, websites open inside Pylls and app shortcuts ask for a grown-up.")
        }
    }
}
#endif

#if os(macOS)
/// Mac kiosk mode. Active when the toggle is on (default) and a Parent PIN exists.
@MainActor
final class MacKidLock: ObservableObject {
    static let shared = MacKidLock()

    @Published private(set) var isActive = false
    /// Set while the quit gate is waiting for Touch ID / PIN.
    @Published var quitGatePresented = false
    private var pendingTermination = false

    var isEnabled: Bool {
        UserDefaults.standard.object(forKey: KidLock.macKidLockKey) as? Bool ?? true
    }

    static let kioskOptions: NSApplication.PresentationOptions = [
        .hideDock, .hideMenuBar, .disableProcessSwitching, .disableForceQuit,
        .disableSessionTermination, .disableHideApplication, .disableAppleMenu
    ]

    /// Re-reads the toggle and PIN, then turns kiosk mode on or off.
    func apply() {
        let shouldBeActive = isEnabled && ParentPINStore.read() != nil
        isActive = shouldBeActive
        NSApp.presentationOptions = shouldBeActive ? Self.kioskOptions : []
        for window in NSApp.windows where window.canBecomeMain {
            if shouldBeActive {
                window.styleMask.remove([.closable, .miniaturizable])
                if let screen = window.screen ?? NSScreen.main {
                    window.setFrame(screen.frame, display: true, animate: false)
                }
            } else {
                window.styleMask.insert([.closable, .miniaturizable])
            }
        }
    }

    /// Called from applicationShouldTerminate.
    func shouldTerminate() -> NSApplication.TerminateReply {
        apply()
        guard isActive else { return .terminateNow }
        pendingTermination = true
        quitGatePresented = true
        NSApp.activate(ignoringOtherApps: true)
        return .terminateLater
    }

    func quitGatePassed() {
        quitGatePresented = false
        guard pendingTermination else { return }
        pendingTermination = false
        NSApp.presentationOptions = []
        NSApp.reply(toApplicationShouldTerminate: true)
    }

    func quitGateCancelled() {
        quitGatePresented = false
        guard pendingTermination else { return }
        pendingTermination = false
        NSApp.reply(toApplicationShouldTerminate: false)
    }
}

@MainActor
final class PyllsMacAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { @MainActor in
            // Let SwiftUI create its window first.
            try? await Task.sleep(nanoseconds: 300_000_000)
            MacKidLock.shared.apply()
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MacKidLock.shared.shouldTerminate()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

/// Sheet asking for Touch ID or the Parent PIN before Pylls quits.
struct MacQuitGateView: View {
    @ObservedObject var kidLock = MacKidLock.shared

    var body: some View {
        NavigationStack {
            ParentPINView(title: "Quit Pylls?") {
                kidLock.quitGatePassed()
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Stay in Pylls") { kidLock.quitGateCancelled() }
                }
            }
        }
        .frame(minWidth: 460, minHeight: 520)
    }
}

/// Web pages inside Pylls on Mac while Kid Lock is on.
struct MacWebView: NSViewRepresentable {
    let url: URL

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let webView = WKWebView(frame: .zero)
        webView.uiDelegate = context.coordinator
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) { }

    final class Coordinator: NSObject, WKUIDelegate {
        // Links that would open a new window load in the same view instead.
        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                     for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let url = navigationAction.request.url { webView.load(URLRequest(url: url)) }
            return nil
        }
    }
}
#endif

/// A website shown inside Pylls: Safari view on iPhone/iPad, a web view on Mac.
struct PyllsBrowserSheet: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss

    var body: some View {
#if os(iOS)
        InAppBrowserView(url: url)
            .ignoresSafeArea()
#else
        NavigationStack {
            MacWebView(url: url)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done") { dismiss() }
                    }
                }
        }
        .frame(minWidth: 900, minHeight: 700)
#endif
    }
}
