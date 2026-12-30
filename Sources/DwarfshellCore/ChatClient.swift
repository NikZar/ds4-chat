import Foundation

public struct WireMessage: Sendable, Equatable {
    public var role: String
    public var text: String
    public var images: [String] = []
    public var reasoning = ""
    public var toolCalls: [ToolCall] = []
    public var toolCallID: String?

    var json: [String: Any] {
        var o = plain
        if !reasoning.isEmpty { o["reasoning_content"] = reasoning }
        if !toolCalls.isEmpty {
            o["tool_calls"] = toolCalls.map {
                ["id": $0.id, "type": "function", "function": ["name": $0.name, "arguments": $0.arguments]] as [String: Any]
            }
        }
        if let toolCallID { o["tool_call_id"] = toolCallID }
        return o
    }

    private var plain: [String: Any] {
        guard !images.isEmpty else { return ["role": role, "content": text] }
        var parts: [[String: Any]] = images.map { ["type": "image_url", "image_url": ["url": $0]] }
        parts.append(["type": "text", "text": text])
        return ["role": role, "content": parts]
    }
}

public enum ChatEvent: Sendable, Equatable {
    case reasoning(String)
    case content(String)
    case toolCall(index: Int, id: String, name: String, arguments: String)
    case finish(String)
    case usage(prompt: Int, cached: Int, completion: Int)
}

public struct ChatError: LocalizedError, Sendable {
    public var errorDescription: String?
    /// Words of the app, which are translated.
    public init(_ s: LocalizedStringResource) { errorDescription = String(localized: s) }
    /// Text that comes from elsewhere.
    @_disfavoredOverload
    public init(_ s: String) { errorDescription = s }
}

public struct ChatClient: Sendable {
    let base: URL
    private let session: URLSession

    public init(port: Int) {
        base = URL(string: "http://127.0.0.1:\(port)")!
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 600
        c.timeoutIntervalForResource = 86_400
        c.connectionProxyDictionary = [:]
        session = URLSession(configuration: c)
    }

    public func contextLength() async throws -> Int { try await model().context }

    /// The model that is loaded, as ds4 names it, and how much it can read.
    public func model() async throws -> (name: String?, context: Int) {
        let (data, _) = try await session.data(from: base.appending(path: "v1/models"))
        let root = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard let models = root?["data"] as? [[String: Any]],
              let ctx = models.first?["context_length"] as? Int
        else { throw ChatError("Unexpected answer from ds4-server") }
        return (models.first?["id"] as? String, ctx)
    }

    /// Cancelling the consuming task closes the connection, which is how
    /// ds4-server learns that it must stop generating.
    public func stream(_ messages: [WireMessage], effort: Effort, maxTokens: Int, tool: Bool = false, light: Bool = false, sessions: Bool = false, doors: [DoorTool] = [])
        -> AsyncThrowingStream<ChatEvent, Error>
    {
        AsyncThrowingStream { out in
            let task = Task {
                do {
                    var r = URLRequest(url: base.appending(path: "v1/chat/completions"))
                    r.httpMethod = "POST"
                    r.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    var body: [String: Any] = [
                        "messages": messages.map(\.json),
                        "reasoning_effort": effort.rawValue,
                        "max_tokens": maxTokens,
                        "stream": true,
                        "stream_options": ["include_usage": true],
                    ]
                    if tool { body["tools"] = ToolCall.schemas(light: light, sessions: sessions, doors: doors) }
                    // Sorted, so that the head of the prompt never changes.
                    r.httpBody = try JSONSerialization.data(withJSONObject: body, options: .sortedKeys)
                    let (bytes, response) = try await session.bytes(for: r)
                    guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                        var body = ""
                        for try await l in bytes.lines { body += l }
                        throw ChatError(Self.errorMessage(Data(body.utf8)) ?? String(localized: "ds4-server error"))
                    }
                    var done = false
                    for try await line in bytes.lines {
                        if line == "data: [DONE]" { done = true; break }
                        for e in try Self.parse(line) { out.yield(e) }
                    }
                    try Task.checkCancellation()
                    if !done { throw ChatError("ds4-server closed the connection") }
                    out.finish()
                } catch {
                    out.finish(throwing: error)
                }
            }
            out.onTermination = { _ in task.cancel() }
        }
    }

    static func errorMessage(_ data: Data) -> String? {
        let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        return (o?["error"] as? [String: Any])?["message"] as? String
    }

    /// Comment lines (": prefill", ": keepalive") and event names are ignored.
    static func parse(_ line: String) throws -> [ChatEvent] {
        guard line.hasPrefix("data: ") else { return [] }
        let data = Data(line.dropFirst(6).utf8)
        if let e = errorMessage(data) { throw ChatError(e) }
        guard let o = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        var out: [ChatEvent] = []
        for c in o["choices"] as? [[String: Any]] ?? [] {
            let d = c["delta"] as? [String: Any]
            if let s = d?["reasoning_content"] as? String, !s.isEmpty { out.append(.reasoning(s)) }
            if let s = d?["content"] as? String, !s.isEmpty { out.append(.content(s)) }
            for t in d?["tool_calls"] as? [[String: Any]] ?? [] {
                let f = t["function"] as? [String: Any]
                out.append(.toolCall(index: t["index"] as? Int ?? 0, id: t["id"] as? String ?? "",
                                     name: f?["name"] as? String ?? "", arguments: f?["arguments"] as? String ?? ""))
            }
            if let s = c["finish_reason"] as? String { out.append(.finish(s)) }
        }
        if let u = o["usage"] as? [String: Any] {
            let details = u["prompt_tokens_details"] as? [String: Any]
            out.append(.usage(prompt: u["prompt_tokens"] as? Int ?? 0,
                              cached: details?["cached_tokens"] as? Int ?? 0,
                              completion: u["completion_tokens"] as? Int ?? 0))
        }
        return out
    }
}
