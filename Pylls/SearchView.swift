import SwiftUI

/// The Search screen from the Search tile: filters the kid's apps and books.
struct SearchView: View {
    @EnvironmentObject private var library: LauncherStore
    @ObservedObject var opener: LinkOpener
    var ageGroup: AgeGroup = .kids
    let onAsk: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = DebugLaunch.searchQuery ?? ""

    private let appColumns = Array(repeating: GridItem(.flexible(), spacing: 16), count: 4)
    private let bookColumns = [GridItem(.adaptive(minimum: 110, maximum: 150), spacing: 22)]

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var apps: [KidAppShortcut] {
        library.shortcuts.filter { shortcut in
            !PyllsLink.isSearch(shortcut.urlString) &&
            (trimmedQuery.isEmpty || shortcut.name.localizedCaseInsensitiveContains(trimmedQuery))
        }
    }

    /// Web search with Google SafeSearch locked on (safe=active), opened inside Pylls.
    private var webURL: URL? {
        var components = URLComponents(string: "https://www.google.com/search")
        components?.queryItems = [URLQueryItem(name: "q", value: String(trimmedQuery.prefix(120))),
                                  URLQueryItem(name: "safe", value: "active")]
        return components?.url
    }

    private var books: [KidBook] {
        library.books(for: ageGroup).filter { trimmedQuery.isEmpty || $0.title.localizedCaseInsensitiveContains(trimmedQuery) }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                header
                VStack(alignment: .leading, spacing: 18) {
                    if !trimmedQuery.isEmpty, let webURL {
                        Button {
                            opener.websiteDestination = BrowserDestination(url: webURL)
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "globe")
                                    .font(.system(size: 22, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 44, height: 44)
                                    .background(LauncherPalette.gradient(at: LauncherPalette.searchPurple), in: Circle())
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Search the web for “\(trimmedQuery)”")
                                        .font(.system(size: 18, weight: .bold, design: .rounded))
                                        .foregroundStyle(PyllsTheme.ink)
                                        .lineLimit(2)
                                    Text("SafeSearch is always on")
                                        .font(.caption)
                                        .foregroundStyle(Color(white: 0.4))
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(12)
                            .background(Color.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .shadow(color: .black.opacity(0.12), radius: 4, x: 2, y: 3)
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 24)
                    }
                    OutlinedText("Apps", size: 44)
                        .padding(.top, 28)
                    if apps.isEmpty {
                        emptyText(trimmedQuery.isEmpty ? "No apps yet. A grown-up can add some." : "No apps match “\(trimmedQuery)”.")
                    } else {
                        LazyVGrid(columns: appColumns, spacing: 18) {
                            ForEach(apps) { shortcut in
                                Button {
                                    opener.open(shortcut)
                                } label: {
                                    ShortcutIconView(shortcut: shortcut, santaHat: true)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(shortcut.name)
                            }
                        }
                    }

                    OutlinedText("Books", size: 44)
                        .padding(.top, 22)
                    if books.isEmpty {
                        emptyText(trimmedQuery.isEmpty ? "No books yet. A grown-up can add some." : "No books match “\(trimmedQuery)”.")
                    } else {
                        LazyVGrid(columns: bookColumns, alignment: .leading, spacing: 22) {
                            ForEach(books) { book in
                                Button {
                                    opener.open(book)
                                } label: {
                                    BookCoverView(book: book)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(book.title)
                            }
                        }
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
                .frame(maxWidth: 640, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
        }
        .background(
            // Blue behind the status bar and header, cream below.
            VStack(spacing: 0) {
                PyllsTheme.band.frame(height: 260)
                PyllsTheme.cream
            }
            .ignoresSafeArea()
        )
        .safeAreaInset(edge: .bottom, spacing: 0) {
            AskPyllBar(onTap: onAsk)
        }
#if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
#endif
    }

    private var header: some View {
        VStack(spacing: 22) {
            HStack {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(PyllsTheme.band)
                        .frame(width: 40, height: 40)
                        .background(Color.white, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back to Home")
                Spacer()
            }

            HStack(spacing: 4) {
                Group {
                    if let art = BundledArt.image(named: "tile-search") {
                        Image(platformImage: art)
                            .resizable()
                            .scaledToFit()
                    } else {
                        ZStack {
                            Circle().fill(LauncherPalette.gradient(at: LauncherPalette.searchPurple))
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 44, weight: .bold))
                                .foregroundStyle(Color.white)
                        }
                    }
                }
                .frame(width: 104, height: 104)
                .accessibilityHidden(true)

                OutlinedText("Search", size: 46)
                    .padding(.top, 30)
            }

            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(Color(white: 0.4))
                TextField("", text: $query, prompt: Text("Find an app, book, or anything").foregroundColor(Color(white: 0.6)))
                    .textFieldStyle(.plain)
                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                    .foregroundStyle(PyllsTheme.ink)
                    .autocorrectionDisabled()
                    .accessibilityLabel("Search apps and books")
            }
            .padding(.horizontal, 20)
            .frame(maxWidth: 560, minHeight: 56)
            .background(Color.white, in: Capsule())
            .shadow(color: .black.opacity(0.18), radius: 6, x: 3, y: 4)
        }
        .padding(.horizontal, 24)
        .padding(.top, 8)
        .padding(.bottom, 26)
        .frame(maxWidth: .infinity)
        .background(PyllsTheme.band.ignoresSafeArea(edges: .top))
    }

    private func emptyText(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 16, weight: .semibold, design: .rounded))
            .foregroundStyle(Color(white: 0.35))
    }
}
