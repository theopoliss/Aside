import AVFoundation
import Foundation

nonisolated struct AppError: LocalizedError, Sendable {
    let message: String
    var errorDescription: String? { message }
}

nonisolated struct ChatMessage: Sendable {
    let role: String
    let content: String
}

nonisolated struct Allowance: Decodable, Sendable {
    let remainingSeconds: Int
    let limitSeconds: Int
    let subscribed: Bool
    let textRemaining: Bool
}

nonisolated private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

/// Apple proofs are sent only to the configured service. The provider key stays on the server.
nonisolated struct OpenAIClient: Sendable {
    let baseURL: URL
    let session: URLSession
    let headers: @Sendable () async throws -> [String: String]
    private static let transport = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)

    static func current() throws -> OpenAIClient {
        guard AppConfig.processingEnabled, let url = AppConfig.serviceURL else {
            throw AppError(message: "Enable AI processing in Journal settings to use this feature.")
        }
        return OpenAIClient(baseURL: url, session: transport) {
            let headers = try await Subscription.signedHeaders()
            guard AppConfig.processingEnabled else { throw AppError(message: "AI processing is off.") }
            return headers
        }
    }

    func usage() async throws -> Allowance {
        var request = try await makeRequest("usage", timeout: 20)
        request.httpMethod = "GET"
        let (data, response) = try await session.data(for: request)
        try check(data, response)
        return try JSONDecoder().decode(Allowance.self, from: data)
    }

    // Send mono PCM for one short chunk. The service meters the bytes it actually
    // transcribes and constructs its own WAV header, ignoring container metadata.
    func transcribe(fileURL: URL, model: String) async throws -> String {
        let file = try AVAudioFile(forReading: fileURL, commonFormat: .pcmFormatInt16, interleaved: false)
        let format = file.processingFormat
        guard file.length > 0, Double(file.length) <= format.sampleRate * 60,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(file.length)) else {
            throw AppError(message: "Couldn’t prepare this audio for transcription.")
        }
        try file.read(into: buffer)
        guard let channel = buffer.int16ChannelData?[0], buffer.frameLength > 0 else {
            throw AppError(message: "Couldn’t read this recording.")
        }
        let body = Data(bytes: channel, count: Int(buffer.frameLength) * 2)
        var request = try await makeRequest("audio/transcriptions", timeout: 240)
        request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        request.setValue(String(Int(format.sampleRate)), forHTTPHeaderField: "X-Aside-Sample-Rate")
        let (data, response) = try await session.upload(for: request, from: body)
        try check(data, response)
        return try JSONDecoder().decode(TranscriptionResponse.self, from: data).text
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Responses

    /// One request whose output must match `schema` (a JSON Schema document, strict mode).
    func respondJSON<T: Decodable>(
        _ type: T.Type, model: String, system: String, user: String,
        schemaName: String, schema: String, effort: String = "low"
    ) async throws -> T {
        let schemaObject = try JSONSerialization.jsonObject(with: Data(schema.utf8))
        let format: [String: Any] = ["type": "json_schema", "name": schemaName, "schema": schemaObject, "strict": true]
        let text = try await respond(model: model, system: system, user: user, effort: effort, format: format)
        do {
            return try JSONDecoder().decode(T.self, from: Data(text.utf8))
        } catch {
            throw AppError(message: "The model returned a reply the app could not read.")
        }
    }

    func respondText(model: String, system: String, user: String, effort: String = "low") async throws -> String {
        try await respond(model: model, system: system, user: user, effort: effort, format: nil)
    }

    private func respond(model: String, system: String, user: String, effort: String, format: [String: Any]?) async throws -> String {
        var body = responsesBody(model: model, messages: [ChatMessage(role: "system", content: system), ChatMessage(role: "user", content: user)], effort: effort)
        if let format { body["text"] = ["format": format] }

        var request = try await makeRequest("responses")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await session.data(for: request)
        try check(data, response)

        let envelope = try JSONDecoder().decode(ResponsesEnvelope.self, from: data)
        if envelope.status == "incomplete" {
            throw AppError(message: "The model stopped early (\(envelope.incomplete_details?.reason ?? "unknown reason")).")
        }
        let parts = envelope.output.filter { $0.type == "message" }.flatMap { $0.content ?? [] }
        if let refusal = parts.first(where: { $0.type == "refusal" })?.refusal {
            throw AppError(message: "The model declined: \(refusal)")
        }
        let text = parts.filter { $0.type == "output_text" }.compactMap(\.text).joined()
        guard !text.isEmpty else { throw AppError(message: "The model returned an empty reply.") }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Streams the reply's text as it is generated.
    func streamText(model: String, messages: [ChatMessage], effort: String = "low") -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var body = responsesBody(model: model, messages: messages, effort: effort)
                    body["stream"] = true
                    var request = try await makeRequest("responses", timeout: 300)
                    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    request.httpBody = try JSONSerialization.data(withJSONObject: body)

                    let (bytes, response) = try await session.bytes(for: request)
                    if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                        var data = Data()
                        for try await byte in bytes { data.append(byte) }
                        throw AppError(message: Self.errorMessage(from: data, status: http.statusCode))
                    }

                    for try await line in bytes.lines {
                        guard line.hasPrefix("data:") else { continue }
                        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                        guard let event = try? JSONDecoder().decode(StreamEvent.self, from: Data(payload.utf8)) else { continue }
                        switch event.type {
                        case "response.output_text.delta":
                            if let delta = event.delta { continuation.yield(delta) }
                        case "error":
                            throw AppError(message: event.message ?? "The model request failed.")
                        case "response.failed":
                            throw AppError(message: event.response?.error?.message ?? "The model request failed.")
                        default:
                            break
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func responsesBody(model: String, messages: [ChatMessage], effort: String) -> [String: Any] {
        [
            "model": model,
            "input": messages.map { ["role": $0.role, "content": $0.content] },
            "reasoning": ["effort": effort],
            // Journal text should not be retained server-side for later retrieval.
            "store": false,
        ]
    }

    // MARK: Embeddings

    static let embeddingDimensions = 512

    func embed(_ texts: [String], model: String) async throws -> [[Float]] {
        guard !texts.isEmpty else { return [] }
        var request = try await makeRequest("embeddings")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "model": model, "input": texts, "dimensions": Self.embeddingDimensions,
        ] as [String: Any])
        let (data, response) = try await session.data(for: request)
        try check(data, response)
        return try JSONDecoder().decode(EmbeddingResponse.self, from: data).data
            .sorted { $0.index < $1.index }
            .map(\.embedding)
    }

    // MARK: Plumbing

    private func makeRequest(_ path: String, timeout: TimeInterval = 120) async throws -> URLRequest {
        var request = URLRequest(url: baseURL.appending(path: path))
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        for (key, value) in try await headers() { request.setValue(value, forHTTPHeaderField: key) }
        try Task.checkCancellation()
        return request
    }

    private func check(_ data: Data, _ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else {
            throw AppError(message: "No response from OpenAI.")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw AppError(message: Self.errorMessage(from: data, status: http.statusCode))
        }
    }

    private static func errorMessage(from data: Data, status: Int) -> String {
        if let message = (try? JSONDecoder().decode(ErrorEnvelope.self, from: data))?.error?.message {
            return message
        }
        return "OpenAI request failed (HTTP \(status))."
    }
}

nonisolated private struct TranscriptionResponse: Decodable {
    let text: String
}

nonisolated private struct EmbeddingResponse: Decodable {
    nonisolated struct Item: Decodable {
        let index: Int
        let embedding: [Float]
    }
    let data: [Item]
}

nonisolated private struct ErrorEnvelope: Decodable {
    nonisolated struct Detail: Decodable { let message: String? }
    let error: Detail?
}

nonisolated private struct ResponsesEnvelope: Decodable {
    nonisolated struct Item: Decodable {
        let type: String
        let content: [Part]?
    }
    nonisolated struct Part: Decodable {
        let type: String
        let text: String?
        let refusal: String?
    }
    nonisolated struct Incomplete: Decodable { let reason: String? }
    let status: String?
    let output: [Item]
    let incomplete_details: Incomplete?
}

nonisolated private struct StreamEvent: Decodable {
    nonisolated struct Failed: Decodable {
        struct Detail: Decodable { let message: String? }
        let error: Detail?
    }
    let type: String
    let delta: String?
    let message: String?
    let response: Failed?
}
