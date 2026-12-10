import SwiftUI
import LocalAuthentication

/// PIN entry (or first-time PIN setup) with optional Face ID / Touch ID.
struct ParentPINView: View {
    let onUnlock: () -> Void

    @AppStorage(ParentBiometricPreference.key) private var biometricEnabled = false
    @State private var pin = ""
    @State private var confirmation = ""
    @State private var message: String?
    @State private var hasPIN = ParentPINStore.read() != nil

    private var isSettingPIN: Bool { !hasPIN }

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 58))
                .foregroundStyle(.blue)
                .padding(.top, 20)

            Text(isSettingPIN ? "Set a Parent PIN" : "Grown-up area")
                .font(.title.bold())

            Text(isSettingPIN
                 ? "Choose a 4–6 digit PIN to protect shortcuts, app controls, and settings."
                 : "Enter your PIN, or use biometrics if enabled, to manage shortcuts and screen-time settings.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            SecureField("\(isSettingPIN ? "New " : "")PIN", text: $pin)
                .pinFieldStyle()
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
        onUnlock()
    }

    private func unlockWithBiometrics() {
        let context = LAContext()
        context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics,
                               localizedReason: "Unlock the Pylls Grown-ups area") { success, _ in
            DispatchQueue.main.async {
                if success {
                    finishUnlock()
                } else {
                    message = "Biometric unlock didn’t work. Enter your Parent PIN instead."
                }
            }
        }
    }
}

private extension View {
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

enum ParentBiometricPreference {
    static let key = "pylls.parent-biometric-unlock.v1"
}
