import SwiftUI
import AVFoundation

struct AIView: View {
    /// Little Kids: no typing; big picture-prompt buttons, and Pyll reads answers aloud.
    var simple: Bool = false
    var group: AgeGroup = .kids

    @State private var question = ""
    @State private var answer = "Hi! I'm Pyll. Ask me anything, or tap the microphone and talk to me!"
    @State private var history: [PyllChatTurn] = []
    @State private var isThinking = false
    @State private var mood: PyllMood = .idle
    @State private var showingRecorder = false
    @State private var greeted = false
    @StateObject private var voice = PyllVoice()
    @StateObject private var listener = PyllListener()

    static let simplePrompts: [(String, String)] = [
        ("Why is the sky blue?", "sun.max.fill"),
        ("What makes a rainbow?", "rainbow"),
        ("What does a cow say?", "pawprint.fill"),
        ("Count to five!", "hand.raised.fill"),
        ("Tell me a fun fact!", "sparkles"),
        ("I feel scared", "heart.fill")
    ]

    static let promptColors: [Color] = [
        Color(red: 0.98, green: 0.45, blue: 0.35), Color(red: 0.55, green: 0.40, blue: 0.95),
        Color(red: 0.20, green: 0.72, blue: 0.48), Color(red: 1.0, green: 0.66, blue: 0.15),
        Color(red: 0.18, green: 0.62, blue: 0.95), Color(red: 0.95, green: 0.38, blue: 0.62)
    ]

    static let background = LinearGradient(
        colors: [Color(red: 0.80, green: 0.91, blue: 1.0), Color(red: 0.93, green: 0.86, blue: 1.0),
                 Color(red: 1.0, green: 0.90, blue: 0.84)],
        startPoint: .topLeading, endPoint: .bottomTrailing)

