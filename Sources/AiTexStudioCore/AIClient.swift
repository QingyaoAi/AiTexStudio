import Foundation
import Security

public enum AIProvider: String, CaseIterable, Identifiable, Sendable {
    case openAI = "OpenAI"
    case anthropic = "Anthropic (Claude)"
    case gemini = "Google Gemini"
    case ollama = "Ollama (Local)"
    case customOpenAI = "OpenAI-Compatible"

    public var id: String { rawValue }

    public var defaultBaseURL: String {
        switch self {
        case .openAI: return "https://api.openai.com/v1"
        case .anthropic: return "https://api.anthropic.com/v1"
        case .gemini: return "https://generativelanguage.googleapis.com/v1beta"
        case .ollama: return "http://127.0.0.1:11434/v1"
        case .customOpenAI: return "https://api.openai.com/v1"
        }
    }

    public var defaultModel: String {
        switch self {
        case .openAI: return "gpt-4o"
        case .anthropic: return "claude-sonnet-4-20250514"
        case .gemini: return "gemini-2.5-flash"
        case .ollama: return "qwen2.5-coder:7b"
        case .customOpenAI: return "deepseek-chat"
        }
    }

    public var requiresAPIKey: Bool {
        self != .ollama
    }
}

public enum AIQuickAction: String, CaseIterable, Identifiable, Sendable {
    case polishAcademic = "Polish Selection"
    case fixError = "Fix Compile Error"
    case explain = "Explain & Review"
    case makeTable = "Generate Table"
    case checkMath = "Check Math & Notation"
    case condense = "Tighten Prose"

    public var id: String { rawValue }

    public var systemIcon: String {
        switch self {
        case .polishAcademic: return "sparkles"
        case .fixError: return "wrench.and.screwdriver"
        case .explain: return "doc.text.magnifyingglass"
        case .makeTable: return "tablecells"
        case .checkMath: return "function"
        case .condense: return "arrow.down.right.and.arrow.up.left"
        }
    }

    public func buildPrompt(selection: String?, diagnostics: [LatexDiagnostic]) -> String {
        switch self {
        case .polishAcademic:
            return "Polish the following LaTeX text for clear, concise academic publication writing. Strictly preserve all LaTeX commands, citations (\\cite{...}), labels/refs, and math formulas. Return the revised LaTeX inside a ```latex code block, followed by a brief bullet list of key edits."
        case .fixError:
            let errText = diagnostics.prefix(5).map { diag in
                "[\(diag.severity.label)] \(diag.fileName):\(diag.line.map(String.init) ?? "?"): \(diag.message)"
            }.joined(separator: "\n")
            return """
            Fix the following LaTeX compilation error(s):
            \(errText.isEmpty ? "(Inspect the current code for LaTeX syntax errors)" : errText)

            Explain the root cause briefly and provide the corrected LaTeX snippet in a ```latex code block.
            """
        case .explain:
            return "Review and explain the provided LaTeX section. Point out any unclear claims, notation inconsistencies, missing references, or LaTeX best-practice improvements."
        case .makeTable:
            return "Convert the selected notes or description into a clean publication-quality LaTeX table using `booktabs` (`\\toprule`, `\\midrule`, `\\bottomrule`) inside a ```latex code block."
        case .checkMath:
            return "Audit all equations and mathematical notation in the provided LaTeX for typos, mismatched delimiters, inconsistent subscripts/superscripts, and undefined macros. Provide any fixes in a ```latex code block."
        case .condense:
            return "Tighten the following LaTeX prose to reduce word count by ~20-30% while keeping all technical content, claims, citations, and math intact. Return the tightened LaTeX in a ```latex code block."
        }
    }
}

public struct AIMessage: Identifiable, Equatable, Codable, Sendable {
    public enum Role: String, Codable, Sendable {
        case user
        case assistant
        case system
    }

    public let id: UUID
    public let role: Role
    public var content: String
    public let timestamp: Date

    public init(id: UUID = UUID(), role: Role, content: String, timestamp: Date = Date()) {
        self.id = id
        self.role = role
        self.content = content
        self.timestamp = timestamp
    }

    /// Extracts fenced ```latex / ```tex / ``` code blocks from assistant replies for one-click apply.
    public func extractCodeBlocks() -> [String] {
        var blocks: [String] = []
        let lines = content.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        var inBlock = false
        var current: [String] = []
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                if inBlock {
                    let code = current.joined(separator: "\n")
                    if !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        blocks.append(code)
                    }
                    current.removeAll()
                    inBlock = false
                } else {
                    inBlock = true
                }
            } else if inBlock {
                current.append(line)
            }
        }
        return blocks
    }
}

