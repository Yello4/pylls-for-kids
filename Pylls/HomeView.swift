import SwiftUI

struct RootView: View {
    var body: some View {
        TabView {
            HomeView()
                .tabItem { Label("Home", systemImage: "house.fill") }

            AIView()
                .tabItem { Label("Ask Pyll", systemImage: "sparkles") }

            ParentGateView()
                .tabItem { Label("Grown-ups", systemImage: "lock.fill") }
        }
        .tint(.blue)
    }
}

struct HomeView: View {
    let tiles: [Tile] = [
        Tile("Drawing", "paintbrush.pointed.fill", .orange),
        Tile("Stories", "book.fill", .purple),
        Tile("Learning", "lightbulb.fill", .yellow),
        Tile("Music", "music.note", .pink),
        Tile("Messages", "bubble.left.and.bubble.right.fill", .green),
        Tile("Help", "questionmark.circle.fill", .blue)
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Welcome to Pylls")
                        .font(.largeTitle.bold())

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 16)], spacing: 16) {
                        ForEach(tiles) { tile in
                            VStack(spacing: 12) {
                                Image(systemName: tile.systemImage)
                                    .font(.system(size: 38, weight: .semibold))
                                Text(tile.title)
                                    .font(.headline)
                            }
                            .frame(maxWidth: .infinity, minHeight: 130)
                            .foregroundStyle(.white)
                            .background(tile.color)
                            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                        }
                    }
                }
                .padding()
            }
            .navigationTitle("Pylls")
        }
    }
}

struct Tile: Identifiable {
    let id = UUID()
    let title: String
    let systemImage: String
    let color: Color

    init(_ title: String, _ systemImage: String, _ color: Color) {
        self.title = title
        self.systemImage = systemImage
        self.color = color
    }
}
