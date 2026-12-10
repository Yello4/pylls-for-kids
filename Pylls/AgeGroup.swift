import SwiftUI

/// Which Home layout Pylls shows. Chosen by a grown-up on first setup (after the
/// Parent PIN is created) and changeable in the Grown-ups area. All three layouts
/// read the same LauncherStore; switching never deletes anything.
enum AgeGroup: String, CaseIterable, Identifiable, Codable, Sendable {
    case little
    case kids
    case tweens

    var id: String { rawValue }

    static let storageKey = "pylls.age-group.v1"
    static let chosenKey = "pylls.age-group-chosen.v1"
    static let littleLabelsKey = "pylls.little-show-labels.v1"
    static let `default`: AgeGroup = .kids

    var title: String {
        switch self {
        case .little: return "Little Kids"
        case .kids: return "Kids"
        case .tweens: return "Tweens"
        }
    }

    var ages: String {
        switch self {
        case .little: return "Ages 2–4"
        case .kids: return "Ages 5–8"
        case .tweens: return "Ages 9–12"
        }
    }

    var summary: String {
        switch self {
        case .little:
            return "Up to 4 extra-big tiles, no typing, no Search. Ask Pyll is one big button with tap-to-hear questions."
        case .kids:
            return "Big round tiles, a friendly greeting, Search, and Ask Pyll."
        case .tweens:
            return "A compact grid, Search always at the top, and a books list."
        }
    }

    var symbol: String {
        switch self {
        case .little: return "teddybear.fill"
        case .kids: return "figure.and.child.holdinghands"
        case .tweens: return "backpack.fill"
        }
    }

    /// The saved group, or Kids.
    static var current: AgeGroup {
        AgeGroup(rawValue: UserDefaults.standard.string(forKey: storageKey) ?? "") ?? .default
    }
}

/// First-setup step shown right after the Parent PIN is created.
struct AgeGroupSetupView: View {
    let onDone: () -> Void

    @AppStorage(AgeGroup.storageKey) private var ageGroupRaw = AgeGroup.default.rawValue
    @AppStorage(AgeGroup.chosenKey) private var ageGroupChosen = false

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                Image(systemName: "person.2.fill")
                    .font(.system(size: 46))
                    .foregroundStyle(PyllsTheme.band)
                    .padding(.top, 16)
                Text("Who uses this device?")
                    .font(.title.bold())
                Text("Pick an age group. Each has its own Home layout. You can change it anytime in Grown-ups.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                ForEach(AgeGroup.allCases) { group in
                    AgeGroupCard(group: group, selected: ageGroupRaw == group.rawValue) {
                        ageGroupRaw = group.rawValue
                    }
                }

                Button {
                    ageGroupChosen = true
                    onDone()
                } label: {
                    Text("Continue").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding(.top, 6)
            }
            .padding(24)
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Age group")
    }
}

struct AgeGroupCard: View {
    let group: AgeGroup
    let selected: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: group.symbol)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .frame(width: 50, height: 50)
                    .background(PyllsTheme.band, in: Circle())
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(group.title).font(.headline)
                        Text(group.ages).font(.subheadline).foregroundStyle(.secondary)
                    }
                    Text(group.summary)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(selected ? PyllsTheme.band : Color.secondary)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.pyllsSecondaryBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(selected ? PyllsTheme.band : Color.clear, lineWidth: 2)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
