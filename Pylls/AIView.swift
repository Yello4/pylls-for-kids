import SwiftUI

struct AIView: View {
    @State private var question = ""
    @State private var answer = "Hi! I'm Pyll. Ask me a simple question, or tell me what you're learning."
    @State private val isThinking = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Spacer(minLength: 8)

                PyllCharacter(isThinking: isThinking)
                    .frame(width: 220, height: 130)
                    .accessibilityLabel("Pyll assistant")

                ScrollView {
                    Text(answer)
                        .font(.body)
                        .foregroundStyle(.primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                }
                .frame(maxHeight: 150)

                HStack(spacing: 10) {
                    TextField("Ask a question", text: $question)
                        .textFieldStyle(.roundedBorder)

                    Button("Ask") {
                        let submittedQuestion = question
                        question = ""
                        isThinking = true

                        Task {
                            try? await Task.sleep(for: .milliseconds(650))
                            answer = KidSafeAssistant.reply(to: submittedQuestion)
                            isThinking = false
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isThinking)
                }
                .padding(.bottom, 8)
            }
            .padding(.horizontal)
            .navigationTitle("Ask Pyll")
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
        if text.contains("rainbow") {
            return "A rainbow appears when sunlight shines through tiny raindrops. The drops split the light into many colors."
        }

        return "That's a good question! I'm designed for simple, everyday learning. Ask a trusted grown-up or look for a kid-safe book or website to check the answer together."
    }
}
