import SwiftUI

// MARK: - Parent features (Pyllot 0.2): quick actions, weekly report, chores, downtime,
// and "Customize <Name>'s Pylls". Every change is a `ParentAction` sent through the sync layer.

struct ParentQuickActionsCard: View {
    @EnvironmentObject private var store: PyllotStore
    let kid: PairedKid
    let snapshot: KidSnapshot
    @Binding var path: [PyllotRoute]

    private var paused: Bool { (snapshot.extras?.pausedUntil ?? .distantPast) > Date() }

    var body: some View {
        PyllotCard(title: "Quick actions", symbol: "bolt.fill", color: PyllotTheme.orange) {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                Button(paused ? "Resume" : "Pause now") {
                    store.send(paused ? .resume : .pauseNow(minutes: 0), to: kid.deviceID)
                }
                .buttonStyle(PillButtonStyle(color: paused ? PyllotTheme.green : PyllotTheme.red))
                Button("+15 min") {
                    store.send(.addTime(group: snapshot.ageGroup, minutes: 15), to: kid.deviceID)
                }
                .buttonStyle(PillButtonStyle(color: PyllotTheme.green))
                Button("Time’s up") {
                    store.send(.ping(kind: "timesup", message: "Time’s up! Please put Pylls away."), to: kid.deviceID)
                }
                .buttonStyle(PillButtonStyle(color: PyllotTheme.band))
                Button("Come to dinner") {
                    store.send(.ping(kind: "dinner", message: "Dinner’s ready! Come to the table."), to: kid.deviceID)
                }
                .buttonStyle(PillButtonStyle(color: PyllotTheme.orange))
            }
            VStack(spacing: 8) {
                link("Weekly report", .report(kid.deviceID))
                link("Chores (\(snapshot.extras?.chores.filter { $0.state == "done" }.count ?? 0) to approve)", .chores(kid.deviceID))
                link("Downtime schedule", .schedule(kid.deviceID))
                link("Customize \(kid.name)’s Pylls", .customize(kid.deviceID))
            }
        }
    }

    private func link(_ title: String, _ route: PyllotRoute) -> some View {
        Button { path.append(route) } label: {
            HStack {
                Text(title).font(PyllotTheme.rounded(15, .bold)).foregroundStyle(PyllotTheme.ink)
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.secondary)
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: Weekly report

struct WeeklyReportView: View {
    @EnvironmentObject private var store: PyllotStore
    let deviceID: String

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if let kid = store.kid(deviceID), let s = kid.snapshot {
                    let e = s.extras ?? KidExtras()
                    PyllotOutlinedText("\(kid.name)’s week", size: 30)
                    PyllotCard(title: "Screen time", symbol: "chart.bar.fill", color: PyllotTheme.band) {
                        let total = e.weekDays.reduce(0, +)
                        Text("\(total / 60) h \(total % 60) min this week").font(PyllotTheme.heavy(20)).foregroundStyle(PyllotTheme.ink)
                        DayBars(days: e.weekDays)
                    }
                    PyllotCard(title: "By category", symbol: "square.grid.2x2.fill", color: PyllotTheme.purple) {
                        if e.weekMinutesByKind.isEmpty { Text("Nothing yet this week.").foregroundStyle(.secondary) }
                        ForEach(e.weekMinutesByKind.sorted { $0.value > $1.value }, id: \.key) { pair in
                            HStack {
                                Text(pair.key)
                                Spacer()
                                Text("\(pair.value) min").monospacedDigit().foregroundStyle(.secondary)
                            }
                        }
                    }
                    PyllotCard(title: "Top apps & games", symbol: "star.fill", color: PyllotTheme.orange) {
                        if e.topItems.isEmpty { Text("Nothing yet this week.").foregroundStyle(.secondary) }
                        ForEach(e.topItems) { item in
                            HStack {
                                Text(item.name)
                                Text(item.kind).font(.caption).foregroundStyle(.secondary)
                                Spacer()
                                Text("\(item.minutes) min").monospacedDigit().foregroundStyle(.secondary)
                            }
                        }
                    }
                    PyllotCard(title: "Requests & streak", symbol: "hand.raised.fill", color: PyllotTheme.green) {
                        HStack {
                            stat("\(e.approvedThisWeek)", "approved")
                            stat("\(e.deniedThisWeek)", "declined")
                            stat("\(e.streak)", "day streak")
                            stat("\(e.stickersEarned)", "stickers")
                        }
                    }
                    Text("Sent by \(kid.name)’s Pylls · updated \(s.updated.formatted(date: .abbreviated, time: .shortened))")
                        .font(.footnote).foregroundStyle(.secondary)
                } else {
                    Text("Waiting for Pylls to send a report.").foregroundStyle(.secondary)
                }
            }
            .padding(18)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(PyllotTheme.cream.ignoresSafeArea())
        .navigationTitle("Weekly report")
        .pyllotInlineTitle()
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(PyllotTheme.heavy(24)).foregroundStyle(PyllotTheme.ink)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

struct DayBars: View {
    let days: [Int]

    var body: some View {
        let values = days.count == 7 ? days : [Int](repeating: 0, count: 7)
        let maxValue = max(values.max() ?? 1, 1)
        let labels = (0..<7).map { i -> String in
            let date = Calendar.current.date(byAdding: .day, value: i - 6, to: Date()) ?? Date()
            return String(date.formatted(.dateTime.weekday(.abbreviated)).prefix(2))
        }
        HStack(alignment: .bottom, spacing: 10) {
            ForEach(0..<7, id: \.self) { i in
                VStack(spacing: 4) {
                    Text("\(values[i])").font(.caption2).foregroundStyle(.secondary)
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(i == 6 ? PyllotTheme.orange : PyllotTheme.band)
                        .frame(height: max(4, CGFloat(values[i]) / CGFloat(maxValue) * 110))
                    Text(labels[i]).font(.caption2.weight(.bold)).foregroundStyle(PyllotTheme.ink)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 150, alignment: .bottom)
    }
}

// MARK: Chores

struct ChoresView: View {
    @EnvironmentObject private var store: PyllotStore
    let deviceID: String
    @State private var title = ""
    @State private var minutes = 10

    var body: some View {
        let chores = store.kid(deviceID)?.snapshot?.extras?.chores ?? []
        ScrollView {
            VStack(spacing: 16) {
                PyllotCard(title: "Add a chore", symbol: "plus.circle.fill", color: PyllotTheme.green) {
                    TextField("e.g. Feed the cat", text: $title).textFieldStyle(.roundedBorder)
                    Stepper("Earns \(minutes) bonus minutes", value: $minutes, in: 5...60, step: 5)
                    Button("Add chore") {
                        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !t.isEmpty else { return }
                        store.send(.addChore(LinkedChore(title: t, minutes: minutes)), to: deviceID)
                        title = ""
                    }
                    .buttonStyle(PillButtonStyle(color: PyllotTheme.green))
                }
                PyllotCard(title: "Chores", symbol: "checklist", color: PyllotTheme.band) {
                    if chores.isEmpty { Text("No chores yet.").foregroundStyle(.secondary) }
                    ForEach(chores) { chore in
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(chore.title).font(PyllotTheme.rounded(16, .bold)).foregroundStyle(PyllotTheme.ink)
                                Text("+\(chore.minutes) min · \(label(chore.state))").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if chore.state == "done" {
                                Button("Approve") { store.send(.approveChore(id: chore.id), to: deviceID) }
                                    .buttonStyle(PillButtonStyle(color: PyllotTheme.green))
                                Button("No") { store.send(.declineChore(id: chore.id), to: deviceID) }
                                    .buttonStyle(PillButtonStyle(color: PyllotTheme.red, filled: false))
                            } else {
                                Button("Remove") { store.send(.removeChore(id: chore.id), to: deviceID) }
                                    .buttonStyle(PillButtonStyle(color: PyllotTheme.red, filled: false))
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
                Text("Your kid marks a chore done in Pylls. When you approve it, Pylls adds the bonus minutes to today.")
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .padding(18)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(PyllotTheme.cream.ignoresSafeArea())
        .navigationTitle("Chores")
        .pyllotInlineTitle()
    }

    private func label(_ state: String) -> String {
        switch state {
        case "done": return "done, waiting for you"
        case "approved": return "approved"
        case "declined": return "declined"
        default: return "to do"
        }
    }
}

// MARK: Downtime schedule

struct DowntimeScheduleView: View {
    @EnvironmentObject private var store: PyllotStore
    let deviceID: String
    @State private var slots: [DowntimeSlot] = DowntimeSlot.defaults()
    @State private var saved = false

    var body: some View {
        Form {
            Section {
                ForEach($slots) { $slot in
                    VStack(alignment: .leading) {
                        Toggle(DowntimeSlot.weekdayNames[slot.weekday - 1], isOn: $slot.enabled)
                        if slot.enabled {
                            DatePicker("From", selection: minutes($slot.start), displayedComponents: .hourAndMinute)
                            DatePicker("Until", selection: minutes($slot.end), displayedComponents: .hourAndMinute)
                        }
                    }
                }
            } footer: {
                Text("During downtime Pylls shows its Wind-down screen (calm sounds and breathing) until downtime ends.")
            }
            Section {
                Button(saved ? "Sent to Pylls" : "Save schedule") {
                    store.send(.setSchedule(slots), to: deviceID)
                    saved = true
                }
            }
        }
        .navigationTitle("Downtime")
        .pyllotInlineTitle()
        .onAppear {
            if let s = store.kid(deviceID)?.snapshot?.extras?.schedule, s.count == 7 { slots = s }
        }
    }

    private func minutes(_ value: Binding<Int>) -> Binding<Date> {
        Binding(get: { PlaypodClock.date(fromMinutes: value.wrappedValue) },
                set: { value.wrappedValue = PlaypodClock.minutes(from: $0); saved = false })
    }
}

// MARK: Customize <Name>'s Pylls

struct CustomizeKidView: View {
    @EnvironmentObject private var store: PyllotStore
    let deviceID: String
    @State private var c: KidCustomization?
    @State private var tiles: [LinkedTile] = []
    @State private var sent = false

    var body: some View {
        Form {
            if let binding = Binding($c) {
                Section("Kid") {
                    TextField("Name", text: binding.kidName)
                    Picker("Age group", selection: binding.ageGroup) {
                        ForEach(PlaypodGroup.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                    TextField("Welcome message on Home", text: binding.welcomeMessage)
                }
                Section("Theme color") {
                    HStack(spacing: 12) {
                        ForEach(PlaypodThemeColor.all, id: \.id) { item in
                            Button { c?.themeColor = item.id } label: {
                                Circle().fill(item.color).frame(width: 34, height: 34)
                                    .overlay(Circle().stroke(PyllotTheme.ink, lineWidth: c?.themeColor == item.id ? 3 : 0))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(item.name)
                        }
                    }
                    Toggle("Liquid Glass look", isOn: binding.liquidGlass)
                }
                Section {
                    ForEach(tiles) { tile in
                        Toggle(tile.name, isOn: Binding(
                            get: { !(c?.hiddenTiles.contains(tile.id) ?? false) },
                            set: { show in
                                if show { c?.hiddenTiles.removeAll { $0 == tile.id } } else { c?.hiddenTiles.append(tile.id) }
                            }))
                    }
                    .onMove { from, to in tiles.move(fromOffsets: from, toOffset: to) }
                } header: {
                    Text("Home tiles (order and show/hide)")
                } footer: {
#if os(iOS)
                    Text("Tap Edit to drag tiles into a new order.")
#else
                    Text("Drag tiles into a new order.")
#endif
                }
                Section("Favorite subjects (matching games come first)") {
                    ForEach(KidCustomization.subjects, id: \.self) { subject in
                        Toggle(subject, isOn: Binding(
                            get: { c?.favoriteSubjects.contains(subject) ?? false },
                            set: { on in
                                if on { c?.favoriteSubjects.append(subject) } else { c?.favoriteSubjects.removeAll { $0 == subject } }
                            }))
                    }
                }
                Section("Reading level") {
                    Picker("Reading level", selection: binding.readingLevel) {
                        ForEach(KidCustomization.readingLevels, id: \.self) { Text($0).tag($0) }
                    }
                }
                Section("Kid features") {
                    Toggle("Sticker Book & streak", isOn: binding.stickers)
                    Toggle("Doodle pad", isOn: binding.doodle)
                    Toggle("Boredom Buster", isOn: binding.boredom)
                    Toggle("Wind-down", isOn: binding.windDown)
                }
                Section {
                    Button(sent ? "Sent to Pylls" : "Save to \(binding.wrappedValue.kidName)’s Pylls") {
                        guard var value = c else { return }
                        value.tileOrder = tiles.map(\.id)
                        store.send(.customize(value), to: deviceID)
                        sent = true
                    }
                }
            } else {
                Text("Waiting for Pylls to check in.").foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Customize \(store.kid(deviceID)?.name ?? "")’s Pylls")
        .pyllotInlineTitle()
#if os(iOS)
        .toolbar { EditButton() }
#endif
        .onAppear(perform: load)
        .onChange(of: c) { _ in sent = false }
    }

    private func load() {
        guard c == nil, let s = store.kid(deviceID)?.snapshot else { return }
        tiles = s.tiles
        if let existing = s.extras?.customization {
            c = existing
            c?.kidName = s.kidName
            c?.ageGroup = s.ageGroup
            let order = existing.tileOrder
            tiles.sort { (order.firstIndex(of: $0.id) ?? Int.max) < (order.firstIndex(of: $1.id) ?? Int.max) }
        } else {
            c = KidCustomization(kidName: s.kidName, ageGroup: s.ageGroup, themeColor: "blue", tileOrder: s.tiles.map(\.id),
                                 hiddenTiles: s.tiles.filter { !$0.onHome }.map(\.id), favoriteSubjects: [], readingLevel: "Any",
                                 welcomeMessage: "", liquidGlass: false, stickers: true, doodle: true, boredom: true, windDown: true)
        }
    }
}
