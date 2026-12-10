import SwiftUI
import Security

// MARK: - Optional ChatGPT answers for Pyll (grown-up's own key, off by default)

/// Stores the grown-up's OpenAI API key in the device Keychain. The key is never in the
/// app's code, the repo, or UserDefaults.
enum PyllKeychain {
    private static let service = "com.yello4.pylls.openai"
    private static let account = "api-key"

    static func read() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let key = String(data: data, encoding: .utf8), !key.isEmpty else { return nil }
        return key
    }

    @discardableResult
    static func save(_ key: String) -> Bool {
        delete()
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            kSecValueData as String: Data(key.utf8)
        ]
        return SecItemAdd(query as CFDictionary, nil) == errSecSuccess
    }

    static func delete() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}

enum PyllAISettings {
    static let enabledKey = "pylls.ai.enabled.v1"
    static let model = "gpt-4o-mini"

    static var isEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: enabledKey) }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    /// ChatGPT answers are used only when a grown-up turned them on and saved a key.
    static var isActive: Bool { isEnabled && PyllKeychain.read() != nil }
}

struct PyllChatTurn: Sendable {
    let role: String   // "user" or "assistant"
    let text: String
}

enum PyllAIError: Error {
    case noKey, badKey, network, unsafe
}

/// Talks to OpenAI with a kid-safe system prompt. Every question and answer goes through
/// OpenAI's moderation check first; anything flagged gets a safe built-in reply instead.
enum PyllAI {
    static func reply(to question: String, history: [PyllChatTurn], group: AgeGroup) async throws -> String {
        guard let key = PyllKeychain.read() else { throw PyllAIError.noKey }
        if try await isFlagged(question, key: key) { throw PyllAIError.unsafe }

        var messages: [[String: String]] = [["role": "system", "content": systemPrompt(for: group)]]
        for turn in history.suffix(6) {
            messages.append(["role": turn.role, "content": turn.text])
        }
        messages.append(["role": "user", "content": question])

        let body: [String: Any] = [
            "model": PyllAISettings.model,
            "messages": messages,
            "max_tokens": 160,
            "temperature": 0.6
        ]
        let data = try await post("https://api.openai.com/v1/chat/completions", body: body, key: key)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String else { throw PyllAIError.network }
        let answer = content.trimmingCharacters(in: .whitespacesAndNewlines)
        if answer.isEmpty { throw PyllAIError.network }
        if try await isFlagged(answer, key: key) { throw PyllAIError.unsafe }
        return answer
    }

