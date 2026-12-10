import SwiftUI

struct AIView: View {
    @State private var question = ""
    @State private var answer = "Hi! I’m Pyll. Ask me a simple question, or tell me what you’re learning."

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Label("Pyll", systemImage: "sparkles")
                            .font(.headline)
                        Text(answer)
                            .padding()
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(.secondarySystemBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 18))
                    }
                }

                HStack {
                    TextField("Ask a question", text: $question)
                        .textFieldStyle(.roundedBorder)
                    Button("Ask") {
                        answer = KidSafeAssistant.reply(to: question)
                        question = ""
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding()
            .navigationTitle("Ask Pyll")
        }
    }
}

struct KidSafeAssistant {
    static func reply(to question: String) -> String {
        let text = question.lowercased()

        if text.contains("password") || text.contains("address") || text.contains("secret") {
            return "Keep private details private. Don’t share passwords, addresses, or secrets. Ask a trusted grown-up for help."
        }
        if text.contains("hurt") || text.contains("unsafe") || text.contains("scared") {
            return "That sounds important. Tell a trusted grown-up right now, and move to a safe place. If someone is in immediate danger, call the local emergency number."
        }
        if text.contains("why is the sky") || text.contains("why is sky") {
            return "The sky looks blue because sunlight spreads in all directions through air. Blue light spreads the most, so we see it across the sky!"
        }
        if text.contains("rainbow") {
            return "A rainbow appears when sunlight shines through tiny raindrops. The drops split the light into many colors."
        }

        return "That’s a good question! I’m designed for simple, everyday learning. Ask a trusted grown-up or look for a kid-safe book or website to check the answer together."
    }
}
