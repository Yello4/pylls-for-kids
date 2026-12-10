import SwiftUI
import FamilyControls

struct ParentGateView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 58))
                    .foregroundStyle(.blue)

                Text("Grown-up area")
                    .font(.title.bold())

                Text("Unlock to manage apps and screen-time settings.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)

                Button("Unlock") {
                    model.parentalModeLocked = false
                }
                .buttonStyle(.borderedProminent)

                if !model.parentalModeLocked {
                    NavigationLink("Manage allowed apps") {
                        AppPickerView()
                    }
                    .buttonStyle(.bordered)

                    NavigationLink("Parental settings") {
                        ParentalSettingsView()
                    }
                    .buttonStyle(.bordered)

                    Button("Lock controls", role: .destructive) {
                        model.parentalModeLocked = true
                    }
                }
            }
            .padding()
            .navigationTitle("Grown-ups")
        }
    }
}

struct AppPickerView: View {
    @EnvironmentObject var model: AppModel
    @State private var pickerPresented = false

    var body: some View {
        VStack(spacing: 20) {
            Text("Choose apps and categories to restrict")
                .multilineTextAlignment(.center)

            Button("Choose apps") {
                pickerPresented = true
            }
            .buttonStyle(.borderedProminent)

            Button("Apply restrictions") {
                model.saveSelection()
            }
            .buttonStyle(.bordered)

            Button("Remove all restrictions", role: .destructive) {
                model.clearRestrictions()
            }
        }
        .padding()
        .familyActivityPicker(isPresented: $pickerPresented, selection: $model.selectedApps)
        .navigationTitle("App controls")
    }
}

struct ParentalSettingsView: View {
    @AppStorage("PyllsDailyLimitMinutes") private var dailyLimit = 60
    @AppStorage("PyllsBedtimeEnabled") private var bedtimeEnabled = true

    var body: some View {
        Form {
            Stepper("Daily app limit: \(dailyLimit) min", value: $dailyLimit, in: 15...360, step: 15)
            Toggle("Bedtime mode", isOn: $bedtimeEnabled)

            Section("About restrictions") {
                Text("Family Controls requires the matching Apple entitlement and a compatible device. Some restrictions only work when the app is distributed through an approved family controls setup.")
            }
        }
        .navigationTitle("Settings")
    }
}
