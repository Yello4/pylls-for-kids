import SwiftUI
import LocalAuthentication

/// The only way into the Grown-ups area. With no Parent PIN saved yet, the parent
/// must create one (entered twice) before anything unlocks; there is no skip.
/// With a PIN, Face ID / Touch ID is offered right away (on by default), with
/// "Use PIN" falling back to the Parent PIN. Without biometrics it goes straight to PIN.
struct ParentPINView: View {
    var title: String = "Grown-up area"
    /// Off when the caller already tried Face ID / Touch ID (e.g. the leave-Pylls gate).
    var autoBiometrics: Bool = true
    let onUnlock: () -> Void

    @AppStorage(ParentBiometricPreference.key) private var biometricEnabled = ParentBiometricPreference.defaultValue
    @State private var pin = ""
    @State private var confirmation = ""
    @State private var message: String?
    @State private var hasPIN = ParentPINStore.read() != nil
    @State private var promptedBiometrics = false
    @State private var authenticating = false

    @AppStorage(ParentUnlock.mathKey) private var mathMode = true
    @State private var usePINInstead = false
    /// Face ID / Touch ID comes first; the math problem shows once it's been tried.
    @State private var biometricTried = false
    private var biometricFirst: Bool {
        autoBiometrics && mathMode && biometricEnabled && ParentBiometricOption.available() != nil && !biometricTried
    }

    private var isSettingPIN: Bool { !hasPIN }
    private var showMath: Bool { mathMode && !usePINInstead }

    var body: some View {
        if showMath { mathBody } else { pinBody }
    }

    private var mathBody: some View {
        VStack(spacing: 20) {
            Image(systemName: "function")
                .font(.system(size: 52, weight: .bold))
                .foregroundStyle(.blue)
                .padding(.top, 20)
            Text(title)
                .font(.title.bold())
                .multilineTextAlignment(.center)
            Text(biometricFirst ? "Look at your device to unlock." : "Solve this to continue.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if biometricFirst {
                // Looks like the PIN box; a grown-up double-taps it to get the math problem.
                VStack(spacing: 6) {
                    Text("• • • •")
                        .font(.title2.monospaced())
                        .foregroundStyle(.secondary)
                    Text("Double-tap here for a math problem")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: 260, minHeight: 72)
                .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { biometricTried = true }
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel("Math problem")
                .accessibilityAction { biometricTried = true }
            } else {
                MathChallengeView(level: .grownUp) { finishUnlock() }
            }
            if biometricEnabled, let biometric = ParentBiometricOption.available() {
                Button {
                    unlockWithBiometrics()
                } label: {
                    Label("Unlock with \(biometric.name)", systemImage: biometric.symbol)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }
            if hasPIN {
                Button("Use Parent PIN instead") { usePINInstead = true }
                    .font(.footnote)
            }
            Spacer(minLength: 0)
        }
        .padding(24)
        .frame(maxWidth: 420)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle("Grown-ups")
        .onAppear(perform: autoPromptBiometrics)
    }

    private var pinBody: some View {
        VStack(spacing: 20) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 58))
                .foregroundStyle(.blue)
                .padding(.top, 20)

            Text(isSettingPIN ? "Set a Parent PIN" : title)
                .font(.title.bold())

            Text(isSettingPIN
                 ? "Choose a 4–6 digit PIN to protect shortcuts, app controls, and settings."
                 : "Use \(ParentBiometricOption.available()?.name ?? "your Parent PIN") to manage shortcuts, books, and screen-time settings.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            SecureField("\(isSettingPIN ? "New " : "")PIN", text: $pin)
                .pinFieldStyle()
                .simultaneousGesture(TapGesture(count: 2).onEnded {
                    if mathMode && usePINInstead { usePINInstead = false; biometricTried = true }
                })
                .onChange(of: pin) { newValue in
                    let filtered = String(newValue.filter(\.isNumber).prefix(6))
                    if filtered != newValue { pin = filtered }
                }
                .onSubmit(submit)

            if isSettingPIN {
                SecureField("Confirm PIN", text: $confirmation)
                    .pinFieldStyle()
                    .onChange(of: confirmation) { newValue in
                        let filtered = String(newValue.filter(\.isNumber).prefix(6))
                        if filtered != newValue { confirmation = filtered }
                    }
                    .onSubmit(submit)
            }

            if let message {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
            }

            if !isSettingPIN, biometricEnabled, let biometric = ParentBiometricOption.available() {
                Button {
                    unlockWithBiometrics()
                } label: {
                    Label("Unlock with \(biometric.name)", systemImage: biometric.symbol)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }

            Button {
                submit()
            } label: {
                Text(isSettingPIN ? "Save Parent PIN" : "Unlock")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(pin.isEmpty || (isSettingPIN && confirmation.isEmpty))

            Spacer(minLength: 0)
        }
        .padding(24)
        .frame(maxWidth: 420)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle("Grown-ups")
        .onAppear(perform: autoPromptBiometrics)
    }

    private func autoPromptBiometrics() {
        guard autoBiometrics, hasPIN || mathMode, biometricEnabled, !promptedBiometrics, ParentBiometricOption.available() != nil else { return }
        promptedBiometrics = true
        unlockWithBiometrics()
    }

    private func submit() {
        message = nil
        if isSettingPIN {
            guard (4...6).contains(pin.count) else {
                message = "Use 4 to 6 digits for the PIN."
                return
            }
            guard pin == confirmation else {
                message = "Those PINs don’t match. Try again."
                return
            }
            guard ParentPINStore.save(pin) else {
                message = "The PIN could not be saved on this device. Please try again."
                return
            }
            hasPIN = true
            finishUnlock()
        } else {
            guard ParentPINStore.read() == pin else {
                message = "That PIN isn’t correct."
                pin = ""
                return
            }
            finishUnlock()
        }
    }

    private func finishUnlock() {
        pin = ""
        confirmation = ""
#if os(macOS)
        // A newly created PIN turns on Kid Lock (if enabled).
        MacKidLock.shared.apply()
#endif
        onUnlock()
    }

    private func unlockWithBiometrics() {
        guard hasPIN || mathMode, !authenticating else { return }
        authenticating = true
        ParentBiometricOption.authenticate(reason: "Unlock the Pylls Grown-ups area") { result in
            authenticating = false
            switch result {
            case .success:
                finishUnlock()
            case .usePIN:
                biometricTried = true
                message = nil
            case .failed:
                biometricTried = true
                message = "Biometric unlock didn’t work. Enter your Parent PIN instead."
            }
        }
    }
}

extension View {
    func pinFieldStyle() -> some View {
#if os(iOS)
        self
            .keyboardType(.numberPad)
            .textContentType(.oneTimeCode)
            .textFieldStyle(.roundedBorder)
#else
        self.textFieldStyle(.roundedBorder)
#endif
    }
}

struct ParentBiometricOption {
    let name: String
    let symbol: String