    /// Grown-ups → Trivia: kid-friendly multiple-choice questions on a topic.
    static func makeTrivia(topic: String, count: Int) async throws -> [TriviaQuestion] {
        guard let key = PyllKeychain.read() else { throw PyllAIError.noKey }
        let cleanTopic = String(topic.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
        if try await isFlagged(cleanTopic, key: key) { throw PyllAIError.unsafe }
        let prompt = """
        Write \(count) multiple-choice trivia questions about "\(cleanTopic)" for children aged 10 to 13. \
        Kind, factual, nothing scary or violent. Each has exactly 4 short answers and one correct answer. \
        Reply with JSON only: {"questions":[{"question":"...","answers":["a","b","c","d"],"correct":0}]} where correct is the 0-based index.
        """
        let body: [String: Any] = [
            "model": PyllAISettings.model,
            "messages": [["role": "user", "content": prompt]],
            "response_format": ["type": "json_object"],
            "max_tokens": 1800,
            "temperature": 0.7
        ]
        let data = try await post("https://api.openai.com/v1/chat/completions", body: body, key: key)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String,
              let inner = try JSONSerialization.jsonObject(with: Data(content.utf8)) as? [String: Any],
              let list = inner["questions"] as? [[String: Any]] else { throw PyllAIError.network }
        let made: [TriviaQuestion] = list.compactMap { entry in
            guard let question = entry["question"] as? String,
                  let answers = entry["answers"] as? [String], answers.count == 4,
                  let correct = entry["correct"] as? Int, answers.indices.contains(correct) else { return nil }
            return TriviaQuestion(question: question, answers: answers, correct: correct)
        }
        guard !made.isEmpty else { throw PyllAIError.network }
        let allText = made.map { $0.question + " " + $0.answers.joined(separator: " ") }.joined(separator: "\n")
        if try await isFlagged(allText, key: key) { throw PyllAIError.unsafe }
        return made
    }

    /// Checks a saved key with one small request (used by Grown-ups → Test).
    static func testKey(_ key: String) async -> Bool {
        do {
            _ = try await isFlagged("hello", key: key)
            return true
        } catch {
            return false
        }
    }

    private static func isFlagged(_ text: String, key: String) async throws -> Bool {
        let body: [String: Any] = ["model": "omni-moderation-latest", "input": text]
        let data = try await post("https://api.openai.com/v1/moderations", body: body, key: key)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let results = json["results"] as? [[String: Any]],
              let first = results.first else { throw PyllAIError.network }
        return (first["flagged"] as? Bool) ?? true
    }

    private static func post(_ urlString: String, body: [String: Any], key: String) async throws -> Data {
        guard let url = URL(string: urlString) else { throw PyllAIError.network }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 { throw PyllAIError.badKey }
        guard (200..<300).contains(status) else { throw PyllAIError.network }
        return data
    }

    private static func systemPrompt(for group: AgeGroup) -> String {
        let age: String
        switch group {
        case .little: age = "a child aged about 2 to 4. Use very short, simple words and at most two short sentences."
        case .kids: age = "a child aged about 5 to 8. Use simple words and at most three short sentences."
        case .tweens: age = "a kid aged about 9 to 12. Keep it to at most four sentences."
        }
        return """
        You are Pyll, a friendly, cheerful helper inside the Pylls kids' app, talking to \(age)
        Your answers are read aloud, so never use lists, markdown, links, or emoji.
        Be kind, encouraging, and truthful. Stay on kid-appropriate topics: learning, animals, science, stories, feelings, games, and everyday questions.
        Never ask for or repeat personal information (full name, address, school, phone, passwords, photos). If the child shares some, gently say to keep it private.
        Never suggest meeting anyone, going anywhere, buying anything, or visiting websites or apps.
        If the child seems hurt, scared, unsafe, or sad, say kindly to tell a trusted grown-up right away.
        If a question isn't right for kids, say it's a good one to ask a grown-up, and offer a fun fact instead.
        """
    }
}

/// Grown-ups → Pyll AI: paste your own OpenAI key, saved in this device's Keychain.
struct PyllAISection: View {
    @State private var enabled = PyllAISettings.isEnabled
    @State private var hasKey = PyllKeychain.read() != nil
    @State private var keyText = ""
    @State private var status: String?
    @State private var testing = false

    var body: some View {
        Section {
            Toggle("Let Pyll answer with ChatGPT", isOn: $enabled)
                .disabled(!hasKey)
                .onChange(of: enabled) { PyllAISettings.isEnabled = $0 }

            if hasKey {
                HStack {
                    Label("API key saved on this device", systemImage: "key.fill")
                    Spacer()
                    Button("Remove", role: .destructive) {
                        PyllKeychain.delete()
                        hasKey = false
                        enabled = false
                        PyllAISettings.isEnabled = false
                        status = "Key removed."
                    }
                    .buttonStyle(.borderless)
                }
            } else {
                SecureField("Paste your OpenAI API key (sk-…)", text: $keyText)
#if os(iOS)
                    .textInputAutocapitalization(.never)
#endif
                    .autocorrectionDisabled()
                Button(testing ? "Checking key…" : "Save key") {
                    let key = keyText.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !key.isEmpty else { return }
                    testing = true
                    status = nil
                    Task {
                        let ok = await PyllAI.testKey(key)
                        testing = false
                        if ok, PyllKeychain.save(key) {
                            keyText = ""
                            hasKey = true
                            status = "Key works and is saved in this device’s Keychain."
                        } else {
                            status = "That key didn’t work. Check it at platform.openai.com and try again."
                        }
                    }
                }
                .disabled(testing || keyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if let status {
                Text(status).font(.footnote).foregroundStyle(.secondary)
            }
        } header: {
            Text("Pyll AI (optional)")
        } footer: {
            Text("Off by default. When on, your child’s questions to Pyll are sent to OpenAI using your own API key, and you pay OpenAI for that use. Every question and answer is checked with OpenAI’s safety filter first, and Pyll is told to keep answers short and kid-safe. The key stays in this device’s Keychain and is never shared with Pylls. Without a key, Pyll uses its built-in answers.")
        }
    }
}
