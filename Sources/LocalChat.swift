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

    static func failureMessage(_ error: Error) -> String {
        if let issue = error as? Issue { return issue.message }
        switch (error as? URLError)?.code {
        case .cannotConnectToHost, .cannotFindHost:
            return "Open Ollama on this Mac, wait for it to start, then ask again."
        case .timedOut:
            return "Ollama took too long. Give the model time to load, then try a shorter question."
        case .networkConnectionLost:
            return "The connection to Ollama stopped mid-reply. Check that it is still running before trying again."
        default:
            return "Ollama could not finish the reply. Check that Ollama is running and try again."
        }
    }

    func request(_ text: String, loose: Bool, guidance: String = "", now: Date = Date()) throws -> URLRequest {
        var prompt = """
        You are Kairo, running locally on a Mac. Reply briefly. Follow explicit language requests, then the default reply preference, otherwise match the user's language, including Hinglish.
        Current date on this Mac, refreshed for this request. \(Speech.told("date", at: now).en) Use this date for relative dates, even if an earlier reply disagrees.
        Start with <say>one or two short spoken sentences</say>. Put any extra details or code after it.
        You can only chat. Never claim to see the screen, look up live data, or take actions.
        For a task that requires tools, suggest starting the request with “Ask Groq”.
        """
        if !guidance.isEmpty { prompt += "\n" + guidance }
        if loose { prompt += "\nThis was heard without the wake word. For background speech reply only <say></say>." }
        let messages = [["role": "system", "content": prompt]] + history + [["role": "user", "content": text]]
        var r = URLRequest(url: URL(string: "http://127.0.0.1:11434/api/chat")!)
        r.httpMethod = "POST"
        r.timeoutInterval = 90
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try JSONSerialization.data(withJSONObject: [
            "model": Self.model, "messages": messages, "stream": true, "think": false,
            "keep_alive": "2m", "options": ["num_ctx": 2048, "num_predict": 384]
        ])
        return r
    }

    static func checkStatus(_ status: Int) throws {
        if status == 404 { throw Issue(message: "Download the local model in Terminal with ollama pull \(model).") }
        guard status == 200 else { throw Issue(message: "Ollama could not answer. Check the model in Ollama.") }
    }

    // Read only assistant content. Neither tool calls nor reasoning are UI or speech.
    struct ReplyStream {
        private struct Frame: Decodable {
            struct Message: Decodable { let content: String? }
            let message: Message?
            let done: Bool
            let error: String?
        }
        private var answer = ""
        private var split = Splitter()
        private(set) var done = false
        private var remaining = 512 * 1024

        mutating func read(_ line: String) throws -> [Splitter.Part] {
            try ActionScope.check()
            guard !done else { throw Issue(message: "Unexpected data after the local reply.") }
            remaining -= line.utf8.count + 1
            guard remaining >= 0 else { throw Issue(message: "The local reply was too large.") }
            guard !line.trimmed.isEmpty else { return [] }
            guard let frame = try? JSONDecoder().decode(Frame.self, from: Data(line.utf8)),
                  frame.error == nil, frame.message != nil || frame.done else {
                throw Issue(message: "Ollama returned an invalid or interrupted reply.")
            }
            let delta = frame.message?.content ?? ""
            answer += delta
            done = frame.done
            var parts = split.feed(delta)
            if done { parts += split.finish() }
            return parts
        }

        func result() throws -> String {
            try ActionScope.check()
            guard done, !answer.trimmed.isEmpty else { throw Issue(message: "Ollama did not finish the reply.") }
            return answer
        }
    }

    #if os(macOS)
    func reply(_ text: String, loose: Bool, guidance: String, deliver: @MainActor ([Splitter.Part]) -> Void) async throws -> String {
        try ActionScope.check()
        let (bytes, response) = try await Self.session.bytes(for: request(text, loose: loose, guidance: guidance))
        defer { bytes.task.cancel() }
        try Self.checkStatus((response as? HTTPURLResponse)?.statusCode ?? 0)
        var stream = ReplyStream()
        for try await line in bytes.lines {
            let parts = try stream.read(line)
            if !parts.isEmpty { await deliver(parts) }
            if stream.done { break }
        }
        return try stream.result()
    }
    #endif

    mutating func remember(_ text: String, _ answer: String) {
        history += [["role": "user", "content": text.clipped(400)], ["role": "assistant", "content": answer.clipped(500)]]
        if history.count > 6 { history.removeFirst(2) }
    }
}
