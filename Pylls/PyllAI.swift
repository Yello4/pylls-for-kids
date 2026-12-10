import SwiftUI
import Security

// MARK: - Optional ChatGPT answers for Pyll (grown-up's own key, off by default)

/// Stores the grown-up's OpenAI API key in the device Keychain. The key is never in the
/// app's code, the repo, or UserDefaults.
enum PyllKeychain {
    private static let service = "com.yello4.pylls.openai"
    /// The key for the provider the grown-up chose.
    static func read() -> String? { read(for: PyllAISettings.provider) }
    @discardableResult
    static func save(_ key: String) -> Bool { save(key, for: PyllAISettings.provider) }
    static func delete() { delete(for: PyllAISettings.provider) }

    static func read(for provider: PyllAIProvider) -> String? {
        let account = provider.keychainAccount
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
    static func save(_ key: String, for provider: PyllAIProvider) -> Bool {
        let account = provider.keychainAccount
        delete(for: provider)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            kSecValueData as String: Data(key.utf8)
        ]
        return SecItemAdd(query as CFDictionary, nil) == errSecSuccess
    }

    static func delete(for provider: PyllAIProvider) {
        let account = provider.keychainAccount
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}

/// Where Pyll's AI answers come from. Every service here speaks the OpenAI-style
/// chat API, so any key works: pick a preset, or "Other" with its own URL and model.
enum PyllAIProvider: String, CaseIterable, Identifiable, Sendable {
    case openAI = "openai"
    case vercel = "vercel"
    case openRouter = "openrouter"
    case anthropic = "anthropic"
    case gemini = "gemini"
    case groq = "groq"
    case deepSeek = "deepseek"
    case xAI = "xai"
    case mistral = "mistral"
    case perplexity = "perplexity"
    case together = "together"
    case fireworks = "fireworks"
    case cerebras = "cerebras"
    case huggingFace = "huggingface"
    case nvidia = "nvidia"
    case cohere = "cohere"
    case moonshot = "moonshot"
    case qwen = "qwen"
    case custom = "custom"

    static let customURLKey = "pylls.ai.custom-url.v1"
    static let customModelKey = "pylls.ai.custom-model.v1"

