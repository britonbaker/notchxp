import Foundation
import Defaults

// MARK: - Provider Selection

enum PromptEnhanceProvider: String, CaseIterable, Identifiable, Codable, Defaults.Serializable {
    case openai = "OpenAI"
    case claude = "Claude"

    var id: String { rawValue }

    var modelName: String {
        switch self {
        case .openai: return "gpt-4o-mini"
        case .claude: return "claude-3-5-haiku-latest"
        }
    }
}

// MARK: - Prompt Enhancer

class PromptEnhancer {
    static let shared = PromptEnhancer()

    private let systemPrompt = """
        You are a prompt editor. Improve the user's prompt for clarity and effectiveness.

        Rules:
        - Fix all spelling and grammar errors
        - Make the prompt clearer and more specific
        - Preserve the original intent and meaning
        - Keep roughly the same length — don't pad it out
        - Return ONLY the improved prompt text
        - No explanations, commentary, or markdown formatting
        - If the prompt is already good, return it with minimal changes
        """

    /// Whether an API key is configured for the selected provider.
    var isAvailable: Bool {
        let provider = Defaults[.promptEnhanceProvider]
        switch provider {
        case .openai: return !Defaults[.openaiApiKey].isEmpty
        case .claude: return !Defaults[.claudeApiKey].isEmpty
        }
    }

    /// Enhance a prompt using the configured LLM provider.
    func enhance(_ text: String) async throws -> String {
        let provider = Defaults[.promptEnhanceProvider]
        switch provider {
        case .openai: return try await callOpenAI(text)
        case .claude: return try await callClaude(text)
        }
    }

    // MARK: - OpenAI

    private func callOpenAI(_ text: String) async throws -> String {
        let apiKey = Defaults[.openaiApiKey]
        guard !apiKey.isEmpty else { throw EnhanceError.noAPIKey }

        var request = URLRequest(url: URL(string: "https://api.openai.com/v1/chat/completions")!)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 30

        let body: [String: Any] = [
            "model": Defaults[.promptEnhanceProvider].modelName,
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": text],
            ],
            "temperature": 0.3,
            "max_tokens": 2048,
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        try checkHTTPStatus(response)

        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard let choices = json?["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String
        else { throw EnhanceError.parseError }

        return content.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Claude

    private func callClaude(_ text: String) async throws -> String {
        let apiKey = Defaults[.claudeApiKey]
        guard !apiKey.isEmpty else { throw EnhanceError.noAPIKey }

        var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        request.httpMethod = "POST"
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 30

        let body: [String: Any] = [
            "model": Defaults[.promptEnhanceProvider].modelName,
            "max_tokens": 2048,
            "system": systemPrompt,
            "messages": [
                ["role": "user", "content": text],
            ],
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        try checkHTTPStatus(response)

        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard let contentArray = json?["content"] as? [[String: Any]],
              let firstBlock = contentArray.first,
              let content = firstBlock["text"] as? String
        else { throw EnhanceError.parseError }

        return content.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Helpers

    private func checkHTTPStatus(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else {
            throw EnhanceError.networkError
        }
        guard (200...299).contains(http.statusCode) else {
            throw EnhanceError.apiError(statusCode: http.statusCode)
        }
    }

    enum EnhanceError: LocalizedError {
        case noAPIKey
        case networkError
        case apiError(statusCode: Int)
        case parseError

        var errorDescription: String? {
            switch self {
            case .noAPIKey: return "No API key configured. Right-click the polish button to set one."
            case .networkError: return "Network request failed."
            case .apiError(let code): return "API error (HTTP \(code))."
            case .parseError: return "Could not parse AI response."
            }
        }
    }
}
