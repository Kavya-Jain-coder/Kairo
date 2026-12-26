import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A small, text-only Ollama session. No API key, Mac tools, cloud history or attachments.
struct LocalChat {
    static let model = "qwen3:1.7b"
    private static let session = URLSession(configuration: .ephemeral, delegate: NoRedirects.shared, delegateQueue: nil)
    private var history: [[String: String]] = []
    struct Issue: Error { let message: String }

    func request(_ text: String, loose: Bool) throws -> URLRequest {
        var prompt = """
        You are Jarvis, running locally on a Mac. Reply briefly in the user's language, including Hinglish.
        Start with <say>one or two short spoken sentences</say>. Put any extra details or code after it.
        You can only chat. Never claim to see the screen, look up live data, or take actions.
        For a task that requires tools, suggest starting the request with “Ask Groq”.
        """
        if loose { prompt += "\nThis was heard without the wake word. For background speech reply only <say></say>." }
        let messages = [["role": "system", "content": prompt]] + history + [["role": "user", "content": text]]
        var r = URLRequest(url: URL(string: "http://127.0.0.1:11434/api/chat")!)
        r.httpMethod = "POST"
        r.timeoutInterval = 90
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try JSONSerialization.data(withJSONObject: [
            "model": Self.model, "messages": messages, "stream": false, "think": false,
            "keep_alive": "2m", "options": ["num_ctx": 2048, "num_predict": 384]
        ])
        return r
    }

    func reply(_ text: String, loose: Bool) async throws -> String {
        try ActionScope.check()
        let (data, response) = try await Self.session.data(for: request(text, loose: loose))
        try ActionScope.check()
        return try Self.decode(data, status: (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    static func decode(_ data: Data, status: Int) throws -> String {
        if status == 404 { throw Issue(message: "Download the local model in Terminal with ollama pull \(model).") }
        guard status == 200, let body = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let message = body["message"] as? [String: Any], let answer = message["content"] as? String,
              !answer.trimmed.isEmpty else { throw Issue(message: "Ollama could not answer. Check the model in Ollama.") }
        return answer
    }

    mutating func remember(_ text: String, _ answer: String) {
        history += [["role": "user", "content": text.clipped(400)], ["role": "assistant", "content": answer.clipped(500)]]
        if history.count > 6 { history.removeFirst(2) }
    }
}