    var id: String { rawValue }
    var name: String {
        switch self {
        case .openAI: return "OpenAI (ChatGPT)"
        case .vercel: return "Vercel AI Gateway"
        case .openRouter: return "OpenRouter"
        case .anthropic: return "Anthropic (Claude)"
        case .gemini: return "Google Gemini"
        case .groq: return "Groq"
        case .deepSeek: return "DeepSeek"
        case .xAI: return "xAI (Grok)"
        case .mistral: return "Mistral"
        case .perplexity: return "Perplexity"
        case .together: return "Together AI"
        case .fireworks: return "Fireworks AI"
        case .cerebras: return "Cerebras"
        case .huggingFace: return "Hugging Face"
        case .nvidia: return "NVIDIA NIM"
        case .cohere: return "Cohere"
        case .moonshot: return "Moonshot (Kimi)"
        case .qwen: return "Alibaba Qwen"
        case .custom: return "Other (OpenAI-compatible)"
        }
    }
    var keychainAccount: String { self == .openAI ? "api-key" : "\(rawValue)-api-key" }
    var keyPrompt: String { self == .openAI ? "Paste your OpenAI API key (sk-…)" : "Paste your \(name) API key" }
    var keyHelp: String {
        switch self {
        case .openAI: return "platform.openai.com"
        case .vercel: return "vercel.com → AI Gateway → API Keys"
        case .openRouter: return "openrouter.ai/keys"
        case .anthropic: return "console.anthropic.com"
        case .gemini: return "aistudio.google.com"
        case .groq: return "console.groq.com"
        case .deepSeek: return "platform.deepseek.com"
        case .xAI: return "console.x.ai"
        case .mistral: return "console.mistral.ai"
        case .perplexity: return "perplexity.ai/settings/api"
        case .together: return "api.together.ai"
        case .fireworks: return "fireworks.ai"
        case .cerebras: return "cloud.cerebras.ai"
        case .huggingFace: return "huggingface.co/settings/tokens"
        case .nvidia: return "build.nvidia.com"
        case .cohere: return "dashboard.cohere.com"
        case .moonshot: return "platform.moonshot.ai"
        case .qwen: return "Alibaba Cloud Model Studio"
        case .custom: return "your provider’s site"
        }
    }
    var chatURL: String {
        switch self {
        case .openAI: return "https://api.openai.com/v1/chat/completions"
        case .vercel: return "https://ai-gateway.vercel.sh/v1/chat/completions"
        case .openRouter: return "https://openrouter.ai/api/v1/chat/completions"
        case .anthropic: return "https://api.anthropic.com/v1/chat/completions"
        case .gemini: return "https://generativelanguage.googleapis.com/v1beta/openai/chat/completions"
        case .groq: return "https://api.groq.com/openai/v1/chat/completions"
        case .deepSeek: return "https://api.deepseek.com/chat/completions"
        case .xAI: return "https://api.x.ai/v1/chat/completions"
        case .mistral: return "https://api.mistral.ai/v1/chat/completions"
        case .perplexity: return "https://api.perplexity.ai/chat/completions"
        case .together: return "https://api.together.xyz/v1/chat/completions"
        case .fireworks: return "https://api.fireworks.ai/inference/v1/chat/completions"
        case .cerebras: return "https://api.cerebras.ai/v1/chat/completions"
        case .huggingFace: return "https://router.huggingface.co/v1/chat/completions"
        case .nvidia: return "https://integrate.api.nvidia.com/v1/chat/completions"
        case .cohere: return "https://api.cohere.ai/compatibility/v1/chat/completions"
        case .moonshot: return "https://api.moonshot.ai/v1/chat/completions"
        case .qwen: return "https://dashscope-intl.aliyuncs.com/compatible-mode/v1/chat/completions"
        case .custom:
            let raw = (UserDefaults.standard.string(forKey: Self.customURLKey) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if raw.hasSuffix("/chat/completions") { return raw }
            return raw.hasSuffix("/") ? raw + "chat/completions" : raw + "/chat/completions"
        }
    }
    static func modelKey(_ p: PyllAIProvider) -> String { "pylls.ai.model.\(p.rawValue).v1" }
    /// The model a grown-up typed for this service, or the preset default.
    var model: String {
        let typed = (UserDefaults.standard.string(forKey: Self.modelKey(self)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !typed.isEmpty, self != .custom { return typed }
        return defaultModel
    }
    var defaultModel: String {
        switch self {
        case .openAI: return "gpt-4o-mini"
        case .vercel, .openRouter: return "openai/gpt-4o-mini"
        case .anthropic: return "claude-3-5-haiku-latest"
        case .gemini: return "gemini-2.0-flash"
        case .groq: return "llama-3.1-8b-instant"
        case .deepSeek: return "deepseek-chat"
        case .xAI: return "grok-3-mini"
        case .mistral: return "mistral-small-latest"
        case .perplexity: return "sonar"
        case .together: return "meta-llama/Llama-3.3-70B-Instruct-Turbo"
        case .fireworks: return "accounts/fireworks/models/llama-v3p1-8b-instruct"
        case .cerebras: return "llama3.1-8b"
        case .huggingFace: return "meta-llama/Llama-3.1-8B-Instruct"
        case .nvidia: return "meta/llama-3.1-8b-instruct"
        case .cohere: return "command-r7b-12-2024"
        case .moonshot: return "moonshot-v1-8k"
        case .qwen: return "qwen-plus"
        case .custom: return UserDefaults.standard.string(forKey: Self.customModelKey) ?? ""
        }
    }
    /// Only OpenAI has a separate moderation endpoint; others use a model safety check.
    var hasModerationEndpoint: Bool { self == .openAI }
    var supportsJSONMode: Bool { self == .openAI || self == .vercel || self == .openRouter }
}

enum PyllAISettings {
    static let enabledKey = "pylls.ai.enabled.v1"
    static let providerKey = "pylls.ai.provider.v1"
    static var model: String { provider.model }

    static var provider: PyllAIProvider {
        get { PyllAIProvider(rawValue: UserDefaults.standard.string(forKey: providerKey) ?? "") ?? .openAI }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: providerKey) }
    }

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
        let data = try await post(PyllAISettings.provider.chatURL, body: body, key: key)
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
            "max_tokens": 1800,
            "temperature": 0.7
        ]
        var requestBody = body
        if PyllAISettings.provider.supportsJSONMode { requestBody["response_format"] = ["type": "json_object"] }
        let data = try await post(PyllAISettings.provider.chatURL, body: requestBody, key: key)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String,
              let start = content.firstIndex(of: "{"), let end = content.lastIndex(of: "}"), start < end,
              let inner = try JSONSerialization.jsonObject(with: Data(content[start...end].utf8)) as? [String: Any],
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
    static func testKey(_ key: String, provider: PyllAIProvider = PyllAISettings.provider) async -> Bool {
        do {
            _ = try await isFlagged("hello", key: key, provider: provider)
            return true
        } catch {
            return false
        }
    }