    static func available() -> ParentBiometricOption? {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            return nil
        }

        switch context.biometryType {
        case .faceID:
            return ParentBiometricOption(name: "Face ID", symbol: "faceid")
        case .touchID:
            return ParentBiometricOption(name: "Touch ID", symbol: "touchid")
        default:
            return nil
        }
    }
}

extension ParentBiometricOption {
    enum Result { case success, usePIN, failed }

    /// Face ID / Touch ID only (never the device passcode); "Use PIN" falls back to the Parent PIN.
    static func authenticate(reason: String, completion: @escaping @MainActor (Result) -> Void) {
        let context = LAContext()
        context.localizedFallbackTitle = "Use PIN"
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            Task { @MainActor in completion(.usePIN) }
            return
        }
        context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: reason) { success, error in
            let code = (error as? LAError)?.code
            Task { @MainActor in
                if success {
                    completion(.success)
                } else if code == .userFallback || code == .userCancel || code == .systemCancel || code == .appCancel {
                    completion(.usePIN)
                } else {
                    completion(.failed)
                }
            }
        }
    }
}

enum ParentBiometricPreference {
    // v2: on by default for everyone.
    static let key = "pylls.parent-biometric-unlock.v2"
    static let defaultValue = true
}

/// Changes the Parent PIN. Requires the current PIN or Face ID / Touch ID first,
/// then the new PIN twice. The PIN can be changed but never removed.
struct ChangeParentPINView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var verified = false
    @State private var current = ""
    @State private var newPIN = ""
    @State private var confirmation = ""
    @State private var message: String?
    @State private var saved = false

    var body: some View {
        Form {
            if !verified {
                Section {
                    SecureField("Current PIN", text: $current)
                        .pinFieldStyle()
                        .onChange(of: current) { current = String($0.filter(\.isNumber).prefix(6)) }
                        .onSubmit(verifyPIN)
                    Button("Continue", action: verifyPIN)
                        .disabled(current.isEmpty)
                    if let biometric = ParentBiometricOption.available() {
                        Button {
                            ParentBiometricOption.authenticate(reason: "Change the Pylls Parent PIN") { result in
                                if result == .success { verified = true; message = nil }
                                else if result == .failed { message = "\(biometric.name) didn’t work. Enter your current PIN." }
                            }
                        } label: {
                            Label("Use \(biometric.name)", systemImage: biometric.symbol)
                        }
                    }
                } header: {
                    Text("Confirm it’s you")
                }
            } else {
                Section("New PIN") {
                    SecureField("New PIN (4–6 digits)", text: $newPIN)
                        .pinFieldStyle()
                        .onChange(of: newPIN) { newPIN = String($0.filter(\.isNumber).prefix(6)) }
                    SecureField("Confirm new PIN", text: $confirmation)
                        .pinFieldStyle()
                        .onChange(of: confirmation) { confirmation = String($0.filter(\.isNumber).prefix(6)) }
                        .onSubmit(saveNewPIN)
                    Button("Save New PIN", action: saveNewPIN)
                        .disabled(newPIN.isEmpty || confirmation.isEmpty)
                }
            }
            if let message {
                Text(message).font(.footnote).foregroundStyle(saved ? Color.green : Color.red)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Change Parent PIN")
    }

    private func verifyPIN() {
        guard ParentPINStore.read() == current else {
            message = "That PIN isn’t correct."
            current = ""
            return
        }
        current = ""
        message = nil
        verified = true
    }

    private func saveNewPIN() {
        guard (4...6).contains(newPIN.count) else { message = "Use 4 to 6 digits for the PIN."; return }
        guard newPIN == confirmation else { message = "Those PINs don’t match. Try again."; return }
        guard ParentPINStore.save(newPIN) else { message = "The PIN could not be saved. Please try again."; return }
        saved = true
        message = "Parent PIN changed."
        dismiss()
    }
}
