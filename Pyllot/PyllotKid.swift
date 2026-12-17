import SwiftUI

struct KidDetailView: View {
    @EnvironmentObject private var store: PyllotStore
    let deviceID: String
    @Binding var path: [PyllotRoute]

    @State private var newWebsite = ""
    @State private var newTileName = ""
    @State private var newTileURL = ""
    @State private var newTileKind = "website"
    @State private var newBookTitle = ""
    @State private var newBookURL = ""
    @State private var aiKey = ""
    @State private var newPIN = ""
    @State private var confirmUnlink = false
    @State private var approving: LinkedRequest?

    var body: some View {
        Group {
            if let kid = store.kid(deviceID) {
                content(kid)
            } else {
                Text("This kid isn’t paired anymore.").foregroundStyle(.secondary)
            }
        }
        .background(PyllotTheme.cream.ignoresSafeArea())
        .navigationTitle(store.kid(deviceID)?.name ?? "Kid")
        .pyllotInlineTitle()
        .sheet(item: $approving) { request in
            ApproveRequestSheet(request: request) { tile in
                store.send(.approveRequest(id: request.id, tile: tile), to: deviceID)
                approving = nil
            }
        }
    }

    private func send(_ action: ParentAction) { store.send(action, to: deviceID) }

    @ViewBuilder
    private func content(_ kid: PairedKid) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 16) {
                    HStack(spacing: 14) {
                        KidAvatar(name: kid.name, group: kid.snapshot?.group ?? .kids)
                        VStack(alignment: .leading, spacing: 2) {
                            PyllotOutlinedText(kid.name, size: 34)
                            if let s = kid.snapshot {
                                Text("\(s.group.title) · \(s.group.ages) · Pylls \(s.appVersion)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                    }
                    if !kid.outbox.isEmpty {
                        Label("\(kid.outbox.count) change\(kid.outbox.count == 1 ? "" : "s") waiting for Pylls to pick up", systemImage: "arrow.triangle.2.circlepath")
                            .font(.footnote)
                            .foregroundStyle(PyllotTheme.deepBlue)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if let s = kid.snapshot {
                        ParentQuickActionsCard(kid: kid, snapshot: s, path: $path)
                        requestsCard(s).id("requests")
                        screenTimeCard(s)
                        appsCard(s)
                        gamesCard(s)
                        booksCard(s)
                        websitesCard(s)
                        wishListCard(s, kid: kid)
                        activityCard(s)
                        settingsCard(s).id("settings")
                    } else {
                        PyllotCard(title: "Waiting for Pylls", symbol: "hourglass", color: PyllotTheme.band) {
                            Text("Open Pylls on \(kid.name)’s device. It checks in every 30 seconds while it’s open.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Button(role: .destructive) { confirmUnlink = true } label: {
                        Text("Unlink \(kid.name)").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PillButtonStyle(color: PyllotTheme.red, filled: false))
                    .padding(.top, 6)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .onAppear {
                if PyllotDebug.screen == "kid-settings" {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { proxy.scrollTo("settings", anchor: .top) }
                }
            }
        }
        .refreshable { store.sync() }
        .confirmationDialog("Unlink \(kid.name)?", isPresented: $confirmUnlink, titleVisibility: .visible) {
            Button("Unlink", role: .destructive) {
                store.unlink(kid)
                path.removeAll()
            }
        } message: {
            Text("Pyllot stops seeing and changing \(kid.name)’s Pylls. Pylls keeps its settings.")
        }
    }

    // MARK: Requests

    @ViewBuilder
    private func requestsCard(_ s: KidSnapshot) -> some View {
        PyllotCard(title: "Requests", symbol: "hand.raised.fill", color: PyllotTheme.orange) {
            if s.requests.isEmpty {
                Text("Nothing to approve. When \(s.kidName) taps Ask a grown-up in Pylls, it shows up here.")
                    .font(.subheadline).foregroundStyle(.secondary)
            } else {
                ForEach(s.requests) { request in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(request.text)
                            .font(PyllotTheme.rounded(16, .bold))
                            .foregroundStyle(PyllotTheme.ink)
                        Text(request.date.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption).foregroundStyle(.secondary)
                        HStack {
                            Button("Approve") { approving = request }
                                .buttonStyle(PillButtonStyle(color: PyllotTheme.green))
                            if isMoreTime(request.text) {
                                Button("+15 min") {
                                    send(.addTime(group: s.ageGroup, minutes: 15))
                                    send(.approveRequest(id: request.id, tile: nil))
                                }
                                .buttonStyle(PillButtonStyle(color: PyllotTheme.band, filled: false))
                            }
                            Button("Decline") { send(.denyRequest(id: request.id)) }
                                .buttonStyle(PillButtonStyle(color: PyllotTheme.red, filled: false))
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(PyllotTheme.cream, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
            }
        }
    }

    private func isMoreTime(_ text: String) -> Bool {
        let t = text.lowercased()
        return t.contains("minute") || t.contains("more time")
    }

    // MARK: Screen time

    @ViewBuilder
    private func screenTimeCard(_ s: KidSnapshot) -> some View {
        PyllotCard(title: "Screen time", symbol: "hourglass", color: PyllotTheme.band) {
            if s.dailyLimitMinutes > 0 {
                HStack(alignment: .firstTextBaseline) {
                    Text("\(s.usedMinutesToday)")
                        .font(PyllotTheme.heavy(34))
                        .foregroundStyle(PyllotTheme.ink)
                    Text("of \(s.dailyLimitMinutes + s.extraMinutesToday) min today")
                        .font(.subheadline).foregroundStyle(.secondary)
                    Spacer()
                    if let left = s.minutesLeft {
                        Text(left == 0 ? "TIME’S UP" : "\(left) LEFT")
                            .font(PyllotTheme.heavy(14))
                            .foregroundStyle(left == 0 ? PyllotTheme.red : PyllotTheme.deepBlue)
                    }
                }
                UsageBar(used: s.usedMinutesToday, limit: s.dailyLimitMinutes + s.extraMinutesToday)
            } else {
                Text("\(s.usedMinutesToday) min today. No daily limit set.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }

            Stepper(value: Binding(get: { s.dailyLimitMinutes },
                                   set: { send(.setDailyLimit(group: s.ageGroup, minutes: $0)) }),
                    in: 0...480, step: 15) {
                Text(s.dailyLimitMinutes == 0 ? "Daily limit: none" : "Daily limit: \(s.dailyLimitMinutes) min")
                    .font(PyllotTheme.rounded(15))
            }

            HStack(spacing: 10) {
                Button("+15 min") { send(.addTime(group: s.ageGroup, minutes: 15)) }
                    .buttonStyle(PillButtonStyle(color: PyllotTheme.band, filled: false))
                Button("+30 min") { send(.addTime(group: s.ageGroup, minutes: 30)) }
                    .buttonStyle(PillButtonStyle(color: PyllotTheme.band, filled: false))
                Spacer()
                Button("Time’s up") { send(.timesUp(group: s.ageGroup)) }
                    .buttonStyle(PillButtonStyle(color: PyllotTheme.red))
                    .disabled(s.dailyLimitMinutes == 0)
            }
            if s.dailyLimitMinutes == 0 {
                Text("Time’s up needs a daily limit.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Divider()
            Toggle(isOn: Binding(get: { s.bedtimeEnabled },
                                 set: { send(.setBedtime(group: s.ageGroup, enabled: $0, start: s.bedtimeStart, end: s.bedtimeEnd)) })) {
                Text("Bedtime").font(PyllotTheme.rounded(15))
            }
            if s.bedtimeEnabled {
                DatePicker("Starts", selection: Binding(
                    get: { PlaypodClock.date(fromMinutes: s.bedtimeStart) },
                    set: { send(.setBedtime(group: s.ageGroup, enabled: true, start: PlaypodClock.minutes(from: $0), end: s.bedtimeEnd)) }),
                           displayedComponents: .hourAndMinute)
                DatePicker("Ends", selection: Binding(
                    get: { PlaypodClock.date(fromMinutes: s.bedtimeEnd) },
                    set: { send(.setBedtime(group: s.ageGroup, enabled: true, start: s.bedtimeStart, end: PlaypodClock.minutes(from: $0))) }),
                           displayedComponents: .hourAndMinute)
            }
        }
    }

    // MARK: Apps, games, books, websites

    @ViewBuilder
    private func tileRow(_ tile: LinkedTile, symbol: String, color: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(color, in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(tile.name).font(PyllotTheme.rounded(15))
                Text(tile.urlString).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Button { send(.removeTile(id: tile.id)) } label: {
                Image(systemName: "minus.circle.fill").foregroundStyle(PyllotTheme.red)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(tile.name)")
        }
    }

    @ViewBuilder
    private func appsCard(_ s: KidSnapshot) -> some View {
        PyllotCard(title: "Apps & sites", symbol: "square.grid.2x2.fill", color: PyllotTheme.deepBlue) {
            if s.tiles.isEmpty {
                Text("No tiles yet.").font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(s.tiles) { tile in
                tileRow(tile, symbol: tile.kind == "website" ? "globe" : "app.fill",
                        color: tile.kind == "website" ? PyllotTheme.green : PyllotTheme.band)
            }
            Divider()
            Picker("Kind", selection: $newTileKind) {
                Text("Website").tag("website")
                Text("App link").tag("app")
                Text("Web game").tag("game")
            }
            .pickerStyle(.segmented)
            TextField("Name", text: $newTileName)
                .textFieldStyle(.roundedBorder)
            TextField(newTileKind == "app" ? "App link (e.g. duolingo://)" : "https://…", text: $newTileURL)
                .textFieldStyle(.roundedBorder)
                .pyllotPlainInput()
            Button("Add tile") {
                var url = newTileURL.trimmingCharacters(in: .whitespacesAndNewlines)
                if newTileKind != "app" && !url.lowercased().hasPrefix("http") { url = "https://" + url }
                send(.addTile(LinkedTile(name: newTileName.trimmingCharacters(in: .whitespaces), urlString: url, kind: newTileKind)))
                newTileName = ""; newTileURL = ""
            }
            .buttonStyle(PillButtonStyle())
            .disabled(newTileName.trimmingCharacters(in: .whitespaces).isEmpty || newTileURL.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    @ViewBuilder
    private func gamesCard(_ s: KidSnapshot) -> some View {
        PyllotCard(title: "Games (\(s.group.title))", symbol: "gamecontroller.fill", color: PyllotTheme.red) {
            if s.games.isEmpty {
                Text("No games yet. Add a web game above.").font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(s.games) { game in
                tileRow(game, symbol: "gamecontroller.fill", color: PyllotTheme.red)
            }
        }
    }

    @ViewBuilder
    private func booksCard(_ s: KidSnapshot) -> some View {
        PyllotCard(title: "Books", symbol: "book.fill", color: PyllotTheme.orange) {
            if s.books.isEmpty {
                Text("No books yet.").font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(s.books) { book in
                HStack {
                    Image(systemName: book.isPDF ? "doc.richtext.fill" : "book.closed.fill")
                        .foregroundStyle(PyllotTheme.orange)
                    Text(book.title).font(PyllotTheme.rounded(15))
                    Spacer()
                    Button { send(.removeBook(id: book.id)) } label: {
                        Image(systemName: "minus.circle.fill").foregroundStyle(PyllotTheme.red)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove \(book.title)")
                }
            }
            Divider()
            TextField("Book title", text: $newBookTitle).textFieldStyle(.roundedBorder)
            TextField("Link to read it (https://…)", text: $newBookURL)
                .textFieldStyle(.roundedBorder)
                .pyllotPlainInput()
            Button("Add book link") {
                send(.addBook(title: newBookTitle.trimmingCharacters(in: .whitespaces),
                              urlString: newBookURL.trimmingCharacters(in: .whitespaces)))
                newBookTitle = ""; newBookURL = ""
            }
            .buttonStyle(PillButtonStyle(color: PyllotTheme.orange))
            .disabled(newBookTitle.trimmingCharacters(in: .whitespaces).isEmpty || newBookURL.trimmingCharacters(in: .whitespaces).isEmpty)
            Text("PDF books are added in Pylls itself (files stay on the kid’s device).")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func websitesCard(_ s: KidSnapshot) -> some View {
        PyllotCard(title: "Websites", symbol: "globe", color: PyllotTheme.green) {
            Toggle(isOn: Binding(get: { s.approvedSitesEnabled }, set: { send(.setApprovedSites(enabled: $0)) })) {
                Text("Approved sites only (Tweens)").font(PyllotTheme.rounded(15))
            }
            ForEach(s.approvedDomains, id: \.self) { domain in
                HStack {
                    Text(domain).font(PyllotTheme.rounded(15, .medium))
                    Spacer()
                    Button { send(.removeWebsite(domain)) } label: {
                        Image(systemName: "minus.circle.fill").foregroundStyle(PyllotTheme.red)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove \(domain)")
                }
            }
            HStack {
                TextField("Add a site, e.g. scratch.mit.edu", text: $newWebsite)
                    .textFieldStyle(.roundedBorder)
                    .pyllotPlainInput()
                Button("Add") {
                    var d = newWebsite.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    if let url = URL(string: d.contains("://") ? d : "https://" + d), let host = url.host { d = host }
                    if d.hasPrefix("www.") { d.removeFirst(4) }
                    if d.contains(".") { send(.addWebsite(d)) }
                    newWebsite = ""
                }
                .buttonStyle(PillButtonStyle(color: PyllotTheme.green))
            }
        }
    }

    @ViewBuilder
    private func wishListCard(_ s: KidSnapshot, kid: PairedKid) -> some View {
        PyllotCard(title: "Wish list", symbol: "gift.fill", color: PyllotTheme.purple) {
            if s.wishes.isEmpty {
                Text("\(s.kidName) hasn’t added any wishes yet.").font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(s.wishes) { wish in
                let bought = kid.boughtWishes.contains(wish.id)
                Button { store.toggleBought(wish, for: deviceID) } label: {
                    HStack {
                        Image(systemName: bought ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(bought ? PyllotTheme.green : Color(white: 0.6))
                            .font(.system(size: 20))
                        Text(wish.text)
                            .font(PyllotTheme.rounded(15, .medium))
                            .strikethrough(bought)
                            .foregroundStyle(bought ? Color.secondary : PyllotTheme.ink)
                        Spacer()
                        if bought {
                            Text("BOUGHT").font(PyllotTheme.heavy(11)).foregroundStyle(PyllotTheme.green)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Text("Bought marks stay in Pyllot. \(s.kidName) never sees them.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func activityCard(_ s: KidSnapshot) -> some View {
        PyllotCard(title: "Today’s activity", symbol: "list.bullet.rectangle.fill", color: Color(white: 0.45)) {
            if s.activity.isEmpty {
                Text("Nothing opened yet.").font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(s.activity.prefix(8)) { entry in
                HStack {
                    Text(entry.name).font(PyllotTheme.rounded(14, .medium))
                    Spacer()
                    Text(entry.start.formatted(date: .omitted, time: .shortened))
                        .font(.caption).foregroundStyle(.secondary)
                    if let secs = entry.seconds {
                        Text("\(max(1, secs / 60)) min")
                            .font(.caption.bold()).foregroundStyle(PyllotTheme.deepBlue)
                            .frame(width: 54, alignment: .trailing)
                    }
                }
            }
        }
    }

    // MARK: Pylls settings from afar

    @ViewBuilder
    private func settingsCard(_ s: KidSnapshot) -> some View {
        PyllotCard(title: "Pylls settings", symbol: "slider.horizontal.3", color: PyllotTheme.band) {
            Text("Age mode").font(.caption).foregroundStyle(.secondary)
            Picker("Age mode", selection: Binding(get: { s.ageGroup }, set: { send(.setAgeGroup($0)) })) {
                ForEach(PlaypodGroup.allCases) { g in Text(g.title).tag(g.rawValue) }
            }
            .pickerStyle(.segmented)

            Text("Holiday theme").font(.caption).foregroundStyle(.secondary)
            Picker("Holiday theme", selection: Binding(get: { s.holidayMode }, set: { send(.setHolidayMode($0)) })) {
                Text("Auto").tag("auto")
                Text("On").tag("on")
                Text("Off").tag("off")
            }
            .pickerStyle(.segmented)

            Divider()
            HStack {
                Text("Pyll AI key").font(PyllotTheme.rounded(15))
                Spacer()
                Text(s.aiConfigured ? "Set" : "Not set")
                    .font(.caption.bold())
                    .foregroundStyle(s.aiConfigured ? PyllotTheme.green : Color.secondary)
            }
            HStack {
                SecureField("Paste a new key", text: $aiKey)
                    .textFieldStyle(.roundedBorder)
                Button("Send") { send(.setAIKey(aiKey)); aiKey = "" }
                    .buttonStyle(PillButtonStyle())
                    .disabled(aiKey.trimmingCharacters(in: .whitespaces).count < 10)
            }
            Divider()
            HStack {
                Text("Parent PIN").font(PyllotTheme.rounded(15))
                Spacer()
                Text(s.pinSet ? "Set" : "Not set")
                    .font(.caption.bold())
                    .foregroundStyle(s.pinSet ? PyllotTheme.green : Color.secondary)
            }
            HStack {
                SecureField("New PIN (4–8 digits)", text: $newPIN)
                    .textFieldStyle(.roundedBorder)
                    .pyllotNumberPad()
                Button("Change") { send(.setParentPIN(newPIN)); newPIN = "" }
                    .buttonStyle(PillButtonStyle())
                    .disabled(!(4...8).contains(newPIN.count) || !newPIN.allSatisfy(\.isNumber))
            }
            Text("Keys and PINs are saved in the kid device’s Keychain once Pylls picks them up.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// Approve a request, optionally adding a tile for it in one step.
struct ApproveRequestSheet: View {
    let request: LinkedRequest
    let onApprove: (LinkedTile?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var addTile = false
    @State private var name = ""
    @State private var url = ""
    @State private var kind = "website"

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(request.text).font(PyllotTheme.rounded(17, .bold))
                } header: {
                    Text("Request")
                }
                Section {
                    Toggle("Add a tile for it", isOn: $addTile)
                    if addTile {
                        Picker("Kind", selection: $kind) {
                            Text("Website").tag("website")
                            Text("App link").tag("app")
                            Text("Web game").tag("game")
                        }
                        TextField("Name", text: $name)
                        TextField(kind == "app" ? "App link or App Store page" : "https://…", text: $url)
                            .pyllotPlainInput()
                    }
                } footer: {
                    Text("The tile appears in Pylls the next time it checks in.")
                }
            }
            .navigationTitle("Approve")
            .pyllotInlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Approve") {
                        var tile: LinkedTile?
                        if addTile, !name.isEmpty, !url.isEmpty {
                            var link = url.trimmingCharacters(in: .whitespacesAndNewlines)
                            if kind != "app" && !link.lowercased().hasPrefix("http") { link = "https://" + link }
                            tile = LinkedTile(name: name, urlString: link, kind: kind)
                        }
                        onApprove(tile)
                        dismiss()
                    }
                }
            }
        }
        .onAppear { name = Self.guessName(request.text) }
#if os(macOS)
        .frame(minWidth: 420, minHeight: 380)
#endif
    }

    /// "Can I get Toca Boca World?" → "Toca Boca World"
    static func guessName(_ text: String) -> String {
        var t = text.trimmingCharacters(in: CharacterSet(charactersIn: " ?!."))
        for prefix in ["Can I get ", "Can I have ", "Can I add ", "Can I play ", "Please add ", "I want "] {
            if t.lowercased().hasPrefix(prefix.lowercased()) { t = String(t.dropFirst(prefix.count)) }
        }
        return t
    }
}