    /// OpenAI: the moderation endpoint. Other services have none, so the model itself is asked to classify the text, and anything but SAFE counts as flagged.
    private static func isFlagged(_ text: String, key: String, provider: PyllAIProvider = PyllAISettings.provider) async throws -> Bool {
        if !provider.hasModerationEndpoint {
            let body: [String: Any] = [
                "model": provider.model,
                "messages": [
                    ["role": "system", "content": "You are a child-safety filter for an app used by children aged 2 to 12. Reply with exactly one word: SAFE or UNSAFE. UNSAFE means violent, sexual, hateful, self-harm, drugs, scary, or asking for or giving private information."],
                    ["role": "user", "content": String(text.prefix(4000))]
                ],
                "max_tokens": 3,
                "temperature": 0
            ]
            let data = try await post(provider.chatURL, body: body, key: key)
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let choices = json["choices"] as? [[String: Any]],
                  let message = choices.first?["message"] as? [String: Any],
                  let content = message["content"] as? String else { throw PyllAIError.network }
            return !content.trimmingCharacters(in: .whitespacesAndNewlines).uppercased().hasPrefix("SAFE")
        }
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
        if status == 401 || status == 403 { throw PyllAIError.badKey }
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
    @State private var provider = PyllAISettings.provider
    @State private var customURL = UserDefaults.standard.string(forKey: PyllAIProvider.customURLKey) ?? ""
    @State private var presetModel = UserDefaults.standard.string(forKey: PyllAIProvider.modelKey(PyllAISettings.provider)) ?? ""
    @State private var customModel = UserDefaults.standard.string(forKey: PyllAIProvider.customModelKey) ?? ""
    @State private var enabled = PyllAISettings.isEnabled
    @State private var hasKey = PyllKeychain.read() != nil
    @State private var keyText = ""
    @State private var status: String?
    @State private var testing = false

    var body: some View {
        Section {
            Picker("AI service", selection: $provider) {
                ForEach(PyllAIProvider.allCases) { Text($0.name).tag($0) }
            }
            .onChange(of: provider) { newValue in
                PyllAISettings.provider = newValue
                hasKey = PyllKeychain.read(for: newValue) != nil
                if !hasKey { enabled = false; PyllAISettings.isEnabled = false }
                keyText = ""
                status = nil
                presetModel = UserDefaults.standard.string(forKey: PyllAIProvider.modelKey(newValue)) ?? ""
            }
            if provider == .custom {
                TextField("API URL, e.g. https://api.example.com/v1", text: $customURL)
                    .autocorrectionDisabled()
#if os(iOS)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
#endif
                    .onChange(of: customURL) { UserDefaults.standard.set($0, forKey: PyllAIProvider.customURLKey) }
                TextField("Model name", text: $customModel)
                    .autocorrectionDisabled()
#if os(iOS)
                    .textInputAutocapitalization(.never)
#endif
                    .onChange(of: customModel) { UserDefaults.standard.set($0, forKey: PyllAIProvider.customModelKey) }
            }
            if provider != .custom {
                TextField("Model (optional, default \(provider.defaultModel))", text: $presetModel)
                    .autocorrectionDisabled()
#if os(iOS)
                    .textInputAutocapitalization(.never)
#endif
                    .onChange(of: presetModel) { UserDefaults.standard.set($0, forKey: PyllAIProvider.modelKey(provider)) }
            }
            Toggle("Let Pyll answer with AI", isOn: $enabled)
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
                SecureField(provider.keyPrompt, text: $keyText)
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
                        let ok = await PyllAI.testKey(key, provider: provider)
                        testing = false
                        if ok, PyllKeychain.save(key, for: provider) {
                            keyText = ""
                            hasKey = true
                            status = "Key works and is saved in this device’s Keychain."
                        } else {
                            status = "That key didn’t work. Check it at \(provider.keyHelp) and try again."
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
            Text("Off by default. When on, your child’s questions to Pyll are sent to the service you chose (OpenAI, Claude, Gemini, DeepSeek, Grok, Mistral, Groq, and more, or any OpenAI-compatible service) using your own API key, and you pay that service. Every question and answer goes through a safety check first (OpenAI’s moderation filter, or a safety check by the model on other services), and Pyll is told to keep answers short and kid-safe. The key stays in this device’s Keychain and is never shared with Pylls. Without a key, Pyll uses its built-in answers.")
        }
    }
}