/// Persistent saved AI conversation session.
public struct AIConversation: Identifiable, Equatable, Codable, Sendable {
    public let id: UUID
    public var title: String
    public var updatedAt: Date
    public var messages: [AIMessage]

    public init(id: UUID = UUID(), title: String, updatedAt: Date = Date(), messages: [AIMessage]) {
        self.id = id
        self.title = title
        self.updatedAt = updatedAt
        self.messages = messages
    }
}

/// Reusable saved favorite AI prompt.
public struct AIFavoritePrompt: Identifiable, Equatable, Codable, Sendable {
    public let id: UUID
    public var title: String
    public var prompt: String

    public init(id: UUID = UUID(), title: String, prompt: String) {
        self.id = id
        self.title = title
        self.prompt = prompt
    }

    public static let defaults: [AIFavoritePrompt] = [
        AIFavoritePrompt(
            title: "Reviewer Rebuttal Tone",
            prompt: "Rewrite the selected response in polite, concise, evidence-based peer-review rebuttal prose suitable for a top CS conference."
        ),
        AIFavoritePrompt(
            title: "Abstract Polish (≤200 words)",
            prompt: "Polish and condense the selected abstract to under 200 words with crisp motivation, method, and quantitative takeaway."
        ),
        AIFavoritePrompt(
            title: "TikZ Architecture Diagram",
            prompt: "Generate a clean, minimal compilable TikZ diagram (using `\\usetikzlibrary{positioning,arrows.meta}`) illustrating the described pipeline."
        )
    ]
}

/// Lightweight JSON persistence for AI chat sessions and favorite prompts in Application Support.
public enum AIHistoryStore {
    private static var storeDir: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("AiTexStudio", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    public static var historyFileURL: URL { storeDir.appendingPathComponent("ai_history.json") }
    public static var favoritesFileURL: URL { storeDir.appendingPathComponent("ai_favorites.json") }

    public static func loadConversations(from url: URL = historyFileURL) -> [AIConversation] {
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([AIConversation].self, from: data) else {
            return []
        }
        return decoded.sorted { $0.updatedAt > $1.updatedAt }
    }

    public static func saveConversations(_ list: [AIConversation], to url: URL = historyFileURL) {
        let trimmed = Array(list.sorted { $0.updatedAt > $1.updatedAt }.prefix(40))
        if let data = try? JSONEncoder().encode(trimmed) {
            try? data.write(to: url, options: .atomic)
        }
    }

    public static func loadFavorites(from url: URL = favoritesFileURL) -> [AIFavoritePrompt] {
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([AIFavoritePrompt].self, from: data) else {
            return AIFavoritePrompt.defaults
        }
        return decoded
    }

    public static func saveFavorites(_ list: [AIFavoritePrompt], to url: URL = favoritesFileURL) {
        if let data = try? JSONEncoder().encode(list) {
            try? data.write(to: url, options: .atomic)
        }
    }
}

/// Secure macOS Keychain storage for provider API keys.
public enum KeychainStore {
    private static let service = "com.qingyaoai.AiTexStudio.apikeys"

    public static func save(apiKey: String, for provider: AIProvider) {
        let account = provider.rawValue
        let data = Data(apiKey.utf8)

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
        guard !apiKey.isEmpty else { return }

        var addQuery = query
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
        SecItemAdd(addQuery as CFDictionary, nil)
    }

    public static func load(for provider: AIProvider) -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: provider.rawValue,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecSuccess, let data = result as? Data, let key = String(data: data, encoding: .utf8) {
            return key
        }
        return ""
    }
}

/// Pure, unit-testable SSE chunk parser for OpenAI, Anthropic, and Gemini streaming APIs.
public enum AIStreamParser {
    public static func extractDelta(fromDataLine dataPayload: String, provider: AIProvider) -> String? {
        let trimmed = dataPayload.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "[DONE]" else { return nil }
        guard let data = trimmed.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        switch provider {
        case .openAI, .ollama, .customOpenAI:
            if let choices = json["choices"] as? [[String: Any]],
               let first = choices.first,
               let delta = first["delta"] as? [String: Any],
               let content = delta["content"] as? String {
                return content
            }
            return nil

        case .anthropic:
            if let type = json["type"] as? String, type == "content_block_delta",
               let delta = json["delta"] as? [String: Any],
               let text = delta["text"] as? String {
                return text
            }
            return nil

        case .gemini:
            if let candidates = json["candidates"] as? [[String: Any]],
               let first = candidates.first,
               let content = first["content"] as? [String: Any],
               let parts = content["parts"] as? [[String: Any]] {
                let text = parts.compactMap { $0["text"] as? String }.joined()
                return text.isEmpty ? nil : text
            }
            return nil
        }
    }
}

