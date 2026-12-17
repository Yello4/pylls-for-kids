import SwiftUI
import AVFoundation

/// Says words out loud with the system voice (no audio files, works offline).
@MainActor
final class LearnSpeaker {
    static let shared = LearnSpeaker()
    private let synth = AVSpeechSynthesizer()
    private var configured = false

    func say(_ text: String) {
#if os(iOS)
        if !configured {
            configured = true
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
            try? AVAudioSession.sharedInstance().setActive(true)
        }
#endif
        if synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
        let utterance = AVSpeechUtterance(string: text)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.85
        utterance.pitchMultiplier = 1.15
        utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
        synth.speak(utterance)
    }
}

/// Little Kids' offline "Learn" area: tap-only mini activities.
struct LearnView: View {
    @Environment(\.dismiss) private var dismiss

    private let columns = [GridItem(.flexible(), spacing: 20), GridItem(.flexible(), spacing: 20)]

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                HStack {
                    LearnBackButton { dismiss() }
                    Spacer()
                }
                OutlinedText("Learn", size: 52)
                LazyVGrid(columns: columns, spacing: 20) {
                    NavigationLink { ABCView() } label: {
                        LearnCard(title: "ABC", symbol: "textformat.abc", color: Color(red: 0.91, green: 0.30, blue: 0.24))
                    }
                    NavigationLink { NumbersView() } label: {
                        LearnCard(title: "123", symbol: "number", color: Color(red: 0.18, green: 0.55, blue: 0.88))
                    }
                    NavigationLink { ColorsView() } label: {
                        LearnCard(title: "COLORS", symbol: "paintpalette.fill", color: Color(red: 0.55, green: 0.38, blue: 0.85))
                    }
                    NavigationLink { AnimalsView() } label: {
                        LearnCard(title: "ANIMALS", symbol: "pawprint.fill", color: Color(red: 0.36, green: 0.65, blue: 0.30))
                    }
                    // Holiday theme only: tap ornaments on a tree to count 1–10.
                    if HolidayTheme.isActiveNow {
                        NavigationLink { OrnamentsCountingView() } label: {
                            LearnCard(title: "ORNAMENTS", symbol: "tree.fill", color: Color(red: 0.78, green: 0.12, blue: 0.16))
                        }
                    }
                }
                .buttonStyle(.plain)
                .frame(maxWidth: 520)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
        }
        .background(LinearGradient(colors: [PyllsTheme.sunny, PyllsTheme.cream], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
#if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
#endif
        // Opening a learning item earns today's sticker (Sticker Book).
        .onAppear { KidFunStore.shared.earnToday() }
    }
}

private struct LearnBackButton: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: "chevron.left")
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(PyllsTheme.band)
                .frame(width: 60, height: 60)
                .background(Color.white, in: Circle())
                .shadow(color: .black.opacity(0.1), radius: 3, y: 1)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Back")
    }
}

private struct LearnCard: View {
    let title: String
    let symbol: String
    let color: Color

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 54, weight: .bold))
                .foregroundStyle(Color.white)
                .frame(maxWidth: .infinity)
                .aspectRatio(1, contentMode: .fit)
                .background(color, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
                .shadow(color: color.opacity(0.35), radius: 8, y: 4)
            Text(title)
                .font(PyllsTheme.heavy(22))
                .foregroundStyle(PyllsTheme.ink)
        }
        .contentShape(Rectangle())
    }
}

/// Shared frame for each activity: back button, title, big "now showing" area.
private struct ActivityScreen<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                HStack {
                    LearnBackButton { dismiss() }
                    Spacer()
                }
                OutlinedText(title, size: 40)
                content()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
            .frame(maxWidth: 600)
            .frame(maxWidth: .infinity)
        }
        .background(PyllsTheme.cream.ignoresSafeArea())
#if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
#endif
    }
}

// MARK: ABCs