    var body: some View {
        ZStack {
            Self.background.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 16) {
                    header
                    pyll
                    answerBubble
                    micButton
                    if simple {
                        promptGrid
                    } else {
                        typedInput
                        conversation
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 28)
            }
        }
        .onAppear {
            listener.onFinish = { heard in ask(heard) }
            if DebugLaunch.screenshotRecorder { showingRecorder = true }
            if !greeted {
                greeted = true
                mood = .happy
                voice.speak(simple ? "Hi! Tap a question, or tap the microphone and talk to me!" : answer)
                settle(after: 2.0)
            }
        }
        .onDisappear {
            voice.stop()
            listener.cancel()
        }
        .onChange(of: listener.isListening) { listening in
            if listening { voice.stop(); mood = .listening } else if !isThinking { mood = .idle }
        }
        .sheet(isPresented: $showingRecorder) { VoiceRecorderView() }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text("ASK PYLL")
                .font(PyllsTheme.heavy(26))
                .foregroundStyle(PyllsTheme.ink)
            if PyllAISettings.isActive {
                Text("ChatGPT")
                    .font(.system(size: 12, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(LinearGradient(colors: [.purple, .pink], startPoint: .leading, endPoint: .trailing), in: Capsule())
            }
            Spacer()
            Button { voice.isMuted.toggle() } label: {
                Image(systemName: voice.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(PyllsTheme.band)
                    .frame(width: 44, height: 44)
                    .background(Color.white, in: Circle())
                    .shadow(color: .black.opacity(0.1), radius: 4, y: 2)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(voice.isMuted ? "Turn Pyll's voice on" : "Mute Pyll's voice")
            Button { showingRecorder = true } label: {
                Image(systemName: "waveform.circle.fill")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(Color(red: 0.95, green: 0.38, blue: 0.62))
                    .frame(width: 44, height: 44)
                    .background(Color.white, in: Circle())
                    .shadow(color: .black.opacity(0.1), radius: 4, y: 2)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("My Voice recordings")
        }
        .padding(.top, 18)
        .padding(.trailing, 44)
    }

    private var pyll: some View {
        PyllAnimatedView(mood: mood, talking: voice.isSpeaking && !isThinking)
            .frame(width: 190, height: 190)
            .accessibilityLabel("Pyll")
    }

    private var answerBubble: some View {
        Text(listener.isListening ? (listener.transcript.isEmpty ? "I’m listening…" : listener.transcript) : (listener.errorMessage ?? answer))
            .font(.system(size: simple ? 22 : 19, weight: .bold, design: .rounded))
            .multilineTextAlignment(.center)
            .foregroundStyle(PyllsTheme.ink)
            .padding(18)
            .frame(maxWidth: .infinity, minHeight: 80)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .shadow(color: Color(red: 0.4, green: 0.3, blue: 0.8).opacity(0.15), radius: 10, y: 6)
    }

    private var micButton: some View {
        Button { listener.toggle() } label: {
            HStack(spacing: 10) {
                Image(systemName: listener.isListening ? "stop.fill" : "mic.fill")
                    .font(.system(size: 24, weight: .heavy))
                Text(listener.isListening ? "DONE TALKING" : "TALK TO PYLL")
                    .font(PyllsTheme.heavy(20))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 28)
            .padding(.vertical, 16)
            .background(
                LinearGradient(colors: listener.isListening ? [.red, .orange] : [Color(red: 0.18, green: 0.62, blue: 0.95), Color(red: 0.55, green: 0.40, blue: 0.95)],
                               startPoint: .leading, endPoint: .trailing),
                in: Capsule())
            .shadow(color: .black.opacity(0.18), radius: 8, y: 5)
        }
        .buttonStyle(.plain)
        .disabled(isThinking)
        .accessibilityLabel(listener.isListening ? "Stop listening" : "Talk to Pyll")
    }

    private var promptGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], spacing: 14) {
            ForEach(Array(Self.simplePrompts.enumerated()), id: \.offset) { index, prompt in
                Button { ask(prompt.0) } label: {
                    VStack(spacing: 8) {
                        Image(systemName: prompt.1).font(.system(size: 34, weight: .bold))
                        Text(prompt.0)
                            .font(.system(size: 17, weight: .heavy, design: .rounded))
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                            .minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(Color.white)
                    .frame(maxWidth: .infinity, minHeight: 110)
                    .padding(8)
                    .background(Self.promptColors[index % Self.promptColors.count], in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .shadow(color: .black.opacity(0.14), radius: 6, y: 4)
                }
                .buttonStyle(.plain)
                .disabled(isThinking)
            }
        }
    }

    private var typedInput: some View {
        HStack(spacing: 10) {
            TextField("Type a question", text: $question)
                .font(.system(size: 18, weight: .semibold, design: .rounded))
                .padding(.horizontal, 16).padding(.vertical, 12)
                .background(Color.white, in: Capsule())
                .onSubmit(submitTyped)
            Button(action: submitTyped) {
                Image(systemName: "arrow.up")
                    .font(.system(size: 20, weight: .heavy))
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 48)
                    .background(PyllsTheme.band, in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isThinking)
            .accessibilityLabel("Ask")
        }
    }

    private var conversation: some View {
        VStack(spacing: 8) {
            ForEach(Array(history.dropLast().suffix(6).enumerated()), id: \.offset) { _, turn in
                HStack {
                    if turn.role == "user" { Spacer(minLength: 40) }
                    Text(turn.text)
                        .font(.system(size: 15, weight: .medium, design: .rounded))
                        .foregroundStyle(turn.role == "user" ? Color.white : PyllsTheme.ink)
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .background(turn.role == "user" ? PyllsTheme.band : Color.white.opacity(0.85),
                                    in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    if turn.role != "user" { Spacer(minLength: 40) }
                }
            }
        }
    }

    private func submitTyped() {
        let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isThinking else { return }
        question = ""
        ask(text)
    }

    private func ask(_ text: String) {
        voice.stop()
        isThinking = true
        let useAI = PyllAISettings.isActive && !KidSafeAssistant.needsSafetyReply(text)
        mood = useAI ? .magic : .thinking
        let past = history
        Task {
            var reply: String
            var failed = false
            if useAI {
                do {
                    reply = try await PyllAI.reply(to: text, history: past, group: group)
                } catch PyllAIError.unsafe {
                    reply = "Hmm, that’s a good one to ask a trusted grown-up. Want a fun fact instead? An octopus has three hearts!"
                } catch {
                    reply = KidSafeAssistant.reply(to: text)
                    failed = true
                }
            } else {
                try? await Task.sleep(nanoseconds: 600_000_000)
                reply = KidSafeAssistant.reply(to: text)
            }
            history.append(PyllChatTurn(role: "user", text: text))
            history.append(PyllChatTurn(role: "assistant", text: reply))
            if history.count > 12 { history.removeFirst(history.count - 12) }
            answer = reply
            isThinking = false
            mood = failed ? .oops : .happy
            voice.speak(reply)
            settle(after: 1.6)
        }
    }

    /// Goes back to the idle loop after a reaction clip.
    private func settle(after seconds: Double) {
        Task {
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            if !isThinking && !listener.isListening { mood = .idle }
        }
    }
}

struct PyllCharacter: View {
    let isThinking: Bool

    @State private var isBlinking = false
    @State private var floatOffset: CGFloat = 0
    @State private var leftEyeOffset: CGFloat = 0

    var body: some View {
        ZStack {
            Capsule()
                .fill(
                    LinearGradient(
                        colors: [Color(red: 0.36, green: 0.69, blue: 0.95),
                                 Color(red: 0.20, green: 0.55, blue: 0.92)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay {
                    Capsule().stroke(Color.white.opacity(0.12), lineWidth: 1)
                }

            HStack(spacing: 34) {
                PillEye(isBlinking: isBlinking)
                    .offset(x: leftEyeOffset)

                PillEye(isBlinking: isBlinking)
                    .offset(x: -leftEyeOffset)
            }
        }
        .shadow(color: .blue.opacity(0.22), radius: 12, y: 8)
        .offset(y: floatOffset)
        .animation(.easeInOut(duration: 2.2).repeatForever(autoreverses: true), value: floatOffset)
        .onAppear {
            floatOffset = -5
            runBlinkLoop()

            if isThinking {
                leftEyeOffset = 4
            }
        }
        .onChange(of: isThinking) { thinking in
            withAnimation(.easeInOut(duration: 0.35)) {
                leftEyeOffset = thinking ? 5 : 0
            }
        }
        .drawingGroup()
    }

    private func runBlinkLoop() {
        Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2.7))
                withAnimation(.easeInOut(duration: 0.09)) {
                    isBlinking = true
                }
                try? await Task.sleep(for: .milliseconds(140))
                withAnimation(.easeInOut(duration: 0.09)) {
                    isBlinking = false
                }
            }
        }
    }
}

struct PillEye: View {
    let isBlinking: Bool

    var body: some View {
        Capsule()
            .fill(.white)
            .frame(width: 44, height: isBlinking ? 4 : 58)
            .animation(.easeInOut(duration: 0.09), value: isBlinking)
            .shadow(color: .white.opacity(0.15), radius: 2)
    }
}

struct KidSafeAssistant {
    /// Private-info and safety questions always get Pyll's built-in reply, never ChatGPT.
    static func needsSafetyReply(_ question: String) -> Bool {
        let text = question.lowercased()
        return ["password", "address", "secret", "hurt", "unsafe", "scared"].contains { text.contains($0) }
    }

    static func reply(to question: String) -> String {
        let text = question.lowercased()

        if text.contains("password") || text.contains("address") || text.contains("secret") {
            return "Keep private details private. Don't share passwords, addresses, or secrets. Ask a trusted grown-up for help."
        }
        if text.contains("hurt") || text.contains("unsafe") || text.contains("scared") {
            return "That sounds important. Tell a trusted grown-up right now, and move to a safe place. If someone is in immediate danger, call the local emergency number."
        }
        if text.contains("why is the sky") || text.contains("why is sky") {
            return "The sky looks blue because sunlight spreads through air. Blue light spreads the most, so we see it across the sky!"
        }
        if text.contains("cow") {
            return "A cow says MOO! Moo, moo, moo!"
        }
        if text.contains("count to five") {
            return "One, two, three, four, five! Great counting!"
        }
        if text.contains("fun fact") {
            return "Here's a fun fact: an octopus has three hearts!"
        }
        if text.contains("rainbow") {
            return "A rainbow appears when sunlight shines through tiny raindrops. The drops split the light into many colors."
        }

        return "That's a good question! I'm designed for simple, everyday learning. Ask a trusted grown-up or look for a kid-safe book or website to check the answer together."
    }
}

/// Pyll's voice: reads every answer aloud (can be muted) and reports when it's speaking.
@MainActor
final class PyllVoice: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    @Published private(set) var isSpeaking = false
    @Published var isMuted: Bool = UserDefaults.standard.bool(forKey: "pylls.voice.muted") {
        didSet {
            UserDefaults.standard.set(isMuted, forKey: "pylls.voice.muted")
            if isMuted { stop() }
        }
    }

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func speak(_ text: String) {
        synthesizer.stopSpeaking(at: .immediate)
        guard !isMuted else { return }
#if os(iOS)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
#endif
        let utterance = AVSpeechUtterance(string: text)
        utterance.rate = 0.44
        utterance.pitchMultiplier = 1.2
        utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
        synthesizer.speak(utterance)
        isSpeaking = true
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
        isSpeaking = false
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.isSpeaking = false }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in self.isSpeaking = false }
    }
}