public enum AIClientError: LocalizedError {
    case missingAPIKey(AIProvider)
    case invalidURL(String)
    case httpError(Int, String)

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey(let p):
            return "No API key configured for \(p.rawValue). Open Settings (⌘,) → AI Assistant to add one."
        case .invalidURL(let s):
            return "Invalid API endpoint URL: \(s)"
        case .httpError(let code, let body):
            return "API error (\(code)): \(body.prefix(300))"
        }
    }
}

/// Zero-dependency native URLSession streaming LLM client.
public struct AIClient: Sendable {
    public static let defaultSystemPrompt = """
    You are AiTexStudio's integrated LaTeX and academic writing assistant.
    Be concise, accurate, and rigorous. When editing or generating LaTeX, preserve existing commands, citations (\\cite{...}), labels, references, and math environments unless asked to change them. Always put ready-to-apply LaTeX snippets inside ```latex code fences.
    """

    public static func streamChat(
        provider: AIProvider,
        baseURL: String,
        model: String,
        apiKey: String,
        systemPrompt: String,
        messages: [AIMessage]
    ) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    if provider.requiresAPIKey && apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        throw AIClientError.missingAPIKey(provider)
                    }
                    let request = try buildRequest(
                        provider: provider,
                        baseURL: baseURL,
                        model: model,
                        apiKey: apiKey,
                        systemPrompt: systemPrompt,
                        messages: messages
                    )
                    let (bytes, response) = try await URLSession.shared.bytes(for: request)
                    if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                        var errBytes: [UInt8] = []
                        for try await b in bytes {
                            errBytes.append(b)
                            if errBytes.count > 2048 { break }
                        }
                        let body = String(decoding: errBytes, as: UTF8.self)
                        throw AIClientError.httpError(http.statusCode, body)
                    }

                    for try await line in bytes.lines {
                        if Task.isCancelled { break }
                        if line.hasPrefix("data:") {
                            let payload = String(line.dropFirst(5))
                            if let chunk = AIStreamParser.extractDelta(fromDataLine: payload, provider: provider), !chunk.isEmpty {
                                continuation.yield(chunk)
                            }
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    private static func buildRequest(
        provider: AIProvider,
        baseURL: String,
        model: String,
        apiKey: String,
        systemPrompt: String,
        messages: [AIMessage]
    ) throws -> URLRequest {
        let trimmedBase = baseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let endpointStr: String
        switch provider {
        case .openAI, .ollama, .customOpenAI:
            endpointStr = "\(trimmedBase)/chat/completions"
        case .anthropic:
            endpointStr = "\(trimmedBase)/messages"
        case .gemini:
            endpointStr = "\(trimmedBase)/models/\(model):streamGenerateContent?alt=sse&key=\(apiKey)"
        }

        guard let url = URL(string: endpointStr) else {
            throw AIClientError.invalidURL(endpointStr)
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 120
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("AiTexStudio/1.0", forHTTPHeaderField: "User-Agent")

        let payload: [String: Any]
        switch provider {
        case .openAI, .ollama, .customOpenAI:
            if !apiKey.isEmpty {
                req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
            }
            var apiMsgs: [[String: String]] = [["role": "system", "content": systemPrompt]]
            apiMsgs.append(contentsOf: messages.filter { $0.role != .system }.map {
                ["role": $0.role.rawValue, "content": $0.content]
            })
            payload = [
                "model": model,
                "messages": apiMsgs,
                "stream": true
            ]

        case .anthropic:
            req.setValue(apiKey, forHTTPHeaderField: "x-api-key")
            req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            let apiMsgs = messages.filter { $0.role != .system }.map {
                ["role": $0.role.rawValue, "content": $0.content]
            }
            payload = [
                "model": model,
                "max_tokens": 4096,
                "system": systemPrompt,
                "messages": apiMsgs,
                "stream": true
            ]

        case .gemini:
            let contents = messages.filter { $0.role != .system }.map { msg -> [String: Any] in
                [
                    "role": msg.role == .assistant ? "model" : "user",
                    "parts": [["text": msg.content]]
                ]
            }
            payload = [
                "system_instruction": ["parts": [["text": systemPrompt]]],
                "contents": contents
            ]
        }

        req.httpBody = try JSONSerialization.data(withJSONObject: payload)
        return req
    }
}