private struct ABCView: View {
    private static let words = ["Apple", "Ball", "Cat", "Dog", "Egg", "Fish", "Goat", "Hat", "Igloo", "Juice",
                                "Kite", "Lion", "Moon", "Nest", "Octopus", "Pig", "Queen", "Rainbow", "Sun",
                                "Tree", "Umbrella", "Violin", "Whale", "Xylophone", "Yo-yo", "Zebra"]
    private static let letters = (0..<26).map { String(UnicodeScalar(UInt8(65 + $0))) }
    @State private var selected = 0
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 5)

    var body: some View {
        ActivityScreen(title: "ABC") {
            VStack(spacing: 4) {
                Text(Self.letters[selected] + Self.letters[selected].lowercased())
                    .font(.system(size: 96, weight: .black, design: .rounded))
                    .foregroundStyle(LauncherPalette.color(at: selected))
                Text(Self.words[selected].uppercased())
                    .font(PyllsTheme.heavy(30))
                    .foregroundStyle(PyllsTheme.ink)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .onTapGesture { speak(selected) }

            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(0..<26, id: \.self) { index in
                    Button {
                        selected = index
                        speak(index)
                    } label: {
                        Text(Self.letters[index])
                            .font(.system(size: 30, weight: .black, design: .rounded))
                            .foregroundStyle(Color.white)
                            .frame(maxWidth: .infinity, minHeight: 58)
                            .background(LauncherPalette.gradient(at: index), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(Self.letters[index]) is for \(Self.words[index])")
                }
            }
        }
    }

    private func speak(_ index: Int) {
        LearnSpeaker.shared.say("\(Self.letters[index]). \(Self.letters[index]) is for \(Self.words[index]).")
    }
}

// MARK: Numbers 1–10

private struct NumbersView: View {
    @State private var number = 3
    @State private var counted: Set<Int> = []
    private let numberColumns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 5)
    private let dotColumns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 5)

    var body: some View {
        ActivityScreen(title: "123") {
            LazyVGrid(columns: numberColumns, spacing: 10) {
                ForEach(1...10, id: \.self) { n in
                    Button {
                        number = n
                        counted = []
                        LearnSpeaker.shared.say("\(n). Tap the stars to count to \(n).")
                    } label: {
                        Text("\(n)")
                            .font(.system(size: 30, weight: .black, design: .rounded))
                            .foregroundStyle(n == number ? Color.white : PyllsTheme.ink)
                            .frame(maxWidth: .infinity, minHeight: 58)
                            .background(n == number ? PyllsTheme.band : Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            Text(counted.count == number ? "\(number)! GREAT COUNTING!" : "COUNT: \(counted.count)")
                .font(PyllsTheme.heavy(28))
                .foregroundStyle(PyllsTheme.ink)
                .padding(.top, 6)
            LazyVGrid(columns: dotColumns, spacing: 12) {
                ForEach(0..<number, id: \.self) { index in
                    Button {
                        guard !counted.contains(index) else { return }
                        counted.insert(index)
                        let count = counted.count
                        LearnSpeaker.shared.say(count == number ? "\(count)! Great counting!" : "\(count)")
                    } label: {
                        Image(systemName: counted.contains(index) ? "star.fill" : "star")
                            .font(.system(size: 44, weight: .bold))
                            .foregroundStyle(counted.contains(index) ? Color.yellow : Color(white: 0.6))
                            .frame(maxWidth: .infinity, minHeight: 64)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(14)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
    }
}

// MARK: Colors

private struct ColorsView: View {
    private static let colors: [(String, Color)] = [
        ("Red", .red), ("Orange", .orange), ("Yellow", .yellow), ("Green", .green),
        ("Blue", .blue), ("Purple", .purple), ("Pink", .pink), ("Brown", .brown),
        ("Black", .black), ("White", .white)
    ]
    @State private var selected = 0
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 14), count: 2)

    var body: some View {
        ActivityScreen(title: "Colors") {
            Text(Self.colors[selected].0.uppercased())
                .font(PyllsTheme.heavy(40))
                .foregroundStyle(PyllsTheme.ink)
            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(Self.colors.indices, id: \.self) { index in
                    Button {
                        selected = index
                        LearnSpeaker.shared.say(Self.colors[index].0)
                    } label: {
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .fill(Self.colors[index].1)
                            .frame(height: 96)
                            .overlay(
                                RoundedRectangle(cornerRadius: 24, style: .continuous)
                                    .stroke(index == selected ? PyllsTheme.ink : Color(white: 0.85), lineWidth: index == selected ? 5 : 1)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Self.colors[index].0)
                }
            }
        }
    }
}

// MARK: Animal sounds

private struct AnimalsView: View {
    private static let animals: [(emoji: String, name: String, sound: String)] = [
        ("🐮", "cow", "moo"), ("🐶", "dog", "woof woof"), ("🐱", "cat", "meow"),
        ("🦆", "duck", "quack quack"), ("🐑", "sheep", "baa"), ("🐷", "pig", "oink oink"),
        ("🦁", "lion", "roar"), ("🐴", "horse", "neigh"), ("🐸", "frog", "ribbit"), ("🦉", "owl", "hoo hoo")
    ]
    @State private var selected: Int?
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 14), count: 2)

    var body: some View {
        ActivityScreen(title: "Animals") {
            Text(selected.map { "THE \(Self.animals[$0].name.uppercased()) SAYS \(Self.animals[$0].sound.uppercased())!" } ?? "TAP AN ANIMAL!")
                .font(PyllsTheme.heavy(24))
                .foregroundStyle(PyllsTheme.ink)
                .multilineTextAlignment(.center)
                .frame(minHeight: 64)
            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(Self.animals.indices, id: \.self) { index in
                    Button {
                        selected = index
                        let animal = Self.animals[index]
                        LearnSpeaker.shared.say("The \(animal.name) says \(animal.sound)!")
                    } label: {
                        Text(Self.animals[index].emoji)
                            .font(.system(size: 64))
                            .frame(maxWidth: .infinity, minHeight: 110)
                            .background(index == selected ? PyllsTheme.sunny : Color.white,
                                        in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Self.animals[index].name)
                }
            }
        }
    }
}

/// The wide "Learn" tile on the Little Kids Home.
struct LearnTile: View {
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 16) {
                Image(systemName: "textformat.abc")
                    .font(.system(size: 36, weight: .bold))
                    .foregroundStyle(Color.white)
                    .frame(width: 76, height: 76)
                    .background(Color(red: 0.91, green: 0.30, blue: 0.24), in: Circle())
                Text("LEARN")
                    .font(PyllsTheme.heavy(30))
                    .foregroundStyle(PyllsTheme.ink)
                Spacer()
                Text("ABC 123")
                    .font(.system(size: 18, weight: .heavy, design: .rounded))
                    .foregroundStyle(PyllsTheme.lockBlue)
            }
            .padding(14)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .shadow(color: .black.opacity(0.07), radius: 5, y: 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: 520)
        .accessibilityLabel("Learn")
    }
}
