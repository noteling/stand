import Foundation

/// Speaks a piece of text exactly as written, in a named voice, as a stream of audio
/// (`syntheticsVerbatim`): mono 16-bit little-endian PCM at 24 kHz, as the voice model's own.
/// `onAudio` gets each chunk as it comes; `onEnd` comes once, with nil when the stream
/// finished and with what went wrong when it did not. Neither comes after `cancel()`.
public protocol VerbatimSpeaker: AnyObject {
    func speak(_ text: String, voice: String, apiKey: String,
               onAudio: @escaping (Data) -> Void, onEnd: @escaping (String?) -> Void) -> VerbatimStream
}

public protocol VerbatimStream: AnyObject {
    func cancel()
}

/// What an employee's answer is spoken as: its own words, with only the symbols of Markdown
/// taken out, so that nobody hears "asterisk". Nothing is shortened, reordered or reworded.
public enum Verbatim {
    public static func spoken(_ answer: String) -> String {
        var text = answer
        // [words](address) is said as its words.
        text = text.replacingOccurrences(of: #"\[([^\]\n]*)\]\([^)\n]*\)"#, with: "$1", options: .regularExpression)
        let lines = text.components(separatedBy: "\n").map { line -> String in
            var line = line
            // A heading's #s, a quotation's >, a list's bullet, at the start of a line.
            line = line.replacingOccurrences(of: #"^\s*(#{1,6}|>+|[-*+•])\s+"#, with: "", options: .regularExpression)
            // Bold, emphasis and code marks. A lone _ inside a word (snake_case) stays.
            line = line.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "__", with: "")
                .replacingOccurrences(of: "`", with: "").replacingOccurrences(of: "*", with: "")
            return line
        }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Gemini's text-to-speech model, streamed (docs: ai.google.dev speech-generation, "Streaming
/// speech generation" and "Audio output formats", read 2026-11-30). It takes the voice names the
/// live model takes. The text is sent as a transcript: no style, no tags added.
public final class GeminiSpeech: VerbatimSpeaker {
    public static let model = "gemini-3.8-flash-tts"
    static let endpoint = URL(string: "https://generativelanguage.googleapis.com/v1beta/interactions")!

    public init() {}

    /// The request's body. Kept apart from the call so `--probe synthetics` can check its bytes.
    public static func request(text: String, voice: String) -> [String: Any] {
        [
            "model": model,
            "input": [["type": "user_input", "content": [["type": "text", "text": text]]]],
            "response_format": ["type": "audio", "mime_type": "audio/l16", "sample_rate": 24_000],
            "generation_config": ["speech_config": [["voice": voice]]],
            "stream": true,
        ]
    }

    /// One line of the streamed reply. `data:` lines carry an event; an audio delta is speech,
    /// an error is the end. Anything else (start, stop, other deltas) is nothing to act on.
    public enum Piece: Equatable { case audio(Data), failed(String), nothing }
    public static func piece(_ line: String) -> Piece {
        var body = line.trimmingCharacters(in: .whitespaces)
        if body.hasPrefix("data:") { body = String(body.dropFirst(5)).trimmingCharacters(in: .whitespaces) }
        guard body.hasPrefix("{"), let object = try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any] else { return .nothing }
        if let error = object["error"] {
            let message = (error as? [String: Any])?["message"] as? String ?? "\(error)"
            return .failed(GeminiLive.explain(message) ?? message)
        }
        if object["event_type"] as? String == "step.delta", let delta = object["delta"] as? [String: Any],
           delta["type"] as? String == "audio", let encoded = delta["data"] as? String,
           let audio = Data(base64Encoded: encoded), audio.count >= 2 {
            return .audio(audio)
        }
        return .nothing
    }

    public func speak(_ text: String, voice: String, apiKey: String,
                      onAudio: @escaping (Data) -> Void, onEnd: @escaping (String?) -> Void) -> VerbatimStream {
        let stream = Stream()
        var request = URLRequest(url: Self.endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        request.httpBody = try? JSONSerialization.data(withJSONObject: Self.request(text: text, voice: voice))
        request.timeoutInterval = 20
        stream.task = Task {
            var spoke = false
            func end(_ problem: String?) { if !Task.isCancelled { onEnd(problem) } }
            do {
                let (bytes, response) = try await URLSession.shared.bytes(for: request)
                if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                    var body = ""
                    for try await line in bytes.lines { body += line; if body.count > 2000 { break } }
                    if case .failed(let message) = Self.piece(body) { return end("HTTP \(http.statusCode): \(message)") }
                    return end("HTTP \(http.statusCode): \(body.prefix(300))")
                }
                for try await line in bytes.lines {
                    if Task.isCancelled { return }
                    switch Self.piece(line) {
                    case .audio(let pcm): spoke = true; onAudio(pcm)
                    case .failed(let message): return end(message)
                    case .nothing: continue
                    }
                }
                end(spoke ? nil : "the speech service sent no audio")
            } catch {
                end("\(error)")
            }
        }
        return stream
    }

    final class Stream: VerbatimStream {
        var task: Task<Void, Never>?
        func cancel() { task?.cancel() }
    }
}
